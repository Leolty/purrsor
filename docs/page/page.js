// The project page: the visitor's pointer becomes the mark, and the cat is after it.
import { Cat, Mark, Painter, ShakeDetector, clips, dotRadius, dressed, drawEffects, effectBounds, hasEffect, markReach, pets, pose, ranges, restHeading } from './cat.js';
import { data } from './data.js';

const $ = id => document.getElementById(id), root = document.documentElement;
const clamp = (x, lo, hi) => Math.min(hi, Math.max(lo, x)), lerp = (a, b, t) => a + (b - a) * t, ease = t => { const x = clamp(t, 0, 1); return x * x * (3 - 2 * x); };
const make = (tag, props = {}, ...children) => { const e = Object.assign(document.createElement(tag), props); e.append(...children); return e; };
const isCalm = matchMedia('(prefers-reduced-motion: reduce)').matches, hasMouse = matchMedia('(hover: hover) and (pointer: fine)').matches;

// MARK: Lettering

/** A curve through the points of a brush stroke that keeps its corners where the brush turned sharply. */
function curve(points) {
  const n = points.length, round = x => +x.toFixed(3), isClosed = n > 3 && Math.hypot(points[0][0] - points[n - 1][0], points[0][1] - points[n - 1][1]) < 0.01;
  const turn = (a, b, c) => { const u = [b[0] - a[0], b[1] - a[1]], v = [c[0] - b[0], c[1] - b[1]]; return Math.abs(Math.atan2(u[0] * v[1] - u[1] * v[0], u[0] * v[0] + u[1] * v[1])); };
  const slope = i => {
    const isEnd = i === 0 || i === n - 1;
    if (isEnd && !isClosed) return null;
    const a = i === 0 ? points[n - 2] : points[i - 1], b = i === n - 1 ? points[1] : points[i + 1];
    return !isEnd && turn(a, points[i], b) > 1.45 ? null : [(b[0] - a[0]) / 6, (b[1] - a[1]) / 6];
  };
  let d = 'M' + points[0].map(round).join(' ');
  for (let i = 0; i < n - 1; i++) {
    const p = points[i], q = points[i + 1], third = [(q[0] - p[0]) * 0.3, (q[1] - p[1]) * 0.3], s = slope(i) ?? third, t = slope(i + 1) ?? third;
    d += 'C' + [p[0] + s[0], p[1] + s[1], q[0] - t[0], q[1] - t[1], ...q].map(round).join(' ');
  }
  return d;
}

for (const heading of document.querySelectorAll('.brush')) {
  const words = heading.textContent, weight = +(heading.dataset.weight ?? 0.2), jitter = [0, 0.03, -0.02, 0.02, -0.05], strokes = [];
  let x = 0;
  [...words.toUpperCase()].forEach((l, i) => { const [advance, lines] = data.letters[l]; for (const s of lines) strokes.push(s.map(([a, b]) => [x + a, b + jitter[i % 5]])); x += advance; });
  const xs = strokes.flat().map(p => p[0]), ys = strokes.flat().map(p => p[1]), m = weight / 2 + 0.01, left = Math.min(...xs) - m, top = Math.min(...ys, -0.05) - m;
  const width = Math.max(...xs) + m - left, height = Math.max(...ys, 1.03) + m - top;
  heading.innerHTML = `<span class="hidden">${words}</span><svg aria-hidden="true" viewBox="${[left, top, width, height].map(x => x.toFixed(3)).join(' ')}"><path stroke-width="${weight}" d="${strokes.map(curve).join('')}"/></svg>`;
}

// MARK: Who it is

const mine = { who: 0, tastes: pets.map(() => ({})), size: 1 };
const now = i => dressed(pets[i], mine.tastes[i]);
let pet = now(0);

// MARK: The cat and the mark, above everything else

const cat = new Cat([0, 0], pet), mark = new Mark(), shakes = new ShakeDetector();
cat.calm = isCalm;

/** Who moves the mark. `show`: it moves by itself until someone takes over. `mouse`: the visitor. `home`: nobody, and the cat naps at the top of the page. Except for `mouse`, everything stays with the page when that scrolls. */
let mode = 'show';
let at = [0, 0], hand = [0, 0], under = null, shape = 'dot', isInside = true, hasMenu = false, isBrowserMenu = false, isResizing = false;
let isTyping = false, lastKey = -1e9, restedAt = [0, 0], seen = 1, marked = 0;
const hero = $('hero'), hint = $('hint');
/** Says what to try next, or nothing any more. */
function suggest(text) { hint.classList.add('done'); if (text) setTimeout(() => { hint.textContent = text; hint.classList.remove('done'); }, 700); }

