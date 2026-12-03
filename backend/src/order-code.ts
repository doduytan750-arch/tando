import { randomBytes } from "node:crypto";

// Crockford-style base32, without I, L, O or U. Twelve uniformly random
// characters give 60 bits. The existing Order.code unique index is the
// authority; this human-facing reference is not an authorization key.
const alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
export function newOrderCode(): string {
  return "DH-" + Array.from(randomBytes(12), byte => alphabet.charAt(byte & 31)).join("");
}

function isCodeCollision(error: unknown): boolean {
  if (!error || typeof error !== "object") return false;
  const e = error as {code?: unknown; meta?: {target?: unknown; modelName?: unknown}};
  if (e.code !== "P2002" || (e.meta?.modelName !== undefined && e.meta.modelName !== "Order")) return false;
  const target = e.meta?.target;
  return (Array.isArray(target) && target.length === 1 && target[0] === "code") ||
    target === "Order_code_key";
}

// A collision rolls back the whole order transaction. First reconcile an
// uncertain commit/idempotency replay, exactly as before; retry only an
// explicitly identified order-code conflict, never unrelated failures.
export async function withOrderCode<T>(
  create: (code: string) => Promise<T>,
  replay: () => Promise<T | null>,
): Promise<T> {
  for (let attempt = 0; ; attempt++) {
    try {
      return await create(newOrderCode());
    } catch (error) {
      const committed = await replay();
      if (committed !== null) return committed;
      if (attempt >= 2 || !isCodeCollision(error)) throw error;
    }
  }
}
