import { Vis } from "./ear.js";
import { Screen } from "./screen.js";

const $ = id => document.getElementById(id);
const RATE = 44100, BEFORE = 9; // seconds the ear hears before a place it is thrown to, so that it knows the beat there

const sorry = text => { $("sorry").textContent = text; $("sorry").hidden = false; };
let vis, screen, known, look, original, sliders = [], tokens = {};
let audio, gain, tap, song, source, startedAt = 0, offset = 0, playing = false, heard = 0;

// ---- the visual

// Reads the text; a good one goes on the screen, a bad one is explained and the last good one stays.
let turn = 0;
async function read(text, keep = false) {
  const mine = ++turn;
  const old = keep ? Object.fromEntries(sliders.map(s => [s.name, s.now])) : {};
  const found = vis.read(text);
  if (!found.ok) return problem(found);
  const values = found.sliders.map(s => {
    const token = /^var\((--[\w-]+)\s*(?:,\s*(.+))?\)$/.exec(s.value);
    return { ...s, start: token ? tokens[token[1]] ?? token[2] ?? "#808080" : s.value, now: old[s.name], covered: !!token };
  });
  problem(null);
  fit();
  // Copies: the trial takes a while, and the ear goes on writing in its memory.
  const { frame, params, heard: floats } = vis.picture(screen.width, screen.height, 0, 0, 1);
  const next = await screen.change(found.wgsl, { frame: frame.slice(), params: params.slice(), heard: floats.slice() });
  if (mine !== turn) return;
  if (!next.put) return problem({ line: Math.max(next.line - found.head, 0), what: next.what, fix: "" });
  // Heavy ones get fewer pixels, and what would still be too much is not drawn at all.
  const least = Math.min(1, Math.sqrt(26 / next.guess));
  if (least < 0.3) return problem({ line: 0, what: "Too slow to draw here.", fix: "Fewer turns in loops, fewer octaves of noise, fewer calls inside loops." });
  crisp = /\/\/ @crisp/.test(text);
  dense_ = crisp ? 1 : Math.min(dense_ * 1.25, 1) * least;
  every = 1;
  slow = 8;
  sliders = values;
  for (const s of sliders) if (s.now !== undefined && !vis.set(s.name, s.now)) s.now = undefined;
  next.put();
  screen.blurs = found.blurs;
  wake();
  controls();
  $("about").textContent = found.about;
  document.title = `${found.name || "Visuals"}`;
}

function problem(p) {
  $("problem").hidden = !p;
  if (p) {
    $("problem").textContent = p.line ? `Line ${p.line}: ${p.what}` : p.what;
    if (p.fix) $("problem").append(Object.assign(document.createElement("i"), { textContent: p.fix }));
    $("problem").onclick = () => {
      const lines = $("source").value.split("\n"), at = lines.slice(0, p.line - 1).join("\n").length + (p.line > 1);
      $("source").focus();
      $("source").setSelectionRange(at, at + (lines[p.line - 1]?.length ?? 0));
      $("source").scrollTop = p.line * 18 - 120;
    };
  }
  number(p?.line);
}

let numbered = "";
function number(wrong = 0) {
  const n = $("source").value.split("\n").length, key = `${n}:${wrong}`;
  if (key === numbered) return;
  numbered = key;
  $("numbers").replaceChildren(...Array.from({ length: n + 3 }, (_, i) =>
    i + 1 === wrong ? Object.assign(document.createElement("b"), { textContent: i + 1 }) : `${i < n ? i + 1 : ""}\n`));
}

