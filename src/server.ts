/**
 * @file server.ts
 * @description Optional local HTTP companion bridging `diablo-109b-engine` (Read-Only)
 * with Godot 4 runtime for equipment sync & 1266B binary save verification.
 */

import * as http from 'node:http';
import { KanstinEngineBridge } from './engine_bridge/rpgBridge.js';

const PORT = Number(process.env.PORT ?? 4199);
const bridge = new KanstinEngineBridge();

const server = http.createServer((req, res) => {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  res.setHeader('Content-Type', 'application/json; charset=utf-8');

  if (req.method === 'OPTIONS') {
    res.writeHead(204);
    res.end();
    return;
  }

  if (req.url === '/health') {
    res.writeHead(200);
    res.end(JSON.stringify({ ok: true, engine: 'diablo-109b-engine', game: 'sword-x-staff' }));
    return;
  }

  if (req.url === '/api/catalog') {
    res.writeHead(200);
    res.end(JSON.stringify(bridge.catalog));
    return;
  }

  if (req.url === '/api/sync-loadout' && req.method === 'POST') {
    let body = '';
    req.on('data', (chunk) => {
      body += String(chunk);
    });
    req.on('end', () => {
      try {
        const payload = JSON.parse(body || '{}') as {
          equipped?: Record<string, string>;
          level?: number;
          gold?: number;
          weaponEnhanceLevels?: Record<string, number>;
        };
        const report = bridge.syncEquippedLoadout(
          payload.equipped ?? bridge.catalog.starter_equipped,
          payload.level ?? bridge.catalog.hero.level,
          payload.gold ?? bridge.catalog.hero.start_gold,
          payload.weaponEnhanceLevels ?? {}
        );
        res.writeHead(200);
        res.end(JSON.stringify(report));
      } catch (err) {
        res.writeHead(400);
        res.end(JSON.stringify({ error: String(err) }));
      }
    });
    return;
  }

  res.writeHead(404);
  res.end(JSON.stringify({ error: 'Not found' }));
});

server.listen(PORT, '127.0.0.1', () => {
  console.log(`[sword-x-staff] diablo-109b-engine bridge listening on http://127.0.0.1:${PORT}`);
});