const place = (e, x, y) => { const r = e.getBoundingClientRect(); return [r.left + scrollX + r.width * x, r.top + scrollY + r.height * y]; };
const corner = () => { const r = place(hero, innerWidth > 760 ? 0.70 : 0.42, 1); return [r[0], Math.min(r[1], innerHeight) - (innerWidth > 760 ? 150 : 120)]; };

/** What the mark does when nobody moves it. */
const script = [
  { wait: 1.4 }, { to: () => place(document.querySelector('.wordmark'), 0.63, 0.62), time: 0.9 }, { wait: 0.6 }, { press: 'left' }, { wait: 1.5 },
  { to: () => place(document.querySelector('.wordmark'), 0.2, 1.12), time: 1.1 }, { wait: 1.5 }, { to: () => place(document.querySelector('.buy .sticker'), 0.8, 0.5), time: 0.8 }, { wait: 0.7 }, { press: 'left' }, { wait: 1.6 },
  { to: corner, time: 1.0 }, { wait: 2.4 }, { shake: false }, { wait: 12 },
];
let act = 0, actTime = 0, from = [0, 0], rests = 0;

function perform(dt) {
  if (rests > 0) { rests -= dt; return; }
  const step = script[act];
  if (actTime === 0) from = at;
  actTime += dt;
  if (step.to) { const goal = step.to(), t = ease(actTime / step.time); at = [lerp(from[0], goal[0], t), lerp(from[1], goal[1], t)]; }
  if (step.press) { cat.handle('press', step.press); setTimeout(() => cat.handle('release'), 110); }
  if ('shake' in step) cat.handle('shake', step.shake);
  if (actTime >= (step.time ?? step.wait ?? 0)) { act = (act + 1) % script.length; actTime = 0; }
}

/** From coordinates of the page to those of the window, or back. */
function shift(dx, dy) {
  const by = p => [p[0] + dx, p[1] + dy];
  at = by(at); cat.pointer = by(cat.pointer); cat.anchor = by(cat.anchor); cat.camp = by(cat.camp); cat.pressedAt = by(cat.pressedAt);
  cat.body.x.x += dx; cat.body.y.x += dy;
}

function enter(next) {
  if (next === mode) return;
  if (next === 'mouse') { shift(-scrollX, -scrollY); suggest('Now click, scroll, or give the mouse a shake.'); } else if (mode === 'mouse') { shift(scrollX, scrollY); at = corner(); cat.jump(at); }
  mode = next; act = 0; actTime = 0; rests = 0;
  root.classList.toggle('cat', mode === 'mouse');
}

/** Over which kind of thing the mark is. Only the lines of a text count as text, not the space around them. */
function look() {
  const e = under;
  if (isResizing || e?.closest?.('#edge')) return 'picture';
  if (!e?.closest) return 'dot';
  if (e.closest('a, button, label, summary, input[type=range], input[type=color], #mirror')) return 'target';
  if (e.closest('input, textarea')) return 'beam';
  if (e.closest('.bar')) return 'dot';
  for (const node of e.childNodes) {
    if (node.nodeType !== Node.TEXT_NODE || !node.data.trim()) continue;
    const range = document.createRange();
    range.selectNodeContents(node);
    for (const r of range.getClientRects()) if (hand[0] >= r.left - 1 && hand[0] <= r.right + 1 && hand[1] >= r.top - 1 && hand[1] <= r.bottom + 1) return 'beam';
  }
  return 'dot';
}

const arrow = new Path2D('M-9 0L-4.7-4.4V-1.1H4.7V-4.4L9 0L4.7 4.4V1.1H-4.7V4.4Z');
function drawMark(c) {
  mark.draw(c);
  const alpha = mark.shown('picture');
  if (alpha < 0.01) return;
  c.save();
  c.globalAlpha = alpha; c.lineJoin = 'round'; c.lineWidth = 2.7; c.strokeStyle = 'rgb(246,246,242)'; c.fillStyle = 'rgb(11,11,11)';
  c.stroke(arrow); c.fill(arrow);
  c.restore();
}

