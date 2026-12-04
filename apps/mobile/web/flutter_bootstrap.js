{{flutter_js}}
{{flutter_build_config}}

const tandoBase = new URL(
  document.querySelector('meta[name="tando-asset-base"]').content, location.href
).href;
const tandoConfig = {
  entrypointBaseUrl: tandoBase,
  assetBase: tandoBase,
  canvasKitBaseUrl: tandoBase + "canvaskit/",
  hostElement: document.getElementById("tando-app")
};
function tandoBootFailed() {
  document.getElementById("tando-load-error").hidden = false;
}
_flutter.loader.load({
  config: tandoConfig,
  onEntrypointLoaded: async engine => {
    try {
      const app = await engine.initializeEngine(tandoConfig);
      await app.runApp();
      document.getElementById("tando-splash").hidden = true;
      document.documentElement.dataset.tandoReady = "true";
    } catch (_) { tandoBootFailed(); }
  }
}).catch(tandoBootFailed);
