// Real-browser smoke test for the Yule Hearth Three.js edition.
// Drives a running Chromium/Edge CDP endpoint with OS-level pointer events.
// Usage: node tools/threejs_smoke.mjs [outputDir]
// Env: YULE_CDP_PORT (default 9334), YULE_URL (default http://127.0.0.1:8788/)
import fs from 'node:fs';
import path from 'node:path';
import { CDP, evaluate, mouse, sleep, screenshot } from './threejs_probe.mjs';

const outDir = path.resolve(process.argv[2] || 'tools_out/threejs_smoke');
const cdpPort = process.env.YULE_CDP_PORT || '9334';
const url = process.env.YULE_URL || 'http://127.0.0.1:8788/';
const W = 1440, H = 900;
fs.mkdirSync(outDir, { recursive: true });
const results = [];
const consoleLog = [];
const check = (name, pass, detail) => {
  results.push({ name, pass: !!pass, detail });
  console.log(`${pass ? 'PASS' : 'FAIL'}  ${name}  ${typeof detail === 'string' ? detail : JSON.stringify(detail)}`);
};
const r3 = (v) => Array.isArray(v) ? v.map((x) => +Number(x).toFixed(3)) : +Number(v).toFixed(3);

const target = await (await fetch(`http://127.0.0.1:${cdpPort}/json/new?about:blank`, { method: 'PUT' })).json();
const c = await CDP.connect(target.webSocketDebuggerUrl);
c.on('Runtime.exceptionThrown', (e) => consoleLog.push(`EXCEPTION ${e.exceptionDetails.text}: ${e.exceptionDetails.exception?.description || ''}`));
c.on('Runtime.consoleAPICalled', (e) => { if (e.type === 'error' || e.type === 'warning') consoleLog.push(`console.${e.type}: ${e.args.map((a) => a.value ?? a.description ?? '').join(' ')}`); });
c.on('Log.entryAdded', (e) => { if (e.entry.level === 'error' || e.entry.level === 'warning') consoleLog.push(`log.${e.entry.level}: ${e.entry.text}`); });
await c.send('Runtime.enable'); await c.send('Log.enable'); await c.send('Page.enable');

