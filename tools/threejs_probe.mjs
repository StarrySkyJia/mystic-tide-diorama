// Browser probe for the Three.js Yule Hearth delivery.
// Requires a Chromium/Edge CDP endpoint, e.g. msedge --headless=new --remote-debugging-port=9333.
// Usage: node tools/threejs_probe.mjs <output-dir> [width] [height] [url]
import fs from 'node:fs';
import path from 'node:path';

export class CDP {
  constructor(ws) {
    this.ws = ws; this.nextId = 1; this.pending = new Map(); this.listeners = new Map();
    ws.addEventListener('message', (ev) => {
      const msg = JSON.parse(String(ev.data));
      if (msg.id) {
        const p = this.pending.get(msg.id); this.pending.delete(msg.id);
        if (!p) return;
        if (msg.error) p.reject(new Error(`${p.method}: ${msg.error.message}`)); else p.resolve(msg.result);
      } else if (msg.method) {
        for (const fn of this.listeners.get(msg.method) || []) fn(msg.params || {});
      }
    });
    ws.addEventListener('close', () => { for (const p of this.pending.values()) p.reject(new Error('CDP socket closed')); this.pending.clear(); });
  }
  static async connect(url) {
    const ws = new WebSocket(url);
    await new Promise((resolve, reject) => { ws.addEventListener('open', resolve, { once: true }); ws.addEventListener('error', reject, { once: true }); });
    return new CDP(ws);
  }
  send(method, params = {}) {
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      this.pending.set(id, { resolve, reject, method });
      this.ws.send(JSON.stringify({ id, method, params }));
    });
  }
  on(method, fn) {
    if (!this.listeners.has(method)) this.listeners.set(method, []);
    this.listeners.get(method).push(fn);
  }
  close() { try { this.ws.close(); } catch (_) { /* already closed */ } }
}

export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

export async function evaluate(cdp, expression, awaitPromise = true) {
  const r = await cdp.send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise, userGesture: true });
  if (r.exceptionDetails) throw new Error(`JS evaluation failed: ${r.exceptionDetails.text} ${r.exceptionDetails.exception?.description || ''}`);
  return r.result?.value;
}

export async function screenshot(cdp, file) {
  const r = await cdp.send('Page.captureScreenshot', { format: 'png', fromSurface: true, captureBeyondViewport: false });
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, Buffer.from(r.data, 'base64'));
}

export async function mouse(cdp, type, x, y, { button = 'left', buttons = type === 'mousePressed' ? 1 : 0, clickCount = 0, modifiers = 0 } = {}) {
  await cdp.send('Input.dispatchMouseEvent', { type, x, y, button, buttons, clickCount, modifiers, pointerType: 'mouse' });
}

export async function drag(cdp, points, { button = 'left', holdMs = 18, steps = 20 } = {}) {
  const buttons = button === 'left' ? 1 : button === 'right' ? 2 : 4;
  const [first, ...rest] = points;
  await mouse(cdp, 'mouseMoved', first[0], first[1], { button: 'none', buttons: 0 });
  await mouse(cdp, 'mousePressed', first[0], first[1], { button, buttons, clickCount: 1 });
  let prev = first;
  for (const pt of rest) {
    for (let i = 1; i <= steps; i++) {
      const x = prev[0] + (pt[0] - prev[0]) * i / steps, y = prev[1] + (pt[1] - prev[1]) * i / steps;
      await mouse(cdp, 'mouseMoved', x, y, { button, buttons });
      await sleep(holdMs);
    }
    prev = pt;
  }
  await mouse(cdp, 'mouseReleased', prev[0], prev[1], { button, buttons: 0, clickCount: 1 });
}

async function main() {
  const outDir = path.resolve(process.argv[2] || 'tools_out/threejs_probe');
  const width = Number(process.argv[3] || 1440), height = Number(process.argv[4] || 900);
  const url = process.argv[5] || 'http://127.0.0.1:8788/';
  fs.mkdirSync(outDir, { recursive: true });
  const cdpPort = process.env.YULE_CDP_PORT || '9333';
  const target = await (await fetch(`http://127.0.0.1:${cdpPort}/json/new?about:blank`, { method: 'PUT' })).json();
  const cdp = await CDP.connect(target.webSocketDebuggerUrl);
  const log = [];
  cdp.on('Runtime.exceptionThrown', (e) => log.push(`EXCEPTION ${e.exceptionDetails.text}: ${e.exceptionDetails.exception?.description || ''}`.trim()));
  cdp.on('Runtime.consoleAPICalled', (e) => log.push(`console.${e.type}: ${e.args.map((a) => a.value ?? a.description ?? '').join(' ')}`));
  cdp.on('Log.entryAdded', (e) => { if (e.entry.level === 'error' || e.entry.level === 'warning') log.push(`log.${e.entry.level}: ${e.entry.text} ${e.entry.url || ''}`); });
  await cdp.send('Runtime.enable'); await cdp.send('Log.enable'); await cdp.send('Page.enable');
  await cdp.send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: false });
  await cdp.send('Page.navigate', { url });
  let status = null;
  const started = Date.now();
  for (let i = 0; i < 90; i++) {
    await sleep(500);
    try {
      status = await evaluate(cdp, `(() => { const a=window.__YULE__; if(!a) return {boot:'no app'}; return {ready:a.ready,error:a.error,stats:a.stats||null}; })()`);
      if (status.ready || status.error) break;
    } catch (e) { status = { evalError: String(e) }; }
  }
  console.log('STATUS', JSON.stringify(status));
  console.log('WAIT_MS', Date.now() - started);
  if (log.length) console.log('CONSOLE\n' + log.join('\n'));
  await sleep(900);
  await screenshot(cdp, path.join(outDir, 'first.png'));
  const extra = await evaluate(cdp, `(() => { const a=window.__YULE__; if(!a) return null; const gl=a.renderer?.getContext(); const dbg=gl?.getExtension('WEBGL_debug_renderer_info'); return { stats:a.stats, error:a.error, renderer: a.renderer ? {calls:a.renderer.info.render.calls,triangles:a.renderer.info.render.triangles, textures:a.renderer.info.memory.textures, geometries:a.renderer.info.memory.geometries} : null, gl: gl ? gl.getParameter(gl.VERSION) : null, gpu: gl && dbg ? gl.getParameter(dbg.UNMASKED_RENDERER_WEBGL) : null, viewport:a.viewport, lights: a.lights ? a.lights.spots.map(s=>({name:s.name,energy:s.intensity,hasMap:!!s.map,visible:s.visible})) : null, cameras: a.camera ? {pos:a.camera.position.toArray(), orbit:a.cameraOrbit}:null}; })()`);
  console.log('DETAIL', JSON.stringify(extra, null, 2));
  cdp.close();
  process.exit(0);
}

if (process.argv[1] && path.resolve(process.argv[1]) === path.resolve(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'))) main().catch((e) => { console.error(e); process.exit(1); });