function controls() {
  $("sliders").hidden = !sliders.length;
  $("sliders").replaceChildren(...sliders.map(s => {
    const label = document.createElement("label"), name = document.createElement("span");
    name.textContent = name.title = s.label;
    let input = document.createElement("input");
    const now = s.now ?? s.start;
    const send = value => { if (vis.set(s.name, value)) s.now = value; };
    if (s.kind === "color") {
      input.type = "color";
      input.value = now.slice(0, 7);
      input.oninput = () => send(input.value);
    } else if (s.kind === "toggle") {
      input.type = "checkbox";
      input.checked = now === "true" || now === "1";
      input.oninput = () => send(String(input.checked));
    } else if (s.kind === "choice") {
      input = document.createElement("select");
      input.append(...s.options.map(o => new Option(o, o, o === now, o === now)));
      input.oninput = () => send(input.value);
    } else {
      Object.assign(input, { type: "range", min: s.min, max: s.max, step: s.step || (s.max - s.min) / 200 });
      input.value = now;
      const fill = () => input.style.setProperty("--part", `${(input.value - s.min) / (s.max - s.min) * 100}%`);
      fill();
      input.oninput = () => { fill(); send(input.value); };
    }
    label.append(name, input);
    return label;
  }));
}

function choose(id, text) {
  const built = known.looks.find(l => l.id === id);
  look = id;
  original = text ?? built?.source ?? known.starter;
  const kept = text ? null : localStorage.getItem(`visual:${id}`);
  $("source").value = kept ?? original;
  $("source").scrollTop = 0;
  for (const b of $("looks").children) b.setAttribute("aria-pressed", b.dataset.id === id);
  number();
  sliders = [];
  return read($("source").value);
}

// ---- the song

const place = () => playing ? Math.max(offset + audio.currentTime - startedAt - (audio.outputLatency || 0), offset) : offset;

// The browser's sound clock goes in little jumps. The pictures follow one that runs with the screen and is only led by it.
let even = null;
function smooth(step) {
  const true_ = place();
  even = even === null || Math.abs(true_ - even - step) > 0.08 ? true_ : even + step + (true_ - even - step) * 0.04;
  return Math.max(even, offset);
}

function sound() {
  if (audio) return;
  audio = new AudioContext({ sampleRate: RATE });
  gain = audio.createGain();
  gain.connect(audio.destination);
}

function play(from = offset) {
  source?.stop();
  source = audio.createBufferSource();
  source.buffer = song;
  source.connect(gain);
  offset = Math.min(from, song.duration - 0.05);
  startedAt = audio.currentTime + 0.02;
  source.start(startedAt, offset);
  even = null;
  playing = true;
  wake();
  mark();
  audio.resume();
}

function pause() {
  offset = place();
  source?.stop();
  source = null;
  playing = false;
  wake();
  mark();
}

function mark() {
  document.body.classList.toggle("playing", playing);
  $("playshape").setAttribute("d", playing ? "M4 2.5h3v11H4zM9 2.5h3v11H9z" : "M4 2l9.5 6L4 14z");
  $("play").setAttribute("aria-label", playing ? "Pause" : "Play");
}

// Gives the ear the song between two places in seconds.
function hear(from, to) {
  const a = Math.max(Math.round(from * RATE), 0), b = Math.min(Math.round(to * RATE), song.length);
  if (b <= a) return;
  const left = song.getChannelData(0), right = song.getChannelData(Math.min(1, song.numberOfChannels - 1));
  const out = new Float32Array((b - a) * 2);
  for (let i = a; i < b; i++) { out[(i - a) * 2] = left[i]; out[(i - a) * 2 + 1] = right[i]; }
  vis.hear(out);
}

function go(to) {
  vis.forget();
  hear(to - BEFORE, to);
  heard = to;
  if (playing) play(to); else offset = to;
}

function start(buffer, name) {
  song = buffer;
  $("name").textContent = $("name").title = name;
  $("hello").hidden = true;
  $("bar").hidden = false;
  offset = heard = 0;
  vis.forget();
  play(0);
}

async function demo() {
  sound();
  $("demo").disabled = true;
  $("demo").textContent = "Making the song";
  const [left, right] = await made;
  const buffer = audio.createBuffer(2, left.length, RATE);
  buffer.copyToChannel(left, 0);
  buffer.copyToChannel(right, 1);
  start(buffer, "First light");
}

