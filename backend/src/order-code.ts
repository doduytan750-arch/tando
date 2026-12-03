import type { Prisma } from "@prisma/client";

// Orders are never deleted by the application, including cancelled orders.
// Use the existing unique index and allocate inside the same transaction as
// the order. Legacy UUID/base32 codes remain untouched and are not counters.
const maxNumber = 99_999_999_999;
export function formatOrderCode(number: number): string {
  if (!Number.isSafeInteger(number) || number < 1 || number > maxNumber)
    throw new Error("Order number exhausted or invalid");
  return "DH-" + String(number).padStart(6, "0");
}
export async function nextOrderCode(tx: Prisma.TransactionClient): Promise<string> {
  // Prior codes use 12 base32 characters (or a UUID); exclude those even
  // when a legacy random code happens to consist entirely of digits.
  const rows = await tx.$queryRaw<{last: bigint | number}[]>`
    SELECT COALESCE(MAX(CAST(substr("code", 4) AS INTEGER)), 0) AS "last"
    FROM "orders"
    WHERE "code" >= 'DH-' AND "code" < 'DH.'
      AND length("code") BETWEEN 9 AND 14
      AND substr("code", 4) NOT GLOB '*[^0-9]*'
  `;
  return formatOrderCode(Number(rows[0]?.last ?? 0) + 1);
}

function retryable(error: unknown): boolean {
  if (!error || typeof error !== "object") return false;
  const e = error as {code?: unknown; meta?: {target?: unknown; modelName?: unknown; code?: unknown;
    driverAdapterError?: {cause?: {originalCode?: unknown; code?: unknown}}}};
  if (e.code === "P2034") return true; // Explicit transaction write conflict.
  const busyCodes = new Set(["SQLITE_BUSY", "SQLITE_BUSY_RECOVERY", "SQLITE_BUSY_SNAPSHOT", "SQLITE_BUSY_TIMEOUT", "5", "261", "517", "773"]);
  const cause = e.meta?.driverAdapterError?.cause;
  // PrismaLibSQL can surface busy as P2010 (raw) or P1008 (ORM).
  // A generic socket timeout without an explicit SQLite busy code is not a retry signal.
  if ((e.code === "P2010" || e.code === "P1008") &&
      [e.meta?.code, cause?.originalCode, cause?.code].some(code => busyCodes.has(String(code)))) return true;
  if (e.code !== "P2002" || (e.meta?.modelName !== undefined && e.meta.modelName !== "Order")) return false;
  const target = e.meta?.target;
  return (Array.isArray(target) && target.length === 1 && target[0] === "code") ||
    target === "Order_code_key" || target === "orders_code_key";
}

// Reconcile uncertain commits before retrying, and allocate again in a new
// transaction only on an explicit code collision/write conflict.
export async function withOrderCode<T>(
  create: () => Promise<T>,
  replay: () => Promise<T | null>,
): Promise<T> {
  for (let attempt = 0; ; attempt++) {
    try {
      return await create();
    } catch (error) {
      const committed = await replay();
      if (committed !== null) return committed;
      if (attempt >= 2 || !retryable(error)) throw error;
      await new Promise(resolve => setTimeout(resolve, 20 * (attempt + 1)));
    }
  }
}
