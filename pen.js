// ---------- Pen mode: handwriting in cells, letter recognition, iPad fit ----------
const undoStack = [];
let eraser = false, cur = null, pendKey = null, pendT = null, MODEL = null, waiting = new Set();
const LET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
function kbFocus(){ if (mode === 'kb') $('kb').focus({preventScroll:true}); }
function csz(){ return parseFloat($('grid').style.getPropertyValue('--cs')) || 40; }
function fit(){
  if (!P) return;
  const vw = document.documentElement.clientWidth, vh = window.innerHeight;
  const pad = Math.max(16, 0.03*vw)*2;
  const secW = vw >= 1000 ? Math.min(1240, vw) - pad - 300 - 24 : vw - pad;
  const barH = document.querySelector('.bar').offsetHeight || 64;
  let cs = Math.floor(Math.min((secW - 6)/P.W, (vh - barH - 24 - 6)/P.H));
  cs = Math.max(28, Math.min(60, cs));
  const g = $('grid'); g.style.setProperty('--cs', cs + 'px');
  const cv = $('ink'); if (!cv) return;
  const dpr = window.devicePixelRatio || 1;
  cv.style.width = P.W*cs + 'px'; cv.style.height = P.H*cs + 'px';
  cv.width = Math.round(P.W*cs*dpr); cv.height = Math.round(P.H*cs*dpr);
  drawInk();
}
function strokePath(ctx, pts, ox, oy, s){
  ctx.beginPath();
  if (pts.length === 1){ ctx.moveTo((ox+pts[0][0])*s, (oy+pts[0][1])*s); ctx.lineTo((ox+pts[0][0])*s+0.01, (oy+pts[0][1])*s); }
  else pts.forEach(([x,y],i) => i ? ctx.lineTo((ox+x)*s, (oy+y)*s) : ctx.moveTo((ox+x)*s, (oy+y)*s));
  ctx.stroke();
}
function inkColor(){ return getComputedStyle(document.body).color; }
function drawInk(){
  const cv = $('ink'); if (!cv || !P) return;
  const ctx = cv.getContext('2d'), dpr = window.devicePixelRatio || 1, cs = csz();
  ctx.setTransform(dpr,0,0,dpr,0,0); ctx.clearRect(0,0,cv.width,cv.height);
  ctx.lineCap = ctx.lineJoin = 'round'; ctx.strokeStyle = inkColor(); ctx.lineWidth = Math.max(1.6, cs*0.06);
  for (const k in ink){ const [r,c] = k.split(',').map(Number); for (const st of ink[k]) strokePath(ctx, st, c, r, cs); }
  if (cur && cur.pts.length){
    ctx.strokeStyle = eraser ? 'rgba(215,38,46,.6)' : inkColor(); if (eraser) ctx.lineWidth = cs*0.3;
    strokePath(ctx, cur.pts, 0, 0, cs);
  }
}
// ---- recognizer (small CNN trained on handwriting-style capital letters) ----
function b64f(o){ const bin = atob(o.data), n = bin.length, a = new Float32Array(n); for (let i=0;i<n;i++){ let v = bin.charCodeAt(i); if (v>127) v -= 256; a[i] = v*o.scale; } return a; }
fetch('model.json').then(r => r.json()).then(j => { MODEL = {}; for (const k in j) MODEL[k] = b64f(j[k]); for (const k of waiting) recognize(k); waiting.clear(); }).catch(()=>{});
function conv(x, H, W, C, w, b, O){
  const y = new Float32Array(H*W*O), acc = new Float32Array(O);
  for (let h=0;h<H;h++) for (let v=0;v<W;v++){
    acc.set(b);
    for (let ky=-1;ky<=1;ky++){ const ih=h+ky; if (ih<0||ih>=H) continue;
      for (let kx=-1;kx<=1;kx++){ const iw=v+kx; if (iw<0||iw>=W) continue;
        const xb=(ih*W+iw)*C, wb=((ky+1)*3+(kx+1))*C*O;
        for (let c=0;c<C;c++){ const xv=x[xb+c]; if (!xv) continue; const wr=wb+c*O; for (let o=0;o<O;o++) acc[o]+=xv*w[wr+o]; } } }
    const yb=(h*W+v)*O; for (let o=0;o<O;o++) y[yb+o] = acc[o] > 0 ? acc[o] : 0;
  }
  return y;
}
function pool(x, H, W, C){ const h2=H>>1, w2=W>>1, y=new Float32Array(h2*w2*C);
  for (let h=0;h<h2;h++) for (let v=0;v<w2;v++) for (let c=0;c<C;c++){
    let m=-1e9; for (let a=0;a<2;a++) for (let b=0;b<2;b++){ const t=x[((2*h+a)*W+2*v+b)*C+c]; if (t>m) m=t; } y[(h*w2+v)*C+c]=m; }
  return y; }
