import type { IncomingMessage, ServerResponse } from "node:http";
import type { PrismaClient } from "@prisma/client";
import { catalogRoutes } from "./catalog-routes";
import { accountFor, publicAccount, requireRole } from "./accounts";
import { ApiError, NeonAuth, checkOrigin, clearClientSession, sessionToken, setClientSession } from "./neon-auth";

type Send = (res: ServerResponse, status: number, data: Record<string, unknown>) => void;
export async function json(req: IncomingMessage): Promise<Record<string, unknown>> {
  if (req.headers["content-type"]?.split(";")[0]?.trim().toLowerCase() !== "application/json") {
    throw new ApiError(415, "json_required");
  }
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const raw of req) {
    const chunk = Buffer.isBuffer(raw) ? raw : Buffer.from(raw);
    size += chunk.length;
    if (size > 16384) throw new ApiError(413, "body_too_large");
    chunks.push(chunk);
  }
  try {
    const value: unknown = JSON.parse(Buffer.concat(chunks).toString("utf8"));
    if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error();
    return value as Record<string, unknown>;
  } catch { throw new ApiError(400, "invalid_json"); }
}
export function keys(body: Record<string, unknown>, allowed: string[]) {
  if (Object.keys(body).some(k => !allowed.includes(k))) throw new ApiError(400, "unknown_field");
}
export function field(body: Record<string, unknown>, key: string, max: number, min = 1, trim = true): string {
  const raw = body[key];
  if (typeof raw !== "string") throw new ApiError(400, "invalid_field");
  const value = trim ? raw.trim() : raw;
  if (value.length < min || value.length > max) throw new ApiError(400, "invalid_field");
  return value;
}
function email(body: Record<string, unknown>) {
  const value = field(body, "email", 254).toLowerCase();
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value)) throw new ApiError(400, "invalid_email");
  return value;
}
function otp(body: Record<string, unknown>) {
  const value = field(body, "otp", 6, 6);
  if (!/^\d{6}$/.test(value)) throw new ApiError(400, "invalid_otp");
  return value;
}
function password(body: Record<string, unknown>, min = 8) {
  return field(body, "password", 128, min, false);
}
export function optionalField(body: Record<string, unknown>, key: string, max: number) {
  if (body[key] === undefined) return undefined;
  if (body[key] === null) return null;
  return field(body, key, max, 0) || null;
}
const authPaths = new Set(["signup", "login", "verify-email", "resend-verification", "forgot-password", "reset-password", "logout"]);
const addressSelect = {id: true, label: true, recipient: true, phone: true, address: true, isDefault: true} as const;
const profileSelect = {id: true, code: true, name: true, storeName: true, phone: true} as const;
function addressFields(body: Record<string, unknown>) {
  keys(body, ["label", "recipient", "phone", "address", "latitude", "longitude"]);
  return {label: field(body, "label", 80), recipient: field(body, "recipient", 120),
    phone: field(body, "phone", 32), address: field(body, "address", 500)};
}

function coordinates(body: Record<string, unknown>) {
  const {latitude, longitude} = body;
  if (latitude === undefined && longitude === undefined) return undefined;
  if (latitude === null && longitude === null) return null;
  if (typeof latitude !== "number" || typeof longitude !== "number" ||
      !Number.isFinite(latitude) || !Number.isFinite(longitude) ||
      latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180)
    throw new ApiError(400, "invalid_coordinates");
  return {latitude, longitude};
}