const board = $('cat'), fuss = $('fuss'), spot = $('mark'), lens = $('lens');
const fussing = fuss.getContext('2d'), spotting = spot.getContext('2d'), looking = lens.getContext('2d');
let painter = null, quality = 1, late = 0, frames = 0, markSize = 0, markIsNew = true, seenByLens = null;
const hide = (e, isHidden) => { const v = isHidden ? 'hidden' : 'visible'; if (e.style.visibility !== v) e.style.visibility = v; };
/** Puts a canvas so that a point inside it lands on `g`, on whole pixels. The rest is returned, to be drawn instead, so that slow movement stays smooth and sharp. */
function settle(canvas, g, x, y, k) {
  const left = Math.floor((g[0] + x) * k), top = Math.floor((g[1] + y) * k);
  canvas.style.transform = `translate(${left / k}px, ${top / k}px)`;
  return [g[0] * k - left, g[1] * k - top];
}
function fit(canvas, w, h, k) {
  if (canvas.width >= w && canvas.height >= h && canvas.k === k) return;
  canvas.width = canvas.k === k ? Math.max(w, canvas.width) : w; canvas.height = canvas.k === k ? Math.max(h, canvas.height) : h; canvas.k = k;
  canvas.style.width = canvas.width / k + 'px'; canvas.style.height = canvas.height / k + 'px';
}

function drawAll() {
  const pixels = clamp(devicePixelRatio || 1, 1, 3), away = mode === 'mouse' ? [0, 0] : [-scrollX, -scrollY], s = cat.scale, g = [cat.position[0] + away[0], cat.position[1] + away[1]];
  const box = cat.box, k = pixels * quality, isNear = g[0] + box.x * s < innerWidth && g[0] + (box.x + box.width) * s > 0 && g[1] + box.y * s < innerHeight && g[1] + (box.y + box.height) * s > 0;
  const isShown = isNear && seen > 0.01, { frame, clip, progress } = cat;
  hide(board, !isShown);
  if (isShown) {
    const w = Math.ceil(box.width * s * k) + 2, h = Math.ceil(box.height * s * k) + 2;
    fit(board, w, h, k);
    board.style.opacity = seen;
    painter.draw(frame, s * k, settle(board, g, box.x * s, box.y * s, k), [0, 0, Math.min(w, board.width), Math.min(h, board.height)]);
  }
  const hasFuss = isShown && hasEffect(clip, progress);
  hide(fuss, !hasFuss);
  if (hasFuss) {
    const [x, y, w, h] = effectBounds(clip);
    fit(fuss, Math.ceil(w * s * pixels) + 2, Math.ceil(h * s * pixels) + 2, pixels);
    const o = settle(fuss, g, x * s, y * s, pixels);
    fussing.setTransform(1, 0, 0, 1, 0, 0);
    fussing.clearRect(0, 0, fuss.width, fuss.height);
    fussing.setTransform(s * pixels, 0, 0, s * pixels, ...o);
    fuss.style.opacity = seen;
    drawEffects(fussing, clip, progress, frame, { area: [-g[0] / s, -g[1] / s, (innerWidth - g[0]) / s, (innerHeight - g[1]) / s] });
  }
  hide(spot, marked < 0.01);
  if (marked >= 0.01) {
    if (markIsNew || markSize !== pixels) {
      markSize = pixels; markIsNew = false;
      const side = 2 * Math.ceil((markReach + 2) * pixels);
      spot.width = spot.height = side; spot.style.width = spot.style.height = side / pixels + 'px';
      spotting.setTransform(pixels, 0, 0, pixels, side / 2, side / 2);
      drawMark(spotting);
    }
    const half = spot.width / 2 / pixels, to = i => Math.round((at[i] + away[i] - half) * pixels) / pixels;
    spot.style.transform = `translate(${to(0)}px, ${to(1)}px)`;
    spot.style.opacity = marked;
  }
}

function drawLens(changed) {
  const alpha = mode !== 'show' && isTyping ? 0 : 1;
  if (!changed && seenByLens === alpha) return;
  seenByLens = alpha;
  looking.setTransform(1, 0, 0, 1, 0, 0);
  looking.clearRect(0, 0, 400, 400);
  looking.save();
  looking.globalAlpha = alpha;
  looking.setTransform(13, 0, 0, 13, 200, 200);
  if (alpha > 0.02) drawMark(looking);
  looking.restore();
}

