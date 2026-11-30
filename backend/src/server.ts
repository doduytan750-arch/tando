import { createServer, type ServerResponse } from "node:http";

function send(res: ServerResponse, status: number, body: Record<string, unknown>) {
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

export function createApi(check: () => Promise<void>) {
  return createServer(async (req, res) => {
    const route = req.url?.split("?")[0];
    if (route !== "/healthz" && route !== "/readyz") {
      send(res, 404, {error: "not_found"});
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
