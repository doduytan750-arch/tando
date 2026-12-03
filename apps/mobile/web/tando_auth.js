// No credential access: the browser alone sends/updates the HttpOnly cookie.
// Serialize all cookie-bearing requests across tabs, including login/logout.
globalThis.tandoBrowserRequest = async function(path, method, body, handle) {
  const failure = (status, error) => JSON.stringify({status, body: {error}});
  const match = typeof handle === "string" ? /^web\.([A-Za-z0-9_-]{1,100})\.([0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12})$/.exec(handle) : null;
  if (!/^\/api\/v1\/[A-Za-z0-9_-]+(?:\/[A-Za-z0-9_-]+)*$/.test(path) ||
      !["GET", "POST", "PATCH", "PUT", "DELETE"].includes(method) ||
      (handle != null && (!match || match[0] !== handle))) {
    return failure(400, "invalid_response");
  }
  if (!globalThis.isSecureContext || !navigator.locks) {
    return failure(503, "browser_unsupported");
  }
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 30000);
  try {
    return await navigator.locks.request("tando-cookie-session-v1", {signal: controller.signal}, async () => {
      // Purge BEFORE the network call so even an unreachable proxy cannot
      // resurrect the local generation once the tombstone commits. Retry
      // after a successful bound logout; never acknowledge failed cleanup.
      const logout = path === "/api/v1/auth/logout" && method === "POST" && match;
      const purge = async () => {
        try {
          const result = JSON.parse(await globalThis.tandoOfflineRequest("purge", handle, "", null));
          return result.state === "ok";
        } catch (_) { return false; }
      };
      const purged = logout ? await purge() : false;
      const headers = {"Accept": "application/json", "X-Tando-Client": "web"};
      if (match) {
        headers["X-Tando-Account"] = match[1];
        headers["X-Tando-Login-Id"] = match[2];
      }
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
        // IDB scope changes share the cookie request lock.
        try {
          if (response.ok && (path === "/api/v1/auth/login" || path === "/api/v1/me") && typeof data.session === "string")
            await globalThis.tandoOfflineRequest?.("activate", data.session, "", null);
        } catch (_) {}
        if (response.ok && logout && data.ok === true && !purged && !await purge()) {
          // Keep the bound pending logout intent. The cookie may already be
          // absent; retrying the same generation is safe and cannot revoke a
          // replacement sign-in. Do not report local cleanup as complete.
          return failure(503, "offline_cleanup_pending");
        }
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
