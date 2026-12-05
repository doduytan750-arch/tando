import {Prisma} from "@prisma/client";
import {ApiError} from "./neon-auth";

type Tx=Prisma.TransactionClient;
const maxPrice=1_000_000_000_000;
const packInclude={
  baseProduct:{include:{group:true,variants:true,cartonPack:{select:{cartonProductId:true}}}},
  cartonProduct:{include:{group:true,variants:true}},
} satisfies Prisma.ProductPackInclude;
type Pack=Prisma.ProductPackGetPayload<{include:typeof packInclude}>;
type StageInput={sku:string;baseVariantId:string|null;unitsPerCarton:number;priceVnd:number};

// Old deployed schema remains usable until the separately gated LOT 04 migration.
export async function hasPackSchema(tx:Tx):Promise<boolean>{
  const rows=await tx.$queryRaw<{name:string}[]>`SELECT name FROM sqlite_master WHERE type='table' AND name='product_packs'`;
  return rows.length===1;
}

function validBase(pack:Pack){
  const p=pack.baseProduct;
  return !p.cartonPack && p.id!==pack.cartonProductId &&
    (pack.baseVariantId===null?p.variants.length===0:p.variants.some(v=>v.id===pack.baseVariantId));
}

export function packAvailable(pack:Pack):boolean{
  const p=pack.baseProduct,c=pack.cartonProduct;
  return validBase(pack)&&Number.isSafeInteger(pack.unitsPerCarton)&&pack.unitsPerCarton>=1&&pack.unitsPerCarton<=1_000_000&&
    p.active&&p.group.active&&(pack.baseVariantId===null||p.variants.some(v=>v.id===pack.baseVariantId&&v.active))&&
    c.active&&c.group.active&&c.groupId===p.groupId&&c.unit==="Thùng"&&c.variants.length===0&&
    c.priceVnd>0n&&c.priceVnd<=BigInt(maxPrice);
}

// Existing cart/order identity remains productId + variantId. A pack is a
// separate product with no variants; old orders require no conversion.
export async function loadPackLinks(tx:Tx,productIds:string[]):Promise<Map<string,Pack>>{
  if(!productIds.length||!await hasPackSchema(tx))return new Map();
  const packs=await tx.productPack.findMany({where:{cartonProductId:{in:productIds}},include:packInclude});
  return new Map(packs.map(p=>[p.cartonProductId,p]));
}

export async function assertLegacyProductEdit(tx:Tx,existing:{id:string;groupId:string;unit:string;variants:unknown[]},
  next:{groupId:string;unit:string},variantCount:number){
  if(!await hasPackSchema(tx))return;
  if(await tx.productPack.findUnique({where:{cartonProductId:existing.id}}))
    throw new ApiError(400,"pack_edit_required");
  if((existing.groupId!==next.groupId||existing.unit!==next.unit||(!existing.variants.length&&variantCount>0))&&
    await tx.productPack.findFirst({where:{baseProductId:existing.id}}))
    throw new ApiError(400,"pack_base_immutable");
}

export async function listPacks(tx:Tx,baseProductId:string,admin:boolean){
  if(!await hasPackSchema(tx))throw new ApiError(503,"pack_schema_unavailable");
  const base=await tx.product.findUnique({where:{id:baseProductId},include:{group:true,variants:true,cartonPack:true}});
  if(!base||base.cartonPack||(!admin&&(!base.active||!base.group.active||
    (base.variants.length>0&&!base.variants.some(v=>v.active)))))
    throw new ApiError(404,"not_found");
  const packs=await tx.productPack.findMany({where:{baseProductId},include:packInclude,orderBy:{cartonProductId:"asc"},take:201});
  if(packs.length>200)throw new ApiError(503,"catalog_pack_limit");
  return packs.filter(p=>admin||packAvailable(p)).map(p=>{
    const c=p.cartonProduct;
    const b=p.baseProduct.variants.find(v=>v.id===p.baseVariantId);
    return {productId:c.id,variantId:null,baseProductId:p.baseProductId,baseVariantId:p.baseVariantId,
      baseSku:b?.sku??p.baseProduct.sku,sku:c.sku,name:c.name,unit:c.unit,baseUnit:p.baseProduct.unit,
      unitsPerCarton:p.unitsPerCarton,priceVnd:Number(c.priceVnd),active:c.active,available:packAvailable(p)};
  });
}

