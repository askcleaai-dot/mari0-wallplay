/**
 * Banc d'essai : joue le rôle de WallPlay pour tester Mari0 sans ouvrir WallPlay.
 *
 * Il utilise le vrai code de WallPlay (dépôt MAPPINGCAMERA) : validation du manifeste et du monde d'exemple,
 * construction du niveau (buildLevel, masques PNG compris) et validation de chaque message du jeu.
 *
 *   node harness.mjs <dossier du jeu> [--players 2] [--scenario race|goal] [--size 1920x1080] [--shots dossier]
 *
 * Scénario « race » : le jeu se connecte, reçoit le niveau, joue 8 s avec des commandes scriptées (marcher, sauter,
 * portails, pause/reprise), puis reçoit stop : il doit répondre end puis bye et se fermer en moins de 3 s.
 * Scénario « goal » : l'arrivée est posée sur le départ : le jeu doit envoyer end avec le joueur 0 gagnant.
 */
import { spawn } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { deflateSync } from 'node:zlib';
import { WebSocketServer, type WebSocket } from 'ws';
import {
  GameManifestSchema,
  WorldTemplateSchema,
  checkWorld,
  encodeGrayPng,
  parseGameMessage,
  HELLO_TIMEOUT_MS,
  READY_TIMEOUT_MS,
  STOP_GRACE_MS,
} from '../../../MAPPINGCAMERA/sdk/protocol/src/index';
import { buildLevel, rolesInField } from '../../../MAPPINGCAMERA/apps/wallplay/src/shared/levelBuilder';
import { templateToWorld } from '../../../MAPPINGCAMERA/apps/wallplay/src/shared/templates';

const args = process.argv.slice(2);
const gameDir = resolve(args[0]);
const opt = (name: string, def: string): string => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 ? args[i + 1] : def;
};
const playerCount = Number(opt('players', '2'));
const scenario = opt('scenario', 'race');
const [width, height] = opt('size', '1920x1080').split('x').map(Number);
const shots = opt('shots', '');

const log = (...a: unknown[]) => console.log(`[${(performance.now() / 1000).toFixed(2)}s]`, ...a);
const problems: string[] = [];
const fail = (msg: string) => {
  problems.push(msg);
  log('ÉCHEC :', msg);
};

// 1. Manifeste et monde d'exemple, comme le catalogue de WallPlay
const manifest = GameManifestSchema.parse(JSON.parse(readFileSync(join(gameDir, 'game.json'), 'utf8')));
const template = WorldTemplateSchema.parse(JSON.parse(readFileSync(join(gameDir, manifest.world ?? 'world.json'), 'utf8')));
if (scenario === 'goal') {
  const start = template.shapes.find((s) => s.role === 'spawn' && !(s.tags ?? []).length);
  const goal = template.shapes.find((s) => s.role === 'goal');
  if (start && goal) goal.points = start.points.map((p) => ({ ...p }));
}
const world = templateToWorld(template, manifest.id, 'Essai', width / height);
const unmet = checkWorld(manifest, rolesInField(world));
if (unmet.length) fail(`monde d'exemple incomplet : ${JSON.stringify(unmet)}`);
const players = Array.from({ length: playerCount }, (_, index) => ({
  index,
  name: `Joueur ${index + 1}`,
  color: ['#ff4040', '#40c0ff', '#40ff60', '#ffd040'][index % 4],
}));
const encodeMask = (data: Uint8Array, w: number, h: number): string =>
  Buffer.from(encodeGrayPng(data, w, h, (raw) => deflateSync(raw))).toString('base64');
const { level, skipped } = buildLevel(world, manifest, { width, height }, players, encodeMask);
if (skipped.length) fail(`formes ignorées : ${JSON.stringify(skipped)}`);
log(`niveau : ${level.shapes.length} formes, ${level.masks.length} masques, ${width}x${height}, ${playerCount} joueur(s)`);

// 2. Serveur WebSocket local et lancement du jeu
const token = `essai-${Math.random().toString(36).slice(2)}`;
const wss = new WebSocketServer({ host: '127.0.0.1', port: 0 });
await new Promise((r) => wss.once('listening', r));
const port = (wss.address() as { port: number }).port;
if (manifest.runtime.mode !== 'native-capture') throw new Error('runtime natif attendu');
const launchedAt = performance.now();
const child = spawn(join(gameDir, manifest.runtime.command), manifest.runtime.args ?? [], {
  cwd: gameDir,
  env: {
    ...process.env,
    WALLPLAY_URL: `ws://127.0.0.1:${port}/`,
    WALLPLAY_TOKEN: token,
    WALLPLAY_PROTOCOL: '1',
    ...(shots ? { WALLPLAY_DEBUG_SHOTS: '1' } : {}),
  },
  stdio: 'inherit',
});
let exited: number | null = null;
let exitedAt = 0;
child.on('exit', (code) => {
  exited = code ?? -1;
  exitedAt = performance.now();
  log(`le jeu s'est fermé (code ${code})`);
});

const helloTimer = setTimeout(() => fail('pas de hello en 10 s'), HELLO_TIMEOUT_MS);
const received: string[] = [];
let endMessage: unknown = null;
let stopSentAt = 0;

