import { buildApp } from './app.js';
import { loadConfig } from './config.js';
import { migrate } from './db/migrate.js';
import { startJobs } from './jobs.js';
import { attachRealtime } from './realtime/socket.js';

const cfg = loadConfig();
const { app, ctx } = await buildApp(cfg);
await migrate(ctx.db, (m) => app.log.info(m));
ctx.io = attachRealtime(ctx, app.server);
const stopJobs = startJobs(ctx);
await app.listen({ port: cfg.PORT, host: '0.0.0.0' });

for (const signal of ['SIGINT', 'SIGTERM'] as const) {
  process.once(signal, async () => {
    app.log.info({ signal }, 'shutting down');
    stopJobs();
    await app.close();
    process.exit(0);
  });
}