async function open(file) {
  if (!file) return;
  if (file.name.endsWith(".wgsl")) { panel(true); return choose("yours", await file.text()); }
  const bytes = await file.arrayBuffer();
  if (file.type.startsWith("image/")) return cover(new Blob([bytes], { type: file.type }));
  sound();
  const art = picture(new Uint8Array(bytes));
  try {
    start(await audio.decodeAudioData(bytes), file.name.replace(/\.[^.]+$/, ""));
  } catch {
    $("hello").hidden = false;
    $("hello").querySelector("p").textContent = `This browser cannot read ${file.name}.`;
    return;
  }
  cover(art);
}

// The cover inside an MP3 (ID3v2), if there is one.
function picture(b) {
  if (b[0] !== 73 || b[1] !== 68 || b[2] !== 51) return null;
  const seven = i => b[i] << 21 | b[i + 1] << 14 | b[i + 2] << 7 | b[i + 3];
  const end = Math.min(10 + seven(6), b.length);
  let at = 10;
  while (at + 10 < end && b[at]) {
    const name = String.fromCharCode(...b.subarray(at, at + 4));
    const size = b[3] === 4 ? seven(at + 4) : (b[at + 4] << 24 | b[at + 5] << 16 | b[at + 6] << 8 | b[at + 7]) >>> 0;
    if (name === "APIC") {
      // Its bytes start at the mark of a JPEG or a PNG.
      for (let i = at + 10; i < Math.min(at + 400, end); i++) {
        if ((b[i] === 255 && b[i + 1] === 216) || (b[i] === 137 && b[i + 1] === 80)) return new Blob([b.slice(i, at + 10 + size)]);
      }
    }
    at += 10 + size;
  }
  return null;
}

async function cover(blob) {
  if (blob) {
    try {
      const image = await createImageBitmap(blob, { resizeWidth: 96, resizeHeight: 96, resizeQuality: "medium" });
      const c = new OffscreenCanvas(96, 96).getContext("2d", { willReadFrequently: true });
      c.drawImage(image, 0, 0);
      tokens = vis.cover(new Uint8Array(c.getImageData(0, 0, 96, 96).data.buffer));
    } catch { return; }
  } else {
    if (!Object.keys(tokens).length) return;
    tokens = vis.cover(new Uint8Array(0));
  }
  read($("source").value, true);
}

// ---- every picture