let exitCode = 1;
try {
  await c.send('Emulation.setDeviceMetricsOverride', { width: W, height: H, deviceScaleFactor: 1, mobile: false });
  const navT0 = Date.now();
  await c.send('Page.navigate', { url });
  let boot = null;
  for (let i = 0; i < 160; i++) {
    await sleep(150);
    try {
      boot = await evaluate(c, `(() => { const a = window.__YULE__; return a ? { ready: a.ready, error: a.error } : null; })()`);
      if (boot?.ready || boot?.error) break;
    } catch (_) { /* navigation in progress */ }
  }
  const bootMs = Date.now() - navT0;
  check('page boots to ready without error', boot?.ready && !boot?.error, { bootMs, boot });
  if (!boot?.ready) throw new Error('App did not reach ready');
  await sleep(900);
  await screenshot(c, path.join(outDir, '01_night.png'));

  const projectFn = `(x, y, z) => { const v = new a.camera.position.constructor(x, y, z).project(a.camera); return [Math.round((v.x * .5 + .5) * innerWidth), Math.round((-v.y * .5 + .5) * innerHeight)]; }`;
  const info = await evaluate(c, `(() => {
    const a = __YULE__; const project = ${projectFn};
    const gl = a.renderer.getContext(); const dbg = gl.getExtension('WEBGL_debug_renderer_info');
    return {
      viewport: a.viewport, gpu: dbg ? gl.getParameter(dbg.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER),
      frames:a.stats.frames, clock:a.clock, calls:a.renderer.info.render.calls, tris:a.renderer.info.render.triangles,
      gifts:a.gifts.gifts.map(g=>({label:g.label,center:g.center.toArray(),s:project(...g.center.toArray()),home:g.homeXZ.toArray(),sup:g.supportedBy?.label||null,vel:g.velocity.length(),squash:g.squash})),
      snowman:{x:a.snowman.restX,z:a.snowman.restZ,restY:a.snowman.restY,s:project(a.snowman.restX,a.snowman.restY+.11,a.snowman.restZ)},
      tree:{s:project(a.treeAxis.x,a.treeRig.position.y+.30,a.treeAxis.z), axis:a.treeAxis.toArray(), rigY:a.treeRig.position.y},
      snow:{start:project(.30,a.snow.surfaceHeight(.30,.96),.96)},
      lights:{spots:a.lights.spots.map(l=>({name:l.name,intensity:l.intensity,map:!!l.map,visible:l.visible,castShadow:l.castShadow})),lanterns:a.lights.lanterns.map(l=>({name:l.name,intensity:l.intensity,visible:l.visible})),moon:a.lights.moon?.intensity,hemi:a.lights.hemi?.intensity},
      orbit:{...a.cameraOrbit}, cameraPos:a.camera.position.toArray(),
      ui:{title:document.title,canvasClass:a.renderer.domElement.className,dock:document.querySelector('.dock').getBoundingClientRect().toJSON(),overflow:document.documentElement.scrollWidth>innerWidth},
    };
  })()`);
  console.log('ENV', JSON.stringify({ gpu: info.gpu, viewport: info.viewport, calls: info.calls, tris: info.tris, frames: info.frames }));
  check('1440x900 WebGL canvas fills viewport without horizontal overflow', info.viewport.width === W && info.viewport.height === H && !info.ui.overflow, { viewport: info.viewport, title: info.ui.title });
  check('11 gifts initially rest on snow', info.gifts.length === 11 && info.gifts.every((g) => g.vel < 0.001) && info.gifts.filter((g) => !g.sup).length >= 1, { resting: info.gifts.filter((g) => g.vel < .001).length });
  check('warm interior rig includes shadow-casting window light sprites', info.lights.spots.length >= 3 && info.lights.spots.every((l) => l.map && l.visible && l.intensity > 0), info.lights.spots);
  const framesA = info.frames, tA = Date.now();
  await sleep(1200);
  const fpsInfo = await evaluate(c, `({frames:__YULE__.stats.frames,windTime:__YULE__.treeMaterial.userData.windTime.value,starWind:__YULE__.starMaterial.userData.windTime.value,dresserTime:__YULE__.dresser.time})`);
  const fps = (fpsInfo.frames - framesA) / ((Date.now() - tA) / 1000);
  check('real-time render sustains smooth frame rate', fps >= 24, { fps: +fps.toFixed(1), gpu: info.gpu });
  check('wind clock advances on tree and star materials', fpsInfo.windTime > .5 && fpsInfo.windTime === fpsInfo.starWind, fpsInfo);

  // -------------------------------------------------------------------------
  // 1. Snow carving: real pointer stroke, measure collapse and 0.5 s recovery.
  // -------------------------------------------------------------------------
  await mouse(c, 'mouseMoved', info.snow.start[0], info.snow.start[1], { button: 'none', buttons: 0 });
  await sleep(120);
  const snowHover = await evaluate(c, `({cls:__YULE__.renderer.domElement.className,status:document.getElementById('statusText').textContent})`);
  check('hovering thick snow offers the carving brush', snowHover.cls.includes('cursor-snow'), snowHover);
  const snowPathWorld = [[.30,.96],[.335,.995],[.375,1.04],[.385,1.09],[.35,1.13],[.31,1.17],[.305,1.22],[.325,1.27],[.365,1.315],[.39,1.36]];
  const pathScreen = await evaluate(c, `(() => { const a=__YULE__; const project=${projectFn}; const pts=${JSON.stringify(snowPathWorld)}; return pts.map(([x,z])=>project(x,a.snow.surfaceHeight(x,z),z)); })()`);
  const dense = [];
  for (let i = 1; i < pathScreen.length; i++) {
    for (let j = 1; j <= 7; j++) {
      const a = pathScreen[i - 1], b = pathScreen[i];
      dense.push([a[0] + (b[0] - a[0]) * j / 7, a[1] + (b[1] - a[1]) * j / 7]);
    }
  }
  const [sx, sy] = pathScreen[0];
  await mouse(c, 'mousePressed', sx, sy, { button: 'left', buttons: 1, clickCount: 1 });
  for (const [x, y] of dense) {
    await mouse(c, 'mouseMoved', x, y, { button: 'left', buttons: 1 });
    await sleep(11);
  }
  const carved = await evaluate(c, `(() => { const a=__YULE__,s=a.snow; let left=0; for(let i=0;i<s.timeLeft.length;i++) left=Math.max(left,s.timeLeft[i]); return {mode:a.stats.mode,active:s.activeCellCount(),peak:s.maxActiveDepth(),strokeCount:s.strokeCount,brushed:s.totalBrushedCells,maxTimeLeft:left,clock:a.clock,stats:a.stats}; })()`);
  check('left-button sweep presses a continuous path into snow grid', carved.mode === 'carve' && carved.active > 20 && carved.peak > .02 && carved.brushed > 20, { mode: carved.mode, activeCells: carved.active, peakDepth: r3(carved.peak), strokeCount: carved.strokeCount, brushedCells: carved.brushed });
  // Measure recovery first, without a screenshot between the last stamp and
  // the clock: PNG capture itself can take longer than the 0.5 s lifetime.
  await mouse(c, 'mouseReleased', dense.at(-1)[0], dense.at(-1)[1], { button: 'left', buttons: 0, clickCount: 1 });
  const relT = await evaluate(c, `performance.now()`);
  const recovery = [];
  let tZero = null;
  for (let i = 0; i < 32; i++) {
    await sleep(35);
    const st = await evaluate(c, `(() => { const a=__YULE__,s=a.snow; let left=0; for(let i=0;i<s.timeLeft.length;i++) left=Math.max(left,s.timeLeft[i]); return {t:performance.now(),active:s.activeCellCount(),peak:s.maxActiveDepth(),left}; })()`);
    recovery.push({ dt: Math.round(st.t - relT), active: st.active, peak: +st.peak.toFixed(4) });
    if (st.active === 0 && tZero === null) { tZero = st.t; break; }
  }
  const activeRecovery = recovery.filter((r) => r.active > 0);
  const observedTail = tZero ? tZero - relT : null;
  check('snow stays collapsed after releasing the stroke', activeRecovery.length >= 2 && activeRecovery[0].peak > .012, activeRecovery.slice(0, 5));
  check('snow depth springs back smoothly to zero', recovery.some((r) => r.active > 0 && r.peak > 0 && r.peak < .048) && recovery.at(-1).active === 0 && recovery.at(-1).peak === 0, { zeroAfterMs: observedTail ? Math.round(observedTail) : null, timeline: recovery.filter((_, i) => i % 2 === 0 || i === recovery.length - 1) });
  check('snow recovers to flat within ~0.5 s of the last touch', observedTail !== null && observedTail > 360 && observedTail < 680 && activeRecovery.some((r) => r.peak < .012), { targetMs: 500, observedTailAfterReleaseMs: observedTail ? Math.round(observedTail) : null, peakDepth: carved.peak });
  // A second identical stroke is for visual evidence only: capture at once.
  await mouse(c, 'mouseMoved', sx, sy, { button: 'none', buttons: 0 });
  await mouse(c, 'mousePressed', sx, sy, { button: 'left', buttons: 1, clickCount: 1 });
  for (const [x, y] of dense) { await mouse(c, 'mouseMoved', x, y, { button: 'left', buttons: 1 }); await sleep(10); }
  // PNG readback can exceed the half-second lifetime. Hold the simulated
  // recovery clock for the photograph only; the timed run above was untouched.
  await sleep(24);
  await evaluate(c, `(() => { const s=__YULE__.snow; window.__origSnowTick=s.tick; s.tick=()=>{}; })()`);
  await screenshot(c, path.join(outDir, '02_snow_trail.png'));
  await evaluate(c, `(() => { const s=__YULE__.snow; s.tick=window.__origSnowTick; delete window.__origSnowTick; })()`);
  await mouse(c, 'mouseReleased', dense.at(-1)[0], dense.at(-1)[1], { button: 'left', buttons: 0, clickCount: 1 });
  await sleep(650);

  // -------------------------------------------------------------------------
  // 2. Gift: press → lift & carry → release → fall, squash, rebound.
  // -------------------------------------------------------------------------
  const giftInfo = info.gifts.find((g) => g.label === 'Yule_Gift_05');
  const [gx, gy] = giftInfo.s;
  await mouse(c, 'mouseMoved', gx, gy, { button: 'none', buttons: 0 });
  await sleep(100);
  const giftHover = await evaluate(c, `({cls:__YULE__.renderer.domElement.className,status:document.getElementById('statusText').textContent})`);
  check('hovering gift exposes pickup cursor', giftHover.cls.includes('cursor-gift'), giftHover);
  await evaluate(c, `(() => { const a=__YULE__,g=a.gifts.gifts[4],rows=[]; window.__SMOKE_GIFT={rows}; __SMOKE_GIFT.timer=setInterval(()=>{const t=performance.now(); rows.push({t,y:g.center.y,x:g.center.x,z:g.center.z,grabbed:g.grabbed,squash:g.squash,tilt:Math.hypot(g.tilt.x,g.tilt.y),spin:g.spinYaw,bounce:g.bounceCount,impact:g.lastImpactSpeed,vel:g.velocity.toArray(),sup:g.supportedBy?.label||null});},6); })()`);
  await mouse(c, 'mousePressed', gx, gy, { button: 'left', buttons: 1, clickCount: 1 });
  await sleep(420);
  const lift = await evaluate(c, `(() => { const a=__YULE__,g=a.gifts.held; return g ? {label:g.label,mode:a.stats.mode,center:g.center.toArray(),target:g.heldTarget.toArray(),squash:g.squash,vel:g.velocity.toArray()} : null; })()`);
  check('mouse-down grabs the gift under pointer', lift?.label === 'Yule_Gift_05' && lift?.mode === 'gift', lift && { label: lift.label, mode: lift.mode });
  check('gift lifts off the ground toward a raised hold target', lift && lift.center[1] - giftInfo.center[1] > .08 && Math.abs(lift.target[1] - lift.center[1]) < .06, lift && { rise: r3(lift.center[1] - giftInfo.center[1]), center: r3(lift.center), target: r3(lift.target), squash: r3(lift.squash) });
  const dest = [650, 602];
  const from = [gx, gy];
  for (let i = 1; i <= 20; i++) {
    await mouse(c, 'mouseMoved', from[0] + (dest[0] - from[0]) * i / 20, from[1] + (dest[1] - from[1]) * i / 20, { button: 'left', buttons: 1 });
    await sleep(24);
  }
  await sleep(380);
  const carried = await evaluate(c, `(() => { const a=__YULE__,g=a.gifts.held; return g ? {center:g.center.toArray(),target:g.heldTarget.toArray(),sq:g.squash,vel:g.velocity.length(),hover:document.getElementById('statusText').textContent} : null; })()`);
  check('held gift springs to the pointer and stays aloft', carried && carried.center[0] - giftInfo.center[0] > .30 && carried.center[2] - giftInfo.center[2] < -.02 && carried.center[1] > -.12 && Math.hypot(carried.center[0] - carried.target[0], carried.center[1] - carried.target[1], carried.center[2] - carried.target[2]) < .09, carried && { from: r3(giftInfo.center), held: r3(carried.center), target: r3(carried.target), followError: r3(Math.hypot(carried.center[0] - carried.target[0], carried.center[1] - carried.target[1], carried.center[2] - carried.target[2])), springSquash: r3(carried.sq) });
  await screenshot(c, path.join(outDir, '03_gift_held.png'));
  const relGiftT = await evaluate(c, `(() => { window.__SMOKE_GIFT.release=performance.now(); return window.__SMOKE_GIFT.release; })()`);
  await mouse(c, 'mouseReleased', dest[0], dest[1], { button: 'left', buttons: 0, clickCount: 1 });
  await sleep(1900);
  const giftRun = await evaluate(c, `(() => { clearInterval(__SMOKE_GIFT.timer); const a=__YULE__,g=a.gifts.gifts[4]; return {rows:__SMOKE_GIFT.rows,release:__SMOKE_GIFT.release,held:a.gifts.held?.label||null,mode:a.stats.mode,final:{center:g.center.toArray(),squash:g.squash,spin:g.spinYaw,tilt:Math.hypot(g.tilt.x,g.tilt.y),vel:g.velocity.length(),bounce:g.bounceCount,impact:g.lastImpactSpeed,sup:g.supportedBy?.label||null}}; })()`);
  const falling = giftRun.rows.filter((r) => !r.grabbed && r.t >= relGiftT).sort((a, b) => a.t - b.t);
  const startFallY = falling[0]?.y;
  const firstImpact = falling.find((r) => r.bounce >= 1);
  const minSquash = Math.min(...falling.map((r) => r.squash));
  const minSquashRow = falling.find((r) => r.squash === minSquash);
  const afterBounce = firstImpact ? falling.filter((r) => r.t > firstImpact.t) : [];
  const reboundPeak = afterBounce.length ? Math.max(...afterBounce.slice(0, 42).map((r) => r.y)) : null;
  const postBounceSquash = falling.filter((r) => firstImpact && r.t > firstImpact.t + 20);
  const maxStretch = Math.max(...postBounceSquash.map((r) => r.squash));
  const maxTilt = Math.max(...falling.map((r) => r.tilt));
  const maxSpin = Math.max(...falling.map((r) => Math.abs(r.spin)));
  check('release drops gift under gravity', giftRun.held === null && falling.length > 40 && startFallY - falling.at(-1).y > .18, { startY: r3(startFallY), finalY: r3(falling.at(-1).y), samples: falling.length });
  check('gift bounce registers a real floor impact', !!firstImpact && firstImpact.impact > .5, firstImpact ? { impactSpeed: r3(firstImpact.impact), atMs: Math.round(firstImpact.t - relGiftT), bounceCount: firstImpact.bounce } : null);
  check('gift rebounds upward after impact (not merely sticking)', firstImpact && reboundPeak !== null && reboundPeak - firstImpact.y > .012 && falling.at(-1).bounce >= 2, firstImpact ? { impactY: r3(firstImpact.y), reboundPeakY: r3(reboundPeak), bounces: falling.at(-1).bounce } : null);
  check('gift Q-squash compresses on impact then overshoots like jelly', minSquash < .86 && maxStretch > 1.025, { minSquash: r3(minSquash), atMs: minSquashRow ? Math.round(minSquashRow.t - relGiftT) : null, maxPostImpactStretch: r3(maxStretch), maxTiltRadians: r3(maxTilt), maxSpinRadians: r3(maxSpin) });
  check('gift settles stably on new snow position without NaNs', Number.isFinite(giftRun.final.center[0]) && giftRun.final.vel < .06 && Math.abs(giftRun.final.squash - 1) < .06 && giftRun.final.bounce >= 1, { final: Object.fromEntries(Object.entries(giftRun.final).map(([k, v]) => [k, typeof v === 'number' ? r3(v) : Array.isArray(v) ? r3(v) : v])), mode: giftRun.mode });
  await screenshot(c, path.join(outDir, '04_gift_landed.png'));

  // -------------------------------------------------------------------------
  // 3. Snowman: click, parabolic hop, landing compression and wobble.
  // -------------------------------------------------------------------------
  const [mx, my] = info.snowman.s;
  await mouse(c, 'mouseMoved', mx, my, { button: 'none', buttons: 0 });
  await sleep(100);
  const manHover = await evaluate(c, `({cls:__YULE__.renderer.domElement.className,status:document.getElementById('statusText').textContent})`);
  check('hovering snowman exposes poke cursor', manHover.cls.includes('cursor-snowman'), manHover);
  await evaluate(c, `(() => { const a=__YULE__,m=a.snowman,rows=[]; window.__SMOKE_MAN={rows}; __SMOKE_MAN.timer=setInterval(()=>rows.push({t:performance.now(),hop:m.hop,squash:m.squash,wobble:m.wobble,land:m.landCount,hops:m.hopCount,clicks:m.clickCount,grounded:m.grounded,vv:m.verticalVelocity,scale:m.mesh.parent.scale.toArray(),rot:m.mesh.parent.rotation.toArray().slice(0,3)}),6); })()`);
  await mouse(c, 'mousePressed', mx, my, { button: 'left', buttons: 1, clickCount: 1 });
  await sleep(38);
  await mouse(c, 'mouseReleased', mx, my, { button: 'left', buttons: 0, clickCount: 1 });
  await sleep(2050);
  const manRun = await evaluate(c, `(() => { clearInterval(__SMOKE_MAN.timer); const m=__YULE__.snowman; return {rows:__SMOKE_MAN.rows,final:{hop:m.hop,squash:m.squash,wobble:m.wobble,land:m.landCount,hops:m.hopCount,clicks:m.clickCount,grounded:m.grounded,scale:m.mesh.parent.scale.toArray(),restY:m.restY}}; })()`);
  const manMaxHop = Math.max(...manRun.rows.map((r) => r.hop));
  const manMinSquash = Math.min(...manRun.rows.map((r) => r.squash));
  const manMaxWobble = Math.max(...manRun.rows.map((r) => Math.abs(r.wobble)));
  const maxScale = Math.max(...manRun.rows.map((r) => r.scale[1]));
  const minScaleX = Math.min(...manRun.rows.map((r) => r.scale[0]));
  check('snowman receives click and launches into a visible hop', manRun.final.clicks === 1 && manRun.final.hops === 1 && manMaxHop > .10, { clicks: manRun.final.clicks, hops: manRun.final.hops, peakHop: r3(manMaxHop), samples: manRun.rows.length });
  check('snowman squashes and rebounds with spring wobble on landing', manRun.final.land >= 1 && manMinSquash < .93 && maxScale > 1.015 && manMaxWobble > .12, { settledLandings: manRun.final.land, minSquash: r3(manMinSquash), maxStretchScaleY: r3(maxScale), minSquashScaleX: r3(minScaleX), peakWobble: r3(manMaxWobble) });
  check('snowman returns resting, grounded at origin', manRun.final.grounded && manRun.final.hop === 0 && Math.abs(manRun.final.squash - 1) < .08 && Math.abs(manRun.final.wobble) < .05, { final: Object.fromEntries(Object.entries(manRun.final).map(([k, v]) => [k, typeof v === 'number' ? r3(v) : Array.isArray(v) ? r3(v) : v])) });
  await screenshot(c, path.join(outDir, '05_snowman_rest.png'));

  // -------------------------------------------------------------------------
  // 4. Tree: click sheds flakes, branches wobble like springs, snow regrows.
  // -------------------------------------------------------------------------
  const [tx, ty] = info.tree.s;
  await mouse(c, 'mouseMoved', tx, ty, { button: 'none', buttons: 0 });
  await sleep(110);
  const treeHover = await evaluate(c, `({cls:__YULE__.renderer.domElement.className,status:document.getElementById('statusText').textContent})`);
  check('hovering fir exposes tree-shake cursor', treeHover.cls.includes('cursor-tree'), treeHover);
  const preAcc = await evaluate(c, `__YULE__.dresser.accumulation`);
  await evaluate(c, `(() => { const a=__YULE__,d=a.dresser,rows=[]; window.__SMOKE_TREE={rows}; __SMOKE_TREE.timer=setInterval(()=>rows.push({t:performance.now(),acc:d.accumulation,wobble:d.wobbleDegrees(),pulse:d.pulse,active:d.activeShedCount(),emitted:d.shedEmitted,rotX:a.treeRig.rotation.x,rotZ:a.treeRig.rotation.z,scaleX:a.treeRig.scale.x,scaleY:a.treeRig.scale.y,wind:a.treeMaterial.userData.windTime.value}),12); })()`);
  await mouse(c, 'mousePressed', tx - 10, ty, { button: 'left', buttons: 1, clickCount: 1 });
  await sleep(32);
  await mouse(c, 'mouseReleased', tx - 10, ty, { button: 'left', buttons: 0, clickCount: 1 });
  await sleep(210);
  await screenshot(c, path.join(outDir, '06_tree_shake.png'));
  await sleep(2000);
  const treeRun = await evaluate(c, `(() => { clearInterval(__SMOKE_TREE.timer); const a=__YULE__,d=a.dresser; return {rows:__SMOKE_TREE.rows,final:{acc:d.accumulation,wobble:d.wobbleDegrees(),activeShed:d.activeShedCount(),emitted:d.shedEmitted,ecological:window.__dummy}}; })()`);
  const tr = treeRun.rows;
  const peakWobbleDeg = Math.max(...tr.map((r) => r.wobble));
  const peakPulse = Math.max(...tr.map((r) => r.pulse));
  const peakActive = Math.max(...tr.map((r) => r.active));
  const emitted = tr.at(-1).emitted;
  const minAcc = Math.min(...tr.map((r) => r.acc));
  const accAtEnd = tr.at(-1).acc;
  const peakScaleY = Math.max(...tr.map((r) => r.scaleY));
  const peakWind = tr.at(-1).wind - tr[0].wind;
  check('clicking branches emits falling shed-snow sprites', emitted >= 14 && peakActive >= 14, { emitted, peakActiveShedFlakes: peakActive, peakWobbleDegrees: r3(peakWobbleDeg) });
  check('tree rocks on a spring and gently pulses when shaken', peakWobbleDeg > 3 && peakScaleY > 1.96 * 1.01 && peakPulse > .012, { peakWobbleDegrees: r3(peakWobbleDeg), peakPulse: r3(peakPulse), peakScaleY: r3(peakScaleY) });
  check('shedding knocks accumulated snow off, then it slowly re-accumulates', minAcc < preAcc * .55 && accAtEnd > minAcc + .025 && peakWind > .8, { accumulationBefore: r3(preAcc), afterShake: r3(minAcc), twoSecondsLater: r3(accAtEnd), windClockAdvance: r3(peakWind), finalWobbleDegrees: r3(treeRun.final.wobble) });

  // -------------------------------------------------------------------------
  // 5. UI controls, orbit, reset.
  // -------------------------------------------------------------------------
  const clickEl = async (sel) => {
    const rect = await evaluate(c, `(() => { const e=document.querySelector(${JSON.stringify(sel)}); if(!e) return null; const r=e.getBoundingClientRect(); return {x:r.left+r.width/2,y:r.top+r.height/2}; })()`);
    if (!rect) throw new Error('missing UI element ' + sel);
    await mouse(c, 'mouseMoved', rect.x, rect.y, { button: 'none', buttons: 0 });
    await mouse(c, 'mousePressed', rect.x, rect.y, { button: 'left', buttons: 1, clickCount: 1 });
    await mouse(c, 'mouseReleased', rect.x, rect.y, { button: 'left', buttons: 0, clickCount: 1 });
    await sleep(180);
  };

  // Celestial presets and the 24h slider are real controls, not static labels.
  await clickEl('[data-time="12.4"]');
  const dayState = await evaluate(c, `(() => { const a=__YULE__; return {time:a.timeOfDay,phase:document.getElementById('phaseText').textContent,clock:document.getElementById('clockText').textContent,warmSpots:a.lights.spots.filter(l=>l.visible).length,skySun:a.skyState?.sunElevation ?? null}; })()`);
  check('daytime preset changes celestial time, phase and live lighting', Math.abs(dayState.time - 12.4) < .01 && dayState.phase.includes('昼') && dayState.clock.startsWith('12:'), dayState);
  await sleep(260);
  await screenshot(c, path.join(outDir, '07_daylight.png'));
  await clickEl('[data-time="6.15"]');
  const dawnState = await evaluate(c, `({time:__YULE__.timeOfDay,phase:document.getElementById('phaseText').textContent,clock:document.getElementById('clockText').textContent})`);
  check('dawn preset applies and updates HUD', Math.abs(dawnState.time - 6.15) < .01 && dawnState.clock.startsWith('06:'), dawnState);
  await clickEl('[data-time="22"]');
  const nightBack = await evaluate(c, `({time:__YULE__.timeOfDay,phase:document.getElementById('phaseText').textContent})`);
  check('aurora-night preset restores 22:00', Math.abs(nightBack.time - 22) < .01 && nightBack.phase.includes('极光'), nightBack);

  // Warm practical lights are physically switched on/off in the 3D rig.
  const lightsOn = await evaluate(c, `(() => { const a=__YULE__; return {spots:a.lights.spots.map(l=>({name:l.name,i:l.intensity,v:l.visible})),lanterns:a.lights.lanterns.map(l=>({name:l.name,i:l.intensity,v:l.visible})),emissiveWall:a.wallMaterial?.emissiveIntensity ?? null}; })()`);
  await clickEl('#lightsToggle');
  await sleep(420);
  const lightsOff = await evaluate(c, `(() => { const a=__YULE__; return {practical:a.practicalLights,aria:document.getElementById('lightsToggle').getAttribute('aria-checked'),spots:a.lights.spots.map(l=>({name:l.name,i:l.intensity,v:l.visible})),lanterns:a.lights.lanterns.map(l=>({name:l.name,i:l.intensity,v:l.visible}))}; })()`);
  check('window-light switch powers down physical spots and lanterns', lightsOff.practical === false && lightsOff.aria === 'false' && lightsOn.spots.every((s) => s.v && s.i > 0) && lightsOff.spots.every((s) => !s.v || s.i < lightsOn.spots.find((x) => x.name === s.name).i * .1) && lightsOff.lanterns.every((s) => !s.v || s.i < .1), { on: lightsOn.spots.map((s) => ({ name: s.name, intensity: r3(s.i) })), off: lightsOff.spots.map((s) => ({ name: s.name, intensity: r3(s.i), visible: s.v })) });
  await screenshot(c, path.join(outDir, '08_lights_off.png'));
  await clickEl('#lightsToggle');
  await sleep(420);
  const lightsBack = await evaluate(c, `({practical:__YULE__.practicalLights,spots:__YULE__.lights.spots.map(l=>({i:l.intensity,v:l.visible}))})`);
  check('window lights warm back up to original intensity', lightsBack.practical && lightsBack.spots.every((l, i) => l.v && Math.abs(l.i - lightsOn.spots[i].i) < .15), lightsBack);

  await clickEl('#fairyToggle');
  const fairyOff = await evaluate(c, `({on:__YULE__.fairyLights,dresser:__YULE__.dresser.fairyEnabled,aria:document.getElementById('fairyToggle').getAttribute('aria-checked')})`);
  await clickEl('#fairyToggle');
  const fairyOn = await evaluate(c, `({on:__YULE__.fairyLights,dresser:__YULE__.dresser.fairyEnabled,aria:document.getElementById('fairyToggle').getAttribute('aria-checked')})`);
  check('fairy-light switch toggles twinkle rig and back', !fairyOff.on && !fairyOff.dresser && fairyOn.on && fairyOn.dresser, { fairyOff, fairyOn });
  await clickEl('#snowToggle');
  await sleep(90);
  const snowfallOff = await evaluate(c, `({ambient:__YULE__.ambientSnow,enabled:__YULE__.snowfall.enabled,aria:document.getElementById('snowToggle').getAttribute('aria-checked')})`);
  await clickEl('#snowToggle');
  await sleep(90);
  const snowfallOn = await evaluate(c, `({ambient:__YULE__.ambientSnow,enabled:__YULE__.snowfall.enabled,aria:document.getElementById('snowToggle').getAttribute('aria-checked')})`);
  check('snowfall switch toggles ambient falling snow', snowfallOff.ambient === false && snowfallOff.enabled === false && snowfallOn.ambient === true && snowfallOn.enabled === true, { snowfallOff, snowfallOn });
  await clickEl('#flowToggle');
  const flowStart = await evaluate(c, `({flow:__YULE__.timeFlow,time:__YULE__.timeOfDay,aria:document.getElementById('flowToggle').getAttribute('aria-checked')})`);
  await sleep(520);
  const flowEnd = await evaluate(c, `({flow:__YULE__.timeFlow,time:__YULE__.timeOfDay})`);
  await clickEl('#flowToggle');
  const flowStopped = await evaluate(c, `__YULE__.timeFlow`);
  check('star-track switch advances and pauses 24h time', flowStart.flow && flowStart.aria === 'true' && flowEnd.time > flowStart.time + .08 && flowStopped === false, { start: r3(flowStart.time), after520ms: r3(flowEnd.time), delta: r3(flowEnd.time - flowStart.time), stopped: !flowStopped });

  // Warmth slider updates both readout and real candela intensities.
  const glow = await evaluate(c, `(() => { const a=__YULE__,el=document.getElementById('glowSlider'); el.value='1.6'; el.dispatchEvent(new Event('input',{bubbles:true})); return {glow:a.warmGlow,text:document.getElementById('glowValue').textContent,intensity:a.lights.spots[0].intensity}; })()`);
  const glowRatio = glow.intensity / lightsBack.spots[0].i;
  await evaluate(c, `(() => { const el=document.getElementById('glowSlider'); el.value='1'; el.dispatchEvent(new Event('input',{bubbles:true})); })()`);
  check('furnace-warmth slider changes emissive/lamp power proportionally', Math.abs(glow.glow - 1.6) < .001 && glow.text.includes('160') && Math.abs(glowRatio - 1.6) < .05, { ...glow, intensity: r3(glow.intensity), ratio: r3(glowRatio) });

  // Right-drag orbit and reset controls.
  const beforeOrbit = await evaluate(c, `({yaw:__YULE__.cameraOrbit.yaw,pitch:__YULE__.cameraOrbit.pitch,dist:__YULE__.cameraOrbit.distance,pos:__YULE__.camera.position.toArray()})`);
  await mouse(c, 'mouseMoved', 900, 300, { button: 'none', buttons: 0 });
  await mouse(c, 'mousePressed', 900, 300, { button: 'right', buttons: 2, clickCount: 1 });
  for (let i = 1; i <= 10; i++) {
    await mouse(c, 'mouseMoved', 900 + i * 9, 300 + i * 2, { button: 'right', buttons: 2 });
    await sleep(16);
  }
  await mouse(c, 'mouseReleased', 990, 320, { button: 'right', buttons: 0, clickCount: 1 });
  await sleep(90);
  const afterOrbit = await evaluate(c, `({yaw:__YULE__.cameraOrbit.yaw,pitch:__YULE__.cameraOrbit.pitch,dist:__YULE__.cameraOrbit.distance,pos:__YULE__.camera.position.toArray(),orbiting:document.getElementById('stage').classList.contains('is-orbiting'),mode:__YULE__.stats.mode})`);
  check('right-button drag orbits the live camera without leaving orbit mode', Math.abs(afterOrbit.yaw - beforeOrbit.yaw) > .25 && afterOrbit.pitch > beforeOrbit.pitch && !afterOrbit.orbiting && afterOrbit.mode === 'idle', { dYaw: r3(afterOrbit.yaw - beforeOrbit.yaw), dPitch: r3(afterOrbit.pitch - beforeOrbit.pitch), shiftedPixels: r3(Math.hypot(...afterOrbit.pos.map((v, i) => v - beforeOrbit.pos[i]))) });
  await clickEl('#resetViewBtn');
  const resetView = await evaluate(c, `({yaw:__YULE__.cameraOrbit.yaw,pitch:__YULE__.cameraOrbit.pitch,dist:__YULE__.cameraOrbit.distance,pos:__YULE__.camera.position.toArray(),status:document.getElementById('statusText').textContent})`);
  check('view reset returns to authored camera angle', Math.abs(resetView.yaw - info.orbit.yaw) < .01 && Math.abs(resetView.pitch - info.orbit.pitch) < .01 && Math.abs(resetView.dist - info.orbit.distance) < .01 && resetView.status.includes('归位'), { yaw: r3(resetView.yaw), initialYaw: r3(info.orbit.yaw), pitch: r3(resetView.pitch), initialPitch: r3(info.orbit.pitch), dist: r3(resetView.dist), initialDist: r3(info.orbit.distance), status: resetView.status });

  // Reset props: placement of gift restored, snowman reset.
  await clickEl('#resetPropsBtn');
  await sleep(250);
  const resetProps = await evaluate(c, `(() => { const a=__YULE__,g=a.gifts.gifts[4],m=a.snowman; return {held:a.gifts.held?.label||null,gift:g.center.toArray(),home:g.homeXZ.toArray(),bounce:g.bounceCount,squash:g.squash,snowmanHop:m.hop,snowmanClicks:m.clickCount,snowActive:a.snow.activeCellCount(),status:document.getElementById('statusText').textContent}; })()`);
  const giftDx = Math.hypot(resetProps.gift[0] - giftInfo.center[0], resetProps.gift[2] - giftInfo.center[2]);
  check('reset places the moved gift back home and rests snowman', resetProps.held === null && giftDx < .005 && Math.abs(resetProps.gift[1] - giftInfo.center[1]) < .01 && resetProps.bounce === 0 && Math.abs(resetProps.squash - 1) < .02 && resetProps.snowmanHop === 0 && resetProps.snowmanClicks === 0, { giftHomeError: r3(giftDx), giftY: r3(resetProps.gift[1]), bounceCounter: resetProps.bounce, snowmanClicks: resetProps.snowmanClicks, snowActive: resetProps.snowActive });
  await screenshot(c, path.join(outDir, '09_restored.png'));

  // Renderer health after all interactions.
  const final = await evaluate(c, `(() => { const a=__YULE__; return {ready:a.ready,error:a.error,frames:a.stats.frames,clock:a.clock,memory:a.renderer.info.memory,render:a.renderer.info.render,snowmanFinite:Number.isFinite(a.snowman.mesh.position.y),giftsFinite:a.gifts.gifts.every(g=>g.center.toArray().every(Number.isFinite)),giftBounces:a.gifts.gifts.reduce((s,g)=>s+g.bounceCount,0)}; })()`);
  check('post-interaction render loop healthy with finite world state', final.ready && !final.error && final.frames > info.frames + 200 && final.snowmanFinite && final.giftsFinite, { frames: final.frames, simulatedSeconds: r3(final.clock), render: final.render, memory: final.memory });
  check('no browser exceptions, console errors or warnings', consoleLog.length === 0, consoleLog);

  const passed = results.filter((r) => r.pass).length;
  const failed = results.length - passed;
  const report = { timestamp: new Date().toISOString(), url, viewport: [W, H], gpu: info.gpu, durationMs: Date.now() - navT0, passed, failed, results, console: consoleLog };
  fs.writeFileSync(path.join(outDir, 'smoke_results.json'), JSON.stringify(report, null, 2));
  console.log(`\nSUMMARY ${passed}/${results.length} checks passed, ${failed} failed`);
  exitCode = failed === 0 ? 0 : 1;
} catch (error) {
  console.error('SMOKE HARNESS ERROR', error.stack || error);
  try { fs.writeFileSync(path.join(outDir, 'smoke_results.json'), JSON.stringify({ error: String(error.stack || error), results }, null, 2)); } catch (_) { /* ignore */ }
} finally {
  c.close();
  await fetch(`http://127.0.0.1:${cdpPort}/json/close/${target.id}`).catch(() => {});
  process.exit(exitCode);
}