// Stage only: LOT 02/03 will expose management/selection; no real SKU is
// inserted or activated in LOT 01. A zero price never becomes orderable.
export async function stagePack(tx:Tx,baseProductId:string,input:StageInput){
  if(!await hasPackSchema(tx))throw new ApiError(503,"pack_schema_unavailable");
  if(!/^[A-Z0-9][A-Z0-9._-]{0,63}$/.test(input.sku)||!Number.isSafeInteger(input.unitsPerCarton)||
    input.unitsPerCarton<1||input.unitsPerCarton>1_000_000||!Number.isSafeInteger(input.priceVnd)||
    input.priceVnd<0||input.priceVnd>maxPrice)throw new ApiError(400,"invalid_field");
  const base=await tx.product.findUnique({where:{id:baseProductId},include:{variants:true,cartonPack:true}});
  if(!base||base.cartonPack)throw new ApiError(400,"invalid_pack_base");
  const variant=base.variants.find(v=>v.id===input.baseVariantId);
  if(base.variants.length>0?!variant:input.baseVariantId!==null)throw new ApiError(400,"invalid_pack_base");
  const conflicts=await tx.$queryRaw<{conflict:number}[]>(Prisma.sql`
    SELECT 1 AS conflict FROM products WHERE UPPER(TRIM(sku,char(9,10,11,12,13,32)))=${input.sku}
    UNION ALL SELECT 1 AS conflict FROM product_variants WHERE UPPER(TRIM(sku,char(9,10,11,12,13,32)))=${input.sku} LIMIT 1`);
  if(conflicts.length){
    // A lost response to an identical stage request is safe to retry; never
    // change a reserved SKU, an activated carton, or a different base link.
    const prior=await tx.product.findUnique({where:{sku:input.sku},include:{cartonPack:true,variants:true}});
    const link=prior?.cartonPack;
    if(conflicts.length===1&&prior&&!prior.active&&prior.variants.length===0&&prior.groupId===base.groupId&&
      prior.unit==="Thùng"&&prior.priceVnd===BigInt(input.priceVnd)&&link?.baseProductId===baseProductId&&
      link.baseVariantId===input.baseVariantId&&link.unitsPerCarton===input.unitsPerCarton){
      const aliases=await tx.$queryRaw<{n:bigint}[]>(Prisma.sql`
        SELECT COUNT(*) AS n FROM (
          SELECT sku FROM products WHERE UPPER(TRIM(sku,char(9,10,11,12,13,32)))=${input.sku}
          UNION ALL SELECT sku FROM product_variants WHERE UPPER(TRIM(sku,char(9,10,11,12,13,32)))=${input.sku}
        )`);
      if(Number(aliases[0]?.n)===1)return {productId:prior.id,sku:prior.sku,active:prior.active};
    }
    throw new ApiError(400,"duplicate_sku");
  }
  if(await tx.productPack.count({where:{baseProductId}})>=200)throw new ApiError(400,"catalog_pack_limit");
  const name=[base.name,variant?.value1,variant?.value2].filter(Boolean).join(" · ");
  if(name.length>160)throw new ApiError(400,"invalid_pack_name");
  const c=await tx.product.create({data:{groupId:base.groupId,sku:input.sku,name,unit:"Thùng",priceVnd:BigInt(input.priceVnd),
    imageKey:variant?.imageKey??base.imageKey,active:false}});
  await tx.productPack.create({data:{cartonProductId:c.id,baseProductId,baseVariantId:input.baseVariantId,unitsPerCarton:input.unitsPerCarton}});
  return {productId:c.id,sku:c.sku,active:c.active};
}