let last = 0;
function tick(time) {
  requestAnimationFrame(tick);
  const passed = (time - last) / 1000, dt = clamp(passed, 0, 0.1);
  last = time;
  if (dt === 0) return;
  // A slow graphics card gets fewer pixels to fill.
  if (passed < 0.2) { late = lerp(late, passed, 0.04); if (++frames > 90 && late > 0.026 && quality > 0.4) { quality *= 0.75; frames = 0; } }

  if (mode === 'show') perform(dt);
  const atTop = mode !== 'mouse' || hero.getBoundingClientRect().bottom > innerHeight * 0.42;
  cat.size = atTop ? Math.max(mine.size, innerWidth > 760 ? 2 : 1.4) : mine.size;
  cat.shrink = hasMenu || isBrowserMenu ? 0.52 : 1;
  cat.pointerWidth = mark.width(10.5); cat.isOverText = shape === 'beam';
  const r = hero.getBoundingClientRect();
  cat.yard = mode === 'mouse' ? { min: [0, 0], max: [innerWidth, innerHeight] } : { min: [0, 0], max: [root.clientWidth, r.bottom + scrollY] };
  cat.step(dt, at);
  cat.takeCues();

  const wantsMark = mode === 'show' || (mode === 'mouse' && isInside && !isTyping && !isBrowserMenu), wantsCat = !(mode === 'mouse' && isTyping);
  seen += ((wantsCat ? 1 : 0) - seen) * (1 - Math.exp(-dt * 20)); if (Math.abs(seen - (wantsCat ? 1 : 0)) < 0.01) seen = wantsCat ? 1 : 0;
  marked += ((wantsMark ? 1 : 0) - marked) * (1 - Math.exp(-dt * 24)); if (Math.abs(marked - (wantsMark ? 1 : 0)) < 0.01) marked = wantsMark ? 1 : 0;
  shape = mode === 'show' ? 'dot' : look();
  const changed = mark.step(dt, shape);
  if (changed) markIsNew = true;
  drawLens(changed || frames === 1);
  describe();
  if (!(cat.isAsleep && frames % 2)) drawAll();
  studio?.tick(dt);
}

// MARK: What the visitor does

/** The mouse is here, whether it moved or was only pressed. */
function follow(e) {
  hand = [e.clientX, e.clientY]; under = e.target; isInside = true; isBrowserMenu = false;
  if (Math.hypot(hand[0] - restedAt[0], hand[1] - restedAt[1]) > 3) { isTyping = false; lastKey = -1e9; restedAt = hand; }
  if (mode === 'home') return;
  if (mode === 'show') enter('mouse');
  at = hand;
  const shake = shakes.moved(at, performance.now() / 1000);
  if (shake) { cat.handle('shake', shake === 'hard'); suggest(); }
}
addEventListener('pointermove', e => { if (e.pointerType === 'mouse') follow(e); });
root.addEventListener('pointerleave', () => { isInside = false; });
root.addEventListener('pointerenter', () => { isInside = true; });
addEventListener('pointerdown', e => {
  if (e.pointerType === 'mouse') { follow(e); if (mode === 'mouse') { isTyping = false; lastKey = -1e9; cat.handle('press', ['left', 'both', 'right'][e.button] ?? 'left'); } return; }
  // A tap at the top of the page calls the cat.
  if (mode === 'show' && hero.contains(e.target)) { at = [e.pageX, e.pageY]; act = 0; actTime = 0; rests = 7; suggest(); setTimeout(() => { cat.handle('press', 'left'); setTimeout(() => cat.handle('release'), 110); }, 420); }
}, true);
for (const type of ['pointerup', 'pointercancel']) addEventListener(type, () => { isResizing = false; glass.isHeld = false; if (mode === 'mouse') cat.handle('release'); }, true);
addEventListener('contextmenu', () => { if (mode === 'mouse') { cat.handle('release'); isBrowserMenu = true; } });
addEventListener('scroll', () => {
  if (mode !== 'mouse') return;
  cat.handle('scroll');
  under = document.elementFromPoint(...at) ?? under;
}, { passive: true });
addEventListener('keydown', e => {
  // Two keys in quick succession are typing. Shortcuts are not.
  if (e.metaKey || e.ctrlKey || !e.target.closest('input, textarea')) return;
  const time = performance.now() / 1000;
  if (time - lastKey < 2) isTyping = true;
  lastKey = time;
});

