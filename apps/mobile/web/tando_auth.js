// No credential access: the browser alone sends/updates the HttpOnly cookie.
// Serialize all cookie-bearing requests across tabs, including login/logout.
globalThis.tandoBrowserRequest = async function(path, method, body, account) {
  const failure = (status, error) => JSON.stringify({status, body: {error}});
  if (!/^\/api\/v1\/[A-Za-z0-9_-]+(?:\/[A-Za-z0-9_-]+)*$/.test(path) ||
      !["GET", "POST", "PATCH", "PUT", "DELETE"].includes(method) ||
      (account != null && !/^[A-Za-z0-9_-]{1,100}$/.test(account))) {
    return failure(400, "invalid_response");
  }
  if (!globalThis.isSecureContext || !navigator.locks) {
    return failure(503, "browser_unsupported");
  }
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 30000);
  try {
    return await navigator.locks.request("tando-cookie-session-v1", {signal: controller.signal}, async () => {
      const headers = {"Accept": "application/json", "X-Tando-Client": "web"};
      if (account != null) headers["X-Tando-Account"] = account;
      if (body != null) headers["Content-Type"] = "application/json";
      const response = await fetch(new URL(path, location.origin), {
        method, headers, body: body ?? undefined, signal: controller.signal,
        mode: "same-origin", credentials: "same-origin", redirect: "error", cache: "no-store"
      });
      if (!response.headers.get("content-type")?.toLowerCase().startsWith("application/json") ||
          !response.body) {
        await response.body?.cancel().catch(() => {});
        return failure(503, "invalid_response");
      }
      const limit = path === "/api/v1/me/home" ? 768 * 1024 : 256 * 1024;
      const reader = response.body.getReader();
      const decoder = new TextDecoder("utf-8", {fatal: true});
      let text = "", size = 0;
      try {
        while (true) {
          const {value, done} = await reader.read();
          if (done) break;
          size += value.byteLength;
          if (size > limit) return failure(503, "invalid_response");
          text += decoder.decode(value, {stream: true});
        }
        text += decoder.decode();
        const data = JSON.parse(text);
        if (!data || typeof data !== "object" || Array.isArray(data)) return failure(503, "invalid_response");
        return JSON.stringify({status: response.status, body: data});
      } finally {
        await reader.cancel().catch(() => {});
      }
    });
  } catch (_) {
    return failure(503, "unavailable");
  } finally {
    clearTimeout(timer);
  }
};
