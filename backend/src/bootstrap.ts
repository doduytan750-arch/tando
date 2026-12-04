import { readConfig } from "./config";
import { createDb } from "./db";
import { createApi } from "./server";
import { NeonAuth, readNeonConfig } from "./neon-auth";
import { createAuthRoutes } from "./auth-routes";
import { createFcmSender, startPushWorker,type PushSender } from "./push-worker";
import {createWebPushSender,webTokenPrefix,validPushEdgeKey} from "./web-push";

export async function startApi(env: NodeJS.ProcessEnv) {
  const config = readConfig(env);
  const neonConfig = readNeonConfig(env);
  const fcm = createFcmSender(env.TANDO_FCM_SERVICE_ACCOUNT);
  if(env.NODE_ENV === "production" && !fcm) throw new Error("Firebase service credential required");
  const edgeKey=env.TANDO_WEB_PUSH_EDGE_KEY;
  const webPush=validPushEdgeKey(edgeKey)?createWebPushSender(env.TANDO_WEB_PUSH_VAPID_JWK):null;
  if(!webPush&&(edgeKey||env.TANDO_WEB_PUSH_VAPID_JWK)){
    console.warn("Web Push configuration unavailable; browser deliveries paused");
  }
  const sender:PushSender|null=fcm||webPush?async message=>message.token.startsWith(webTokenPrefix)
    ?webPush?webPush.sender(message):"retry"
    :fcm?fcm(message):"retry":null;
  const db = createDb(config);
  const push = sender ? startPushWorker(db,sender,!!webPush) : null;
  const stopPush = () => push?.stop();
  const routes = neonConfig ? createAuthRoutes(db, new NeonAuth(neonConfig), () => push?.wake(),webPush,edgeKey) : undefined;
  // Verify schema exists without returning any row values to the caller.
  const server = createApi(async () => { await db.$queryRaw`SELECT 1 FROM "users" LIMIT 1`; }, routes);
  server.listen(config.port, "0.0.0.0", () => console.log("Tân Đô API listening"));
  server.on("error", () => {
    console.error("API listener failed");
    process.exitCode = 1;
    stopPush();
    void db.$disconnect();
  });
  let stopping = false;
  const shutdown = () => {
    if (stopping) return;
    stopping = true;
    stopPush();
    const deadline = setTimeout(() => process.exit(1), 10000);
    deadline.unref();
    server.close(() => {
      void db.$disconnect().then(() => { clearTimeout(deadline); }).catch(() => { process.exitCode = 1; });
    });
  };
  process.on("SIGTERM", shutdown);
  process.on("SIGINT", shutdown);
}