const toggle = $('switch');
toggle.hidden = !hasMouse;
function name() {
  toggle.textContent = mode === 'home' ? 'Let the cat out' : 'Use the normal pointer';
  if (mode === 'home' && hasMouse) hint.textContent = 'Let the cat out, and it runs after your pointer.';
}
toggle.addEventListener('click', e => {
  if (mode === 'home') { enter('mouse'); at = hand = e.detail ? [e.clientX, e.clientY] : hand; cat.jump(at); } else enter('home');
  localStorage.setItem('pointer', mode === 'home' ? 'normal' : 'cat');
  name();
});

for (const link of document.querySelectorAll('[data-download]')) link.addEventListener('click', () => setTimeout(() => {
  $('started').textContent = 'Your download has started. Two more steps and the cat is yours.';
  if (link.closest('#hero')) $('get').scrollIntoView();
}, 700));

// MARK: The window to try the mark on

const words = {
  dot: ['A dot', 'This is exactly where you click. The cat waits beside it, never on it.'],
  target: ['A dot in a ring', 'There is something to click here, such as a link or a button.'],
  beam: ['A dot on an I-beam', 'Here is text to select or edit. The cat keeps its size and its distance.'],
  picture: ['The Mac’s own arrow', 'You can drag this edge. Any other shape your Mac has looks the way you know it, too.'],
  menu: ['A smaller cat', 'It makes room for the menu, and grows back when you have chosen something.'],
  typing: ['Nobody', 'You are typing, and both would be in the way. Move the mouse to bring them back.'],
};
let described = '';
function describe() {
  const what = mode === 'show' ? 'dot' : isTyping ? 'typing' : hasMenu ? 'menu' : shape;
  if (what === described) return;
  described = what;
  [$('mark-name').textContent, $('mark-text').textContent] = words[what];
}

const menus = [...document.querySelectorAll('.menu')];
function openMenu(menu) { for (const m of menus) { const isOpen = m === menu; m.lastElementChild.hidden = !isOpen; m.firstElementChild.setAttribute('aria-expanded', isOpen); } hasMenu = !!menu; }
for (const menu of menus) {
  menu.firstElementChild.addEventListener('click', () => openMenu(menu.lastElementChild.hidden ? menu : null));
  menu.addEventListener('pointerenter', () => { if (hasMenu) openMenu(menu); });
  menu.lastElementChild.addEventListener('click', e => { if (e.target.closest('button')) openMenu(null); });
}
addEventListener('pointerdown', e => { if (hasMenu && !e.target.closest('.menu')) openMenu(null); });
addEventListener('keydown', e => { if (e.key === 'Escape') openMenu(null); });

const edge = $('edge'), pane = $('window');
edge.addEventListener('pointerdown', e => { edge.setPointerCapture(e.pointerId); isResizing = true; e.preventDefault(); });
edge.addEventListener('pointermove', e => { if (isResizing) pane.style.setProperty('--wide', clamp(e.clientX - pane.getBoundingClientRect().left, 270, pane.parentElement.clientWidth) + 'px'); });

// Letters are only loose while they fall. Otherwise the link is ordinary text.
const knock = $('knock');
knock.addEventListener('click', e => {
  e.preventDefault();
  if (isCalm || knock.childElementCount) return;
  const text = knock.textContent, floor = pane.getBoundingClientRect().bottom;
  knock.replaceChildren(...text.split(' ').flatMap((word, i) => [...(i ? [' '] : []), make('span', { className: 'word' }, ...[...word].map(l => make('i', { textContent: l })))]));
  const letters = [...knock.querySelectorAll('i')], falls = letters.map(l => floor - l.getBoundingClientRect().bottom - 6);
  letters.forEach((l, i) => l.animate([{ transform: 'none', easing: 'cubic-bezier(.5, 0, .9, .5)' }, { transform: `translateY(${falls[i]}px) rotate(${(i * 73) % 180 - 90}deg)`, offset: 0.24 }, { transform: `translateY(${falls[i]}px) rotate(${(i * 73) % 180 - 90}deg)`, offset: 0.8, easing: 'ease-in-out' }, { transform: 'none' }], { duration: 3000, delay: i * 24, fill: 'backwards' }));
  setTimeout(() => { knock.textContent = text; }, 3000 + letters.length * 24 + 60);
});

