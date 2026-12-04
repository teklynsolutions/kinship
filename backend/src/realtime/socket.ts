import type { Server as HttpServer } from 'node:http';
import { Server } from 'socket.io';
import { createAdapter } from '@socket.io/redis-adapter';
import type { Ctx } from '../context.js';
import { circleRoom, userRoom } from '../context.js';
import { revokedKey } from '../plugins/auth.js';
import { circleIdsOf } from '../services/access.js';

/**
 * Live updates. Clients authenticate with their access token in the handshake and are placed in
 * their own user room, a room for their session (so revoking it disconnects them), and a room
 * for each circle they belong to. The server only ever emits; clients write through REST.
 */
export function attachRealtime(ctx: Ctx, http: HttpServer): Server {
  const io = new Server(http, {
    path: '/v1/realtime',
    cors: { origin: ctx.cfg.CORS_ORIGINS ? ctx.cfg.CORS_ORIGINS.split(',') : false },
    serveClient: false,
    maxHttpBufferSize: 16 * 1024,
    transports: ['websocket'],
  });
  const pub = ctx.redis.duplicate();
  const sub = ctx.redis.duplicate();
  io.adapter(createAdapter(pub, sub));

  io.use(async (socket, next) => {
    try {
      const token = String(socket.handshake.auth?.token ?? '');
      const claims = await ctx.tokens.verify(token);
      if (await ctx.redis.exists(revokedKey(claims.sid))) throw new Error('revoked');
      socket.data.userId = claims.sub;
      socket.data.sessionId = claims.sid;
      next();
    } catch {
      next(new Error('unauthorized'));
    }
  });

  io.on('connection', async (socket) => {
    const userId: string = socket.data.userId;
    await socket.join([userRoom(userId), `session:${socket.data.sessionId}`]);
    await socket.join((await circleIdsOf(ctx.db, userId)).map(circleRoom));
    // Clients call this after joining a circle so they start receiving its updates.
    socket.on('resubscribe', async () => {
      const current = new Set((await circleIdsOf(ctx.db, userId)).map(circleRoom));
      for (const room of socket.rooms) if (room.startsWith('circle:') && !current.has(room)) await socket.leave(room);
      await socket.join([...current]);
    });
  });

  return io;
}
