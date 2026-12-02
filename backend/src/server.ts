import { createServer, type ServerResponse, type IncomingMessage } from "node:http";
import { ApiError, applySessionRenewal } from "./neon-auth";
type Routes = (req: IncomingMessage, res: ServerResponse, respond: typeof send) => Promise<boolean>;

function send(res: ServerResponse, status: number, body: Record<string, unknown>) {
  applySessionRenewal(res, status);
  res.writeHead(status, {"Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff"});
  res.end(JSON.stringify(body));
}

async function ready(check: () => Promise<void>): Promise<boolean> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    await Promise.race([
      check(),
      new Promise<never>((_, reject) => {
        timer = setTimeout(() => reject(new Error("readiness timeout")), 3000);
      }),
    ]);
    return true;
  } catch {
    return false;
  } finally {
    if (timer) clearTimeout(timer);
  }
}

export function createApi(check: () => Promise<void>, routes?: Routes) {
  return createServer(async (req, res) => {
    const route = req.url?.split("?")[0];
    if (route !== "/healthz" && route !== "/readyz") {
      try {
        if (routes && await routes(req, res, send)) return;
        send(res, 404, {error: "not_found"});
      } catch (error) {
        if (res.headersSent) { res.destroy(); return; }
        res.removeHeader("X-Tando-Session");
        res.removeHeader("Set-Cookie");
        if (error instanceof ApiError) send(res, error.status, {error: error.code});
        else send(res, 503, {error: "service_unavailable"});
      }
      return;
    }
    if (req.method !== "GET") {
      res.setHeader("Allow", "GET");
      send(res, 405, {error: "method_not_allowed"});
      return;
    }
    if (route === "/healthz") {
      send(res, 200, {status: "ok", service: "tando-api"});
      return;
    }
    const ok = await ready(check);
    send(res, ok ? 200 : 503, {status: ok ? "ready" : "not_ready"});
  });
}