// MARK: Pictures inside the page

/** Tiles, portraits and the large picture share one drawing board, which is only set up when they come into view. */
let studio = null;
class Studio {
  static async open() { const canvas = make('canvas', { width: 640, height: 680 }), s = new Studio(); s.canvas = canvas; s.painter = await new Painter(canvas).ready(); return s; }

  shoot(c, frame, density, origin, { effects, disc = 0, still } = {}) {
    const { width, height } = c.canvas;
    this.painter.draw(frame, density, origin, [0, 0, width, height]);
    c.setTransform(1, 0, 0, 1, 0, 0);
    c.clearRect(0, 0, width, height);
    if (disc > 0) { c.fillStyle = `rgb(229 180 58 / ${disc})`; c.beginPath(); c.ellipse(...origin, 1.3 * density, 0.5 * density, 0, 0, Math.PI * 2); c.fill(); }
    c.drawImage(this.canvas, 0, 0, width, height, 0, 0, width, height);
    if (effects) { c.setTransform(density, 0, 0, density, ...origin); drawEffects(c, effects.clip, effects.u, frame, { still }); }
  }

  tick(dt) {
    for (const t of tiles) {
      const isOn = isDoing(t), isActive = isOn || t.isHovered || (!hasMouse && t.isMain), before = [t.u, t.glow, t.pet];
      t.glow = clamp(t.glow + (isOn || (!hasMouse && t.isMain) ? 7 : -5) * dt, 0, 1);
      if (isActive) t.time = (t.time ?? (clips[t.clip].loops ? t.still * clips[t.clip].duration : 0)) + dt; else t.time = null;
      const length = clips[t.clip].duration, turns = t.time === null ? 0 : t.time / length;
      t.u = t.time === null ? t.still : clips[t.clip].loops || t.clip === 'stretch' ? turns % 1 : t.isHovered || !hasMouse ? Math.min(1, (t.time % (length + 0.7)) / length) : Math.min(1, turns);
      t.pet = pet;
      if (t.isOn !== isOn) { t.isOn = isOn; t.button.classList.toggle('on', isOn); }
      if (!t.isVisible || (before[0] === t.u && before[1] === t.glow && before[2] === pet)) continue;
      this.shoot(t.c, { pose: pose(pet, t.clip, t.u), heading: restHeading, pet, spinner: t.clip === 'loading' ? (Math.floor(t.u * 16) / 8) % 1 : null }, 62, [156, 250], { effects: { clip: t.clip, u: t.u }, disc: ease(t.glow), still: !isActive });
    }
    if (glass.isVisible) {
      glass.time = (glass.time + dt / clips.idle.duration) % 1;
      const d = glass.wanted - glass.heading;
      glass.heading += d * (1 - Math.exp(-dt * 14));
      this.shoot(glass.c, { pose: pose(pet, 'idle', glass.time), heading: glass.heading, pet, spinner: null }, 200, [312, 560]);
    }
  }
}

const doing = { Move: () => cat.clip === 'walk' || cat.clip === 'run', Drag: () => cat.isDragging || cat.action === 'stretch', Load: () => cat.clip === 'loading', Rest: () => ['sit', 'lieDown', 'sleep'].includes(cat.clip) };
const isDoing = t => mode === 'mouse' && (doing[t.name] ? doing[t.name]() : cat.action === t.clip);
const tiles = [['Move', 'walk', 0.62], ['Left click', 'left', 0.24], ['Right click', 'right', 0.27], ['Middle click', 'both', 0.25], ['Drag', 'stretch', 0.2], ['Load', 'loading', 0.3],
  ['Scroll', 'roll', 0.13], ['Volume', 'meow', 0.42], ['Shake gently', 'purr', 0.18], ['Shake hard', 'spin', 0.74], ['Rest', 'sleep', 0.45], ['Wake up', 'wake', 0.55]].map(([name, clip, still]) => {
  const canvas = make('canvas', { width: 312, height: 300 }), button = make('button', { type: 'button' }, canvas, name), t = { name, clip, still, button, c: canvas.getContext('2d'), glow: 0, time: null, isHovered: false };
  button.addEventListener('pointerenter', () => { t.isHovered = true; t.time = null; });
  button.addEventListener('pointerleave', () => { t.isHovered = false; });
  button.addEventListener('focus', () => { t.isHovered = button.matches(':focus-visible'); });
  button.addEventListener('blur', () => { t.isHovered = false; });
  button.addEventListener('click', () => {
    if (mode !== 'mouse' || name === 'Left click') return;
    if (name === 'Load') { cat.handle('loading', true); setTimeout(() => cat.handle('loading', false), 2600); } else if (name !== 'Move') cat.handle('perform', clip);
  });
  $('tiles').append(button);
  return t;
});