let woken = 0, resting = false;
const wake = () => { woken = performance.now(); if (resting) { resting = false; requestAnimationFrame(tick); } };
// `crisp`: thin lines, which keep all their pixels and get fewer pictures a second instead (`every`).
let was = 0, count = 0, still = 0, dense_ = 1, slow = 8, lost = 0, crisp = false, every = 1, turns = 0;
const quiet = new Float32Array(RATE / 5);
const clock = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, "0")}`;

function fit() {
  // Every pixel of the screen, up to about four million, twice that for thin lines; past that nobody sees them, and the fan does.
  const full = Math.min(devicePixelRatio || 1, 2);
  const dense = full * Math.min(1, Math.sqrt((crisp ? 8.4e6 : 4.2e6) / (innerWidth * innerHeight * full * full))) * dense_;
  screen.size(Math.max(Math.round(innerWidth * dense), 16), Math.max(Math.round(innerHeight * dense), 16));
}

function tick(now) {
  // Nothing plays and nobody touches anything: it all rests, until somebody does.
  resting = !playing && now > woken + 15000;
  if (resting) return;
  requestAnimationFrame(tick);
  // The card is still at the last picture: that is a picture lost.
  lost = lost * 0.98 + (screen.busy ? 0.02 : 0);
  if (screen.busy || ++turns % every) return;
  const step = Math.min(Math.max(now - was, 1), 100);
  was = now;
  if (playing) {
    const at = smooth(step / 1000);
    if (at >= song.duration - 0.06) { pause(); offset = 0; heard = 0; vis.forget(); }
    else if (at > heard + 1) go(at);
    else if (at > heard) { hear(heard, at); heard = at; }
    if (!seeking) {
      const part = at / song.duration;
      $("seek").value = part * 1000;
      $("seek").style.setProperty("--part", `${part * 100}%`);
      const text = clock(at);
      if ($("clock").textContent !== text) $("clock").textContent = text;
    }
  } else {
    still += step * RATE / 1000;
    const n = Math.min(Math.floor(still), quiet.length / 2);
    still -= n;
    vis.hear(quiet.subarray(0, n * 2));
  }
  fit();
  screen.draw(vis.picture(screen.width, screen.height, now / 1000 % 4096, count++, Math.min(step / (1000 / 60), 3)));
  // Too slow for this screen: fewer pixels, rather than fewer pictures; for thin lines the other way round.
  slow = slow * 0.97 + screen.took * 0.03;
  if ((slow > 22 || lost > 0.2) && document.visibilityState === "visible") {
    if (crisp) every = Math.min(every + 1, 3); else if (dense_ > 0.35) dense_ *= 0.8;
    slow = 8; lost = 0;
  }
}

// ---- hands

let seeking = false;
$("seek").oninput = () => { seeking = true; $("seek").style.setProperty("--part", `${$("seek").value / 10}%`); $("clock").textContent = clock($("seek").value / 1000 * song.duration); };
$("seek").onchange = () => { seeking = false; go($("seek").value / 1000 * song.duration); };
$("play").onclick = () => playing ? pause() : play();
$("demo").onclick = demo;
$("open").onclick = $("open2").onclick = () => { $("file").accept = "audio/*,video/*,.wgsl"; $("file").click(); };
$("cover").onclick = () => { $("file").accept = "image/*"; $("file").click(); };
$("file").onchange = () => { open($("file").files[0]); $("file").value = ""; };
const panel = on => { $("panel").hidden = !on; $("edit").setAttribute("aria-expanded", on); $("edit").textContent = on ? "Close" : "Edit"; };
$("edit").onclick = () => panel($("panel").hidden);
$("full").onclick = () => document.fullscreenElement ? document.exitFullscreen() : document.documentElement.requestFullscreen?.();

let soon;
$("source").oninput = () => {
  clearTimeout(soon);
  number();
  soon = setTimeout(() => {
    const text = $("source").value;
    if (text === original) localStorage.removeItem(`visual:${look}`); else localStorage.setItem(`visual:${look}`, text);
    read(text, true);
  }, 150);
};
$("source").onscroll = () => { $("numbers").scrollTop = $("source").scrollTop; };
$("source").onkeydown = e => {
  if (e.key === "Tab" && !e.shiftKey && !e.altKey) { e.preventDefault(); document.execCommand("insertText", false, "  "); }
};
$("reset").onclick = () => { localStorage.removeItem(`visual:${look}`); choose(look, look === "yours" ? original : undefined); };
const save = (blob, name) => { const a = Object.assign(document.createElement("a"), { href: URL.createObjectURL(blob), download: name }); a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 1000); };
$("save").onclick = () => save(new Blob([$("source").value], { type: "text/plain" }), `${look}.wgsl`);

let recorder;
$("record").hidden = !window.MediaRecorder || !HTMLCanvasElement.prototype.captureStream;
$("record").onclick = () => {
  if (recorder) return recorder.stop();
  tap ??= audio.createMediaStreamDestination();
  gain.connect(tap);
  const kind = ["video/mp4;codecs=avc1.640033,mp4a.40.2", "video/mp4", "video/webm;codecs=vp9,opus", "video/webm"].find(k => MediaRecorder.isTypeSupported(k));
  const stream = new MediaStream([...$("picture").captureStream(60).getVideoTracks(), ...tap.stream.getAudioTracks()]);
  recorder = new MediaRecorder(stream, { mimeType: kind, videoBitsPerSecond: 16e6 });
  const parts = [];
  recorder.ondataavailable = e => parts.push(e.data);
  recorder.onstop = () => {
    save(new Blob(parts, { type: kind }), `${look}.${kind.includes("mp4") ? "mp4" : "webm"}`);
    gain.disconnect(tap);
    recorder = null;
    $("record").classList.remove("on");
    $("record").textContent = "Record";
  };
  recorder.start(1000);
  $("record").classList.add("on");
  $("record").textContent = "Stop";
};

addEventListener("dragover", e => { e.preventDefault(); document.body.classList.add("drop"); });
addEventListener("dragleave", e => { if (!e.relatedTarget) document.body.classList.remove("drop"); });
addEventListener("drop", e => { e.preventDefault(); document.body.classList.remove("drop"); open(e.dataTransfer.files[0]); });
addEventListener("keydown", e => {
  if (e.target.matches("textarea, input:not([type=range]), select") || e.metaKey || e.ctrlKey || e.altKey) return;
  if (e.key === " " && song && !e.target.matches("button")) { e.preventDefault(); $("play").click(); }
  if (e.key === "f") $("full").click();
  if (e.key === "e") $("edit").click();
  if (/^[1-9]$/.test(e.key)) $("looks").children[e.key - 1]?.click();
});
// While it plays and nothing is touched, only the picture is left.
let rest;
const awake = () => {
  wake();
  document.body.classList.remove("idle");
  clearTimeout(rest);
  rest = setTimeout(() => { if (playing && $("panel").hidden && !document.querySelector(".ui :focus-visible")) document.body.classList.add("idle"); }, 2600);
};
for (const e of ["pointermove", "pointerdown", "keydown", "input", "resize", "dragover"]) addEventListener(e, awake);

// ---- begin

let made;
try {
  vis = await Vis.open("visuals.wasm");
  known = vis.looks();
  screen = await Screen.open($("picture"), known.show).catch(() => null);
  if (!screen) {
    sorry("This page draws with WebGPU, and this browser does not have it (or has it off).\nA current Chrome, Edge or Safari has it.");
  } else {
    screen.stopped = () => problem({ line: 0, what: "Too slow to draw here: it was stopped.", fix: "Fewer turns in loops, fewer octaves of noise, fewer calls inside loops." });
    screen.device.lost.then(() => sorry("The graphics card stopped. Load the page again."));
    // `vis web FILE` serves the file too, and it is read again whenever it changes.
    const mine = location.search === "?yours" && await fetch("yours.wgsl", { cache: "no-store" }).then(r => r.ok && r.headers.get("x-vis") ? r.text() : null).catch(() => null);
    const tabs = known.looks.map(l => [l.id, vis.read(l.source).name]);
    if (mine) tabs.unshift(["yours", "Yours"]);
    $("looks").replaceChildren(...tabs.map(([id, name]) => {
      const b = Object.assign(document.createElement("button"), { textContent: name, onclick: () => choose(id, id === "yours" ? latest : undefined) });
      b.dataset.id = id;
      return b;
    }));
    let latest = mine;
    const asked = known.looks.find(l => l.id === location.hash.slice(1))?.id;
    await choose(mine ? "yours" : asked ?? "light-show", mine || undefined);
    if (mine) setInterval(async () => {
      const text = await fetch("yours.wgsl", { cache: "no-store" }).then(r => r.ok ? r.text() : latest).catch(() => latest);
      if (text === latest) return;
      latest = text;
      if (look === "yours") { original = text; $("source").value = text; read(text, true); }
    }, 500);
    requestAnimationFrame(tick);
    made = new Promise((done, fail) => {
      const w = new Worker("ear.js", { type: "module" });
      w.onmessage = e => { done(e.data); w.terminate(); };
      w.onerror = fail;
    });
    awake();
  }
} catch (e) {
  sorry(`The page could not start: ${e.message}`);
}