const input = (ws: WebSocket, player: number, a: Partial<Record<'moveX' | 'moveY' | 'aimX' | 'aimY', number>>, b: Partial<Record<'jump' | 'fire' | 'action' | 'alt', boolean>> = {}) =>
  ws.send(JSON.stringify({
    type: 'input',
    player,
    axes: { moveX: 0, moveY: 0, aimX: 0, aimY: 0, ...a },
    buttons: { jump: false, fire: false, action: false, alt: false, ...b },
    pointer: null,
  }));

const done = new Promise<void>((resolve) => {
  wss.on('connection', (ws) => {
    let readyTimer: NodeJS.Timeout | undefined;
    ws.on('message', (data, isBinary) => {
      if (isBinary) return fail('trame binaire reçue');
      const parsed = parseGameMessage(data.toString());
      if (!parsed.ok) return fail(`message invalide : ${data.toString().slice(0, 200)} (${JSON.stringify(parsed)})`);
      const msg = parsed.message;
      received.push(msg.type);
      if (msg.type !== 'log') log('<-', JSON.stringify(msg).slice(0, 200));
      else log('<- log', msg.level, msg.message);

      if (msg.type === 'hello') {
        clearTimeout(helloTimer);
        log(`hello après ${((performance.now() - launchedAt) / 1000).toFixed(2)} s`);
        if (msg.token !== token) fail('mauvais jeton');
        if (msg.gameId !== manifest.id || msg.gameVersion !== manifest.version) fail('gameId ou gameVersion différents de game.json');
        ws.send(JSON.stringify({ type: 'welcome', protocol: 1, sessionId: 'essai' }));
        ws.send(JSON.stringify({ type: 'level', level }));
        readyTimer = setTimeout(() => fail('pas de ready en 30 s'), READY_TIMEOUT_MS);
      } else if (msg.type === 'ready') {
        clearTimeout(readyTimer);
        ws.send(JSON.stringify({ type: 'start' }));
        runScript(ws);
      } else if (msg.type === 'end') {
        endMessage = msg;
        if (received.filter((t) => t === 'end').length > 1) fail('end envoyé plusieurs fois');
        if (scenario === 'goal') {
          if (msg.winner !== 0) fail(`gagnant attendu : 0, reçu ${msg.winner}`);
          setTimeout(() => stop(ws), 1500);
        }
      } else if (msg.type === 'bye') {
        resolve();
      }
    });
    ws.on('close', () => resolve());
  });
});

const stop = (ws: WebSocket) => {
  log('-> stop');
  stopSentAt = performance.now();
  ws.send(JSON.stringify({ type: 'stop', reason: 'user' }));
};

const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));

async function runScript(ws: WebSocket) {
  if (scenario === 'goal') return;
  // joueur 0 : court à droite et saute ; joueur 1 : marche à gauche puis vise en haut à droite
  input(ws, 0, { moveX: 1 }, { fire: true });
  if (playerCount > 1) input(ws, 1, { moveX: -1 });
  await wait(700);
  input(ws, 0, { moveX: 1 }, { fire: true, jump: true });
  await wait(400);
  input(ws, 0, { moveX: 1 }, { fire: true });
  await wait(600);
  log('-> pause');
  ws.send(JSON.stringify({ type: 'pause' }));
  await wait(1000);
  log('-> resume');
  ws.send(JSON.stringify({ type: 'resume' }));
  input(ws, 0, {}, {});
  if (playerCount > 1) input(ws, 1, { aimX: 0.7, aimY: -0.7 }, {});
  await wait(300);
  // portails : bleu à droite (clavier : direction du déplacement), orange vers le haut (stick droit)
  input(ws, 0, { moveX: 1 }, { action: true });
  await wait(200);
  input(ws, 0, {}, {});
  input(ws, 0, { aimX: 0, aimY: -1 }, { alt: true });
  await wait(200);
  input(ws, 0, {}, {});
  if (playerCount > 1) input(ws, 1, { aimX: 0.7, aimY: -0.7 }, { action: true });
  await wait(2500);
  stop(ws);
}

const overall = setTimeout(() => {
  fail('le test a dépassé 60 s');
  child.kill();
}, 60_000);

await done;
// le jeu doit se fermer dans les 3 s qui suivent stop
const deadline = (stopSentAt || performance.now()) + STOP_GRACE_MS;
while (exited === null && performance.now() < deadline) await wait(50);
if (exited === null) {
  fail('le jeu ne s\'est pas fermé dans les 3 s après stop');
  child.kill();
} else if (stopSentAt) {
  log(`fermeture ${((exitedAt - stopSentAt) / 1000).toFixed(2)} s après stop`);
}
clearTimeout(overall);
wss.close();

for (const t of ['hello', 'ready', 'end', 'bye']) if (!received.includes(t)) fail(`message ${t} jamais reçu`);
const summary = { scenario, players: playerCount, received, end: endMessage, problems };
console.log(JSON.stringify(summary, null, 2));
process.exit(problems.length ? 1 : 0);