const glass = { c: $('mirror').getContext('2d'), time: 0, heading: restHeading, wanted: restHeading };
$('mirror').addEventListener('pointerdown', e => { e.target.setPointerCapture(e.pointerId); glass.isHeld = true; });
$('mirror').addEventListener('pointermove', e => { if (glass.isHeld) glass.wanted += e.movementX * 0.7; });
$('mirror').addEventListener('dblclick', () => { glass.wanted = restHeading + 360 * Math.round((glass.heading - restHeading) / 360); });

const eye = new IntersectionObserver(entries => { for (const e of entries) { const t = tiles.find(t => t.button === e.target); if (t) { t.isVisible = e.isIntersecting; if (e.isIntersecting) t.glow += 1e-6; } else glass.isVisible = e.isIntersecting; } }, { rootMargin: '80px' });
// Without a mouse, the picture in the middle of the screen plays by itself.
const middle = new IntersectionObserver(entries => { for (const e of entries) tiles.find(t => t.button === e.target).isMain = e.isIntersecting; }, { rootMargin: '-38% 0px -38% 0px' });
for (const t of tiles) { eye.observe(t.button); middle.observe(t.button); }
eye.observe($('mirror'));

// MARK: The look

const palette = {
  fur: [0x030303, 0x7c828a, 0xf5f2ec, 0xf0dfc4, 0xeb8c33, 0x6b4a34], marks: [0xf6f4ed, 0x3a3a3d, 0x7c828a, 0xc36111, 0x4a3a32, 0xf3a6c0],
  eyes: [0xe2b546, 0x63b85c, 0x59b7ff, 0xdd7a2e, 0xf28ab2, 0xf7f2e6], border: [0xf4f4f2, 0x17171a, 0xe5b43a, 0xe8483a, 0x3d8bff, 0x7c828a],
};
const toColor = hex => [hex >> 16 & 255, hex >> 8 & 255, hex & 255].map(x => x / 255), toHex = c => '#' + c.map(x => Math.round(clamp(x, 0, 1) * 255).toString(16).padStart(2, '0')).join('');
const isSame = (a, b) => a.every((x, i) => Math.abs(x - b[i]) < 0.004);
const painted = { fur: l => l.fur, marks: l => l.marks, eyes: l => l.eyes.ring, border: l => l.border };
const updates = [];

function row(title, ...content) { const r = make('div', { className: 'row' }, make('b', { textContent: title }), ...content); return r; }
function colorRow(title, part, label) {
  const dots = make('div', { className: 'dots', role: 'radiogroup', ariaLabel: label }), well = make('input', { type: 'color', ariaLabel: `${label}, any other color` });
  for (const hex of palette[part]) {
    const color = toColor(hex), dot = make('button', { type: 'button', role: 'radio', ariaLabel: toHex(color) });
    dot.style.setProperty('--c', toHex(color));
    dot.addEventListener('click', () => change({ [part]: color }));
    updates.push(l => { dot.ariaChecked = isSame(color, painted[part](l)); });
    dots.append(dot);
  }
  well.addEventListener('input', () => change({ [part]: toColor(parseInt(well.value.slice(1), 16)) }));
  updates.push(l => { well.value = toHex(painted[part](l)); });
  return row(title, dots, well);
}
const choice = make('div', { className: 'choice', role: 'radiogroup', ariaLabel: 'Pattern' }), marksRow = colorRow('', 'marks', 'Pattern color');
for (const [value, title] of [['plain', 'Plain'], ['tabby', 'Stripes'], ['socks', 'Socks']]) {
  const b = make('button', { type: 'button', role: 'radio', textContent: title });
  b.addEventListener('click', () => change({ pattern: value === pets[mine.who].look.pattern ? undefined : value, marks: undefined }));
  updates.push(l => { b.ariaChecked = l.pattern === value; });
  choice.append(b);
}
updates.push(l => { marksRow.hidden = l.pattern === 'plain'; marksRow.style.display = marksRow.hidden ? 'none' : ''; });
$('colors').append(colorRow('Fur', 'fur', 'Fur'), row('Pattern', choice), marksRow, colorRow('Eyes', 'eyes', 'Eyes'), colorRow('Outline', 'border', 'Outline'));

