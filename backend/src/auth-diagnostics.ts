import { randomUUID } from "node:crypto";
import { setTimeout as delay } from "node:timers/promises";
import { ApiError } from "./neon-auth";

type Stage = "sign_in" | "provider_session" | "local_account";
export type AuthStep = <T>(stage: Stage, work: () => Promise<T>) => Promise<T>;
export const withoutAuthTrace: AuthStep = (_stage, work) => work();

// Keep diagnostics strictly on a fixed schema: no account IDs, IPs, email,
// password, cookies, headers, raw provider responses, or exception messages.
export async function traceAuth<T>(route: "login" | "customer_session" | "admin_session",
  client: "android" | "browser", work: (step: AuthStep) => Promise<T>): Promise<T> {
  const requestId = randomUUID(), start = performance.now();
  const stages: {stage: Stage; ms: number; ok: boolean}[] = [];
  let status = 200;
  const step: AuthStep = async (stage, action) => {
    const begin = performance.now();
    let ok = false;
    try {
      const value = await action();
      ok = true;
      return value;
    } finally {
      stages.push({stage, ms: Math.round(performance.now() - begin), ok});
    }
  };
  try { return await work(step); }
  catch (error) {
    status = error instanceof ApiError ? error.status : 503;
    throw error;
  } finally {
    console.info(JSON.stringify({event: "auth_flow", requestId, route, client, status,
      ms: Math.round(performance.now() - start), stages}));
  }
}

export function transientProvider(error: unknown): boolean {
  return error instanceof ApiError && error.status === 503 && error.code === "auth_unavailable";
}

// Retry only known transient database connectivity/contention errors. Never
// retry an authorization, uniqueness, schema, or other unknown failure.
export function transientAccount(error: unknown): boolean {
  return typeof error === "object" && error !== null && "code" in error &&
    typeof error.code === "string" &&
    new Set(["P1001", "P1002", "P1008", "P1017", "P2024", "P2034",
      "SQLITE_BUSY", "SQLITE_LOCKED"]).has(error.code);
}

// At most one retry across the post-sign-in stages, not one per stage.
// Account resolution is keyed by the verified subject and already reconciles
// an uncertain transaction commit before returning or throwing.
export function loginStageRetry() {
  let used = false;
  return async <T>(work: () => Promise<T>, transient: (error: unknown) => boolean): Promise<T> => {
    try { return await work(); }
    catch (error) {
      if (used || !transient(error)) throw error;
      used = true;
      await delay(200);
      return work();
    }
  };
}