function dense(x, w, b, O, relu){ const y = Float32Array.from(b); const N = x.length;
  for (let i=0;i<N;i++){ const xv=x[i]; if (!xv) continue; const r=i*O; for (let o=0;o<O;o++) y[o]+=xv*w[r+o]; }
  if (relu) for (let o=0;o<O;o++) if (y[o]<0) y[o]=0; return y; }
function predict(img){
  const M = MODEL;
  let x = pool(conv(img,28,28,1,M.c1,M.b1,16),28,28,16);
  x = pool(conv(x,14,14,16,M.c2,M.b2,32),14,14,32);
  x = conv(x,7,7,32,M.c3,M.b3,64);
  x = dense(x, M.d1, M.e1, 128, true);
  const z = dense(x, M.d2, M.e2, 26, false), mx = Math.max(...z); let s = 0;
  const p = z.map(v => (s += Math.exp(v-mx), Math.exp(v-mx))); return p.map(v => v/s);
}
function raster(strokes){
  const pts = strokes.flat(); let x0=1e9,y0=1e9,x1=-1e9,y1=-1e9;
  for (const [x,y] of pts){ if(x<x0)x0=x; if(y<y0)y0=y; if(x>x1)x1=x; if(y>y1)y1=y; }
  const m = Math.max(x1-x0, y1-y0, 0.05), lw = 0.1*m, S = 80/(m+lw);
  const cw = Math.ceil((x1-x0+lw)*S)+2, ch = Math.ceil((y1-y0+lw)*S)+2;
  const cv = document.createElement('canvas'); cv.width = cw; cv.height = ch;
  const ctx = cv.getContext('2d'); ctx.lineCap = ctx.lineJoin = 'round'; ctx.lineWidth = lw*S; ctx.strokeStyle = '#000';
  for (const st of strokes) strokePath(ctx, st, -x0+lw/2+1/S, -y0+lw/2+1/S, S);
  const a = ctx.getImageData(0,0,cw,ch).data;
  let r0=ch,r1=-1,c0=cw,c1=-1; const B = new Uint8Array(cw*ch);
  for (let i=0;i<cw*ch;i++) if (a[i*4+3]>127){ B[i]=1; const r=(i/cw)|0, c=i%cw; if(r<r0)r0=r; if(r>r1)r1=r; if(c<c0)c0=c; if(c>c1)c1=c; }
  const img = new Float32Array(28*28); if (r1<0) return img;
  const h = r1-r0+1, w = c1-c0+1, s = 20/Math.max(h,w), th = Math.max(1,Math.round(h*s)), tw = Math.max(1,Math.round(w*s));
  const sum = new Float32Array(th*tw), cnt = new Float32Array(th*tw);
  for (let r=0;r<h;r++){ const ty = Math.min(th-1, Math.floor(r*th/h)); for (let c=0;c<w;c++){ const tx = Math.min(tw-1, Math.floor(c*tw/w)); const k=ty*tw+tx; sum[k]+=B[(r+r0)*cw+c+c0]; cnt[k]++; } }
  const oy = (28-th)>>1, ox = (28-tw)>>1;
  for (let r=0;r<th;r++) for (let c=0;c<tw;c++) img[(r+oy)*28+c+ox] = cnt[r*tw+c] ? sum[r*tw+c]/cnt[r*tw+c] : 0;
  return img;
}
function probsFor(k){ return predict(raster(ink[k])); }
function recognize(k){
  if (!ink[k]) return;
  if (!MODEL){ waiting.add(k); return; }
  const p = probsFor(k), i = p.indexOf(Math.max(...p)), [r,c] = k.split(',').map(Number);
  if (marks[r][c]==='rev') return;
  fill[r][c] = LET[i]; marks[r][c] = ''; paint(); save(); checkWin();
}
function flushPending(){ if (pendKey){ clearTimeout(pendT); const k = pendKey; pendKey = null; recognize(k); } }
function schedule(k){ if (pendKey && pendKey !== k) flushPending(); pendKey = k; clearTimeout(pendT); pendT = setTimeout(flushPending, 450); }
// In pen mode a correct answer can be scrawled so that the recognizer hesitates; when checking,
// accept the right letter if the recognizer gave it a fair chance.
function lenient(){
  if (!MODEL) return;
  flushPending();
  for (const k in ink){ const [r,c] = k.split(',').map(Number); const sol = P.grid[r][c];
    if (fill[r][c] === sol || marks[r][c]==='rev') continue;
    const p = probsFor(k); if (p[LET.indexOf(sol)] >= 0.25) fill[r][c] = sol; }
}
function clearCell(r, c){ if (marks[r][c]==='rev') return; delete ink[r+','+c]; fill[r][c]=''; marks[r][c]=''; }
function isScratch(pts){
  if (pts.length < 8) return false;
  let L=0, rev=0, last=0, x0=1e9,x1=-1e9,y0=1e9,y1=-1e9;
  for (let i=1;i<pts.length;i++){ const dx=pts[i][0]-pts[i-1][0], dy=pts[i][1]-pts[i-1][1]; L+=Math.hypot(dx,dy);
    if (Math.abs(dx) > 0.015){ const sg = Math.sign(dx); if (last && sg!==last) rev++; last = sg; } }
  for (const [x,y] of pts){ x0=Math.min(x0,x); x1=Math.max(x1,x); y0=Math.min(y0,y); y1=Math.max(y1,y); }
  return rev >= 5 && L > 3*((x1-x0)+(y1-y0));
}
function gridTap(target){
  const q = target.closest('.q');
  if (q){ const w = words[+q.dataset.k]; select(w.cs[0][0], w.cs[0][1], w.dir); return; }
  const el = target.closest('.c.l'); if (!el) return;
  const r=+el.dataset.r, c=+el.dataset.c;
  if (sel && sel[0]===r && sel[1]===c && wordAt(r,c,dir==='A'?'D':'A')) dir = dir==='A'?'D':'A';
  select(r,c);
}
function tapAt(cx, cy){ const el = document.elementsFromPoint(cx, cy).find(e => e.id !== 'ink' && e.closest && e.closest('#grid')); if (el) gridTap(el); }
function penAttach(cv){
  cv.addEventListener('touchstart', ev => { for (const t of ev.touches) if (t.touchType === 'stylus'){ ev.preventDefault(); return; } }, {passive:false});
  cv.addEventListener('touchmove', ev => { if (cur) ev.preventDefault(); }, {passive:false});
  let touch = null;
  cv.addEventListener('pointerdown', ev => {
    if (mode !== 'pen') return;
    if (ev.pointerType === 'touch'){ touch = {x: ev.clientX, y: ev.clientY, id: ev.pointerId}; return; }
    ev.preventDefault();
    cv.setPointerCapture(ev.pointerId);
    const b = cv.getBoundingClientRect(), cs = csz();
    cur = {id: ev.pointerId, b, cs, cx: ev.clientX, cy: ev.clientY, pts: [[(ev.clientX-b.left)/cs, (ev.clientY-b.top)/cs]]};
  });
  cv.addEventListener('pointermove', ev => {
    if (!cur || ev.pointerId !== cur.id) return;
    const evs = ev.getCoalescedEvents ? ev.getCoalescedEvents() : [ev];
    for (const e of (evs.length ? evs : [ev])){
      const p = [(e.clientX-cur.b.left)/cur.cs, (e.clientY-cur.b.top)/cur.cs], q = cur.pts[cur.pts.length-1];
      if (Math.hypot(p[0]-q[0], p[1]-q[1]) > 0.02) cur.pts.push(p);
    }
    drawInk();
  });
  const end = ev => {
    if (touch && ev.pointerId === touch.id){ if (ev.type==='pointerup' && Math.hypot(ev.clientX-touch.x, ev.clientY-touch.y) < 12) tapAt(ev.clientX, ev.clientY); touch = null; return; }
    if (!cur || ev.pointerId !== cur.id) return;
    const st = cur; cur = null;
    let L = 0; for (let i=1;i<st.pts.length;i++) L += Math.hypot(st.pts[i][0]-st.pts[i-1][0], st.pts[i][1]-st.pts[i-1][1]);
    if (L < 0.12){ drawInk(); tapAt(st.cx, st.cy); return; }
    if (done){ drawInk(); return; }
    if (eraser){
      const seen = new Set();
      for (const [x,y] of st.pts){ const r=Math.floor(y), c=Math.floor(x); if (isL(r,c) && !seen.has(r+','+c)){ seen.add(r+','+c); clearCell(r,c); } }
      drawInk(); paint(); save(); return;
    }
    let x0=1e9,x1=-1e9,y0=1e9,y1=-1e9; for (const [x,y] of st.pts){ x0=Math.min(x0,x); x1=Math.max(x1,x); y0=Math.min(y0,y); y1=Math.max(y1,y); }
    let r = Math.floor((y0+y1)/2), c = Math.floor((x0+x1)/2);
    if (!isL(r,c)){ r = Math.floor(st.pts[0][1]); c = Math.floor(st.pts[0][0]); }
    if (!isL(r,c)){ drawInk(); return; }
    const k = r+','+c;
    if (marks[r][c]==='rev'){ drawInk(); return; }
    if (ink[k] && isScratch(st.pts)){ clearCell(r,c); if (pendKey===k){ clearTimeout(pendT); pendKey=null; } drawInk(); paint(); save(); return; }
    if (pendKey && pendKey !== k) flushPending();
    (ink[k] ||= []).push(st.pts.map(([x,y]) => [Math.round((x-c)*1000)/1000, Math.round((y-r)*1000)/1000]));
    undoStack.push(k);
    if (!(sel && sel[0]===r && sel[1]===c)){ sel=[r,c]; if (!wordAt(r,c,dir)) dir = dir==='A'?'D':'A'; }
    drawInk(); paint(); schedule(k); save();
  };
  cv.addEventListener('pointerup', end); cv.addEventListener('pointercancel', end);
}
$('undo').onclick = () => {
  while (undoStack.length){ const k = undoStack.pop(); if (!ink[k]) continue;
    ink[k].pop(); const [r,c] = k.split(',').map(Number);
    if (!ink[k].length){ delete ink[k]; if (marks[r][c]!=='rev'){ fill[r][c]=''; marks[r][c]=''; } } else recognize(k);
    drawInk(); paint(); save(); return; }
};
$('eraser').onclick = () => { eraser = !eraser; $('eraser').setAttribute('aria-pressed', eraser); };
function setMode(m){
  mode = m === 'pen' ? 'pen' : 'kb'; $('mode').value = mode; store.set('integrame:mode', mode);
  document.body.classList.toggle('pen', mode === 'pen'); $('recset').style.display = mode==='pen' ? '' : 'none';
  if (mode === 'pen') $('kb').blur(); else kbFocus();
  fit();
}
$('mode').onchange = ev => setMode(ev.target.value);
$('showrec').onchange = ev => { document.body.classList.toggle('norec', !ev.target.checked); store.set('integrame:showrec', ev.target.checked); };
{ const sr = store.get('integrame:showrec'); if (sr === false){ $('showrec').checked = false; document.body.classList.add('norec'); } }
setMode(store.get('integrame:mode') || (matchMedia('(pointer: coarse)').matches ? 'pen' : 'kb'));
addEventListener('resize', () => fit());
matchMedia('(prefers-color-scheme: dark)').addEventListener?.('change', () => drawInk());