export function createAuthRoutes(db: PrismaClient, neon: NeonAuth) {
  const catalog = catalogRoutes(db, neon);
  return async (req: IncomingMessage, res: ServerResponse, send: Send): Promise<boolean> => {
    const route = req.url?.split("?")[0] ?? "";
    if (route.startsWith("/api/v1/catalog/") || route.startsWith("/api/v1/admin/catalog/"))
      return catalog(req,res,send);
    const auth = route.startsWith("/api/v1/auth/") ? route.slice("/api/v1/auth/".length) : "";
    const addressId = /^\/api\/v1\/me\/addresses\/([A-Za-z0-9_-]{1,100})$/.exec(route)?.[1];
    const isMe = ["/api/v1/me", "/api/v1/me/profile", "/api/v1/me/addresses", "/api/v1/me/invoice", "/api/v1/me/address-locations"].includes(route) || !!addressId;
    const isAdmin = route === "/api/v1/admin/session";
    if (!authPaths.has(auth) && !isMe && !isAdmin) return false;
    checkOrigin(req, neon.config.origin);
    const method = req.method ?? "";
    const allowed = authPaths.has(auth) ? ["POST"] : addressId ? ["PUT", "DELETE"] :
      route === "/api/v1/me/profile" ? ["GET", "PATCH"] :
      route === "/api/v1/me/invoice" ? ["GET", "PUT"] :
      route === "/api/v1/me/addresses" ? ["GET", "POST"] : ["GET"];
    if (!allowed.includes(method)) {
      res.setHeader("Allow", allowed.join(", "));
      throw new ApiError(405, "method_not_allowed");
    }
    if (authPaths.has(auth)) {
      const body = await json(req);
      switch (auth) {
        case "signup":
          keys(body, ["email", "password", "name"]);
          await neon.action("/sign-up/email", {email: email(body), password: password(body), name: field(body, "name", 120)});
          break;
        case "login": {
          keys(body, ["email", "password"]);
          const signed = await neon.action("/sign-in/email", {email: email(body), password: password(body, 1)});
          if (!signed) throw new ApiError(503, "auth_unavailable");
          const user = await accountFor(db, await neon.identity(signed));
          setClientSession(req, res, signed);
          send(res, 200, {user: publicAccount(user)});
          return true;
        }
        case "verify-email":
          keys(body, ["email", "otp"]);
          await neon.action("/email-otp/verify-email", {email: email(body), otp: otp(body)});
          break;
        case "resend-verification":
          keys(body, ["email"]);
          await neon.action("/email-otp/send-verification-otp", {email: email(body), type: "email-verification"});
          break;
        case "forgot-password":
          keys(body, ["email"]);
          await neon.action("/email-otp/request-password-reset", {email: email(body)});
          break;
        case "reset-password":
          keys(body, ["email", "otp", "password"]);
          await neon.action("/email-otp/reset-password", {email: email(body), otp: otp(body), password: password(body)});
          break;
        case "logout": {
          keys(body, []);
          // Expire the browser cookie even if parsing or upstream revocation fails.
          // Respond here because the generic error handler strips Set-Cookie.
          clearClientSession(res);
          try {
            const token = sessionToken(req);
            if (token) await neon.action("/sign-out", {}, token);
          } catch (error) {
            if (error instanceof ApiError) send(res, error.status, {error: error.code});
            else send(res, 503, {error: "service_unavailable"});
            return true;
          }
          break;
        }
      }
      send(res, 200, {ok: true});
      return true;
    }

    const token = sessionToken(req);
    if (!token) throw new ApiError(401, "unauthorized");
    const user = await accountFor(db, await neon.identity(token));
    if (isAdmin) {
      requireRole(user, "ADMIN");
      send(res, 200, {user: publicAccount(user)});
      return true;
    }
    if (route === "/api/v1/me") {
      send(res, 200, {user: publicAccount(user)});
      return true;
    }
    requireRole(user, "CUSTOMER");
    const customer = await db.customer.findUnique({where: {userId: user.id}, select: profileSelect});
    if (!customer) throw new ApiError(403, "account_unavailable");
    if (route === "/api/v1/me/profile") {
      if (method === "GET") send(res, 200, {profile: customer});
      else {
        const body = await json(req);
        keys(body, ["name", "storeName", "phone"]);
        const profile = await db.customer.update({where: {id: customer.id}, data: {
          name: body.name === undefined ? undefined : field(body, "name", 120),
          storeName: optionalField(body, "storeName", 120), phone: optionalField(body, "phone", 32),
        }, select: profileSelect});
        send(res, 200, {profile});
      }
    } else if (route === "/api/v1/me/invoice") {
      if (method === "GET") {
        send(res, 200, {invoice: await db.customerInvoice.findUnique({where:{customerId:customer.id},
          select:{legalName:true,taxCode:true,billingAddress:true,invoiceEmail:true}})});
      } else {
        const body = await json(req);
        keys(body, ["legalName","taxCode","billingAddress","invoiceEmail"]);
        const data = {legalName:optionalField(body,"legalName",200) ?? null,
          taxCode:optionalField(body,"taxCode",32) ?? null,
          billingAddress:optionalField(body,"billingAddress",500) ?? null,
          invoiceEmail:optionalField(body,"invoiceEmail",254) ?? null};
        if (data.invoiceEmail && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(data.invoiceEmail))
          throw new ApiError(400,"invalid_email");
        await db.customerInvoice.upsert({where:{customerId:customer.id},create:{customerId:customer.id,...data},update:data});
        send(res,200,{ok:true});
      }
    } else if (route === "/api/v1/me/address-locations") {
      const locations = await db.addressLocation.findMany({where:{address:{customerId:customer.id}},
        select:{addressId:true,latitude:true,longitude:true},take:100});
      send(res,200,{locations});
    } else if (addressId) {
      const where = {id: addressId, customerId: customer.id};
      if (method === "DELETE") {
        const result = await db.customerAddress.deleteMany({where});
        if (result.count !== 1) throw new ApiError(404, "not_found");
      } else {
        const body = await json(req);
        const data = addressFields(body);
        const position = coordinates(body);
        if (position === undefined) {
          // Older installed app can still edit addresses during migration rollout.
          const result = await db.customerAddress.updateMany({where,data});
          if (result.count !== 1) throw new ApiError(404,"not_found");
        } else {
          await db.$transaction(async tx=>{
            const result = await tx.customerAddress.updateMany({where,data});
            if (result.count !== 1) throw new ApiError(404,"not_found");
            if (position === null) await tx.addressLocation.deleteMany({where:{addressId}});
            else await tx.addressLocation.upsert({where:{addressId},create:{addressId,...position},update:position});
          });
        }
      }
      send(res, 200, {ok: true});
    } else if (method === "GET") {
      const addresses = await db.customerAddress.findMany({where: {customerId: customer.id}, select: addressSelect,
        orderBy: [{createdAt: "asc"}, {id: "asc"}], take: 100});
      send(res, 200, {addresses});
    } else {
      const body = await json(req);
      const data = addressFields(body);
      const position = coordinates(body);
      const address = await db.customerAddress.create({data: {...data, customerId: customer.id,
        ...(position ? {location:{create:position}} : {})}, select: addressSelect});
      send(res, 201, {address});
    }
    return true;
  };
}
