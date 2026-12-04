(() => {
  const base = document.querySelector('meta[name="tando-asset-base"]').content;
  const install = document.getElementById("tando-install");
  const update = document.getElementById("tando-update");
  const standalone = matchMedia("(display-mode: standalone)");
  const refreshInstall = () => {
    install.hidden = standalone.matches || navigator.standalone === true;
  };
  refreshInstall();
  standalone.addEventListener?.("change", refreshInstall);
  // The raw Flutter development build deliberately has no registered worker.
  if (!/^\/_tando\/[a-f0-9]{64}\/$/.test(base) ||
      !isSecureContext || !("serviceWorker" in navigator)) return;

  navigator.serviceWorker.register("/tando-sw.js", {
    scope: "/", updateViaCache: "none"
  }).then(reg => {
    const showWaiting = () => {
      if (reg.waiting && navigator.serviceWorker.controller) update.hidden = false;
    };
    const watch = worker => {
      if (worker) worker.addEventListener("statechange", showWaiting);
    };
    showWaiting();
    watch(reg.installing);
    reg.addEventListener("updatefound", () => watch(reg.installing));
    // Only ask the browser to check. Never reload, skipWaiting, or activate
    // a new application in the middle of a customer's draft/checkout.
    let last = 0;
    const check = () => {
      if (document.visibilityState !== "visible" || Date.now() - last < 60000) return;
      last = Date.now();
      reg.update().then(showWaiting).catch(() => {});
    };
    document.addEventListener("visibilitychange", check);
    window.addEventListener("online", check);
  }).catch(() => {
    // A quota/policy/connection failure does not block normal online use.
  });
})();