function sizeRow(title, [min, max], get, set) {
  const input = make('input', { type: 'range', min, max, step: 0.01, ariaLabel: title }), out = make('output');
  input.addEventListener('input', () => set(Math.abs(input.value - 1) < 0.03 ? 1 : +input.value));
  updates.push(() => { const v = get(); input.value = v; input.style.setProperty('--at', (v - min) / (max - min) * 100 + '%'); out.textContent = Math.round(v * 100) + '%'; });
  return row(title, input, out);
}
const part = (title, range, key) => sizeRow(title, range, () => mine.tastes[mine.who][key] ?? 1, v => change({ [key]: v === 1 ? undefined : v }));
$('sizes').append(sizeRow('Size', [0.5, 2], () => mine.size, v => { mine.size = v; refresh(); }), part('Eyes', ranges.eyes, 'eyeSize'), part('Ears', ranges.ears, 'ears'), part('Tail', ranges.tail, 'tail'), part('Body', ranges.body, 'body'), part('Outline', ranges.outline, 'outline'));

const portraits = pets.map((p, i) => {
  const canvas = make('canvas', { width: 120, height: 120 }), b = make('button', { type: 'button', role: 'radio' }, canvas, p.name);
  b.addEventListener('click', () => { mine.who = i; refresh(); });
  updates.push(() => { b.ariaChecked = mine.who === i; });
  $('pets').append(b);
  return canvas.getContext('2d');
});
$('undo').addEventListener('click', () => { mine.tastes[mine.who] = {}; refresh(); });

function change(taste) {
  const all = { ...mine.tastes[mine.who], ...taste };
  for (const k in all) if (all[k] === undefined) delete all[k];
  mine.tastes[mine.who] = all;
  refresh();
}

let worker = null, asked = 0, waiting = 0;
const shapeOf = p => JSON.stringify([p.build, p.look.outline, p.moves]);
let measured = shapeOf(pet);
function refresh() {
  pet = now(mine.who);
  cat.dress(pet);
  for (const u of updates) u(pet.look);
  $('undo').disabled = !Object.keys(mine.tastes[mine.who]).length;
  if (studio) portraits.forEach((c, i) => { const p = now(i); studio.shoot(c, { pose: pose(p, 'idle', 0), heading: restHeading, pet: p, spinner: null }, 42, [62, 104]); });
  // A cat of another shape has to stand elsewhere. That takes a moment to work out.
  if (shapeOf(pet) === measured) return;
  measured = shapeOf(pet);
  clearTimeout(waiting);
  const id = ++asked, someone = pet;
  waiting = setTimeout(() => {
    worker ??= new Worker(new URL('measure.js', import.meta.url), { type: 'module' });
    worker.onmessage = ({ data }) => { if (data.id === asked) cat.dress(pet, data.table); };
    worker.postMessage({ id, pet: someone });
  }, 60);
}
refresh();

// MARK: Here it comes

try {
  painter = await new Painter(board).ready();
  if (isCalm || localStorage.getItem('pointer') === 'normal') mode = 'home';
  name();
  at = corner();
  cat.size = innerWidth > 760 ? 2 : 1.4;
  cat.yard = { min: [0, 0], max: [root.clientWidth, hero.getBoundingClientRect().bottom + scrollY] };
  cat.jump(at);
  last = performance.now();
  requestAnimationFrame(tick);
  new IntersectionObserver(async (entries, o) => { if (entries.some(e => e.isIntersecting)) { o.disconnect(); studio = await Studio.open(); refresh(); } }, { rootMargin: '900px' }).observe($('tricks'));
} catch (error) {
  console.warn('Purrsor:', error.message);
  root.classList.remove('live');
  toggle.hidden = true;
}
