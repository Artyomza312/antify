// The WebAssembly side: `Vis` wraps what page.blood exports. No other code touches its memory.
export class Vis {
  static async open(url) {
    const answer = await fetch(url);
    if (!answer.ok) throw new Error("visuals.wasm did not load");
    const kind = answer.headers.get("content-type") || "";
    const { instance } = kind.startsWith("application/wasm")
      ? await WebAssembly.instantiateStreaming(answer, {})
      : await WebAssembly.instantiate(await answer.arrayBuffer(), {});
    return new Vis(instance.exports);
  }
  constructor(e) {
    this.e = e;
    e.__wasm_call_ctors?.();
    this.h = e.vis_open();
    this.room = 0;
    this.frame_ = this.take(32);
    this.params_ = this.take(4096);
    this.heard_ = this.take(8832 * 4);
    this.signals_ = this.take(29 * 4);
  }
  take(bytes) {
    const p = this.e.blood_alloc(bytes, 16) >>> 0;
    if (!p) throw new Error("out of memory");
    return p;
  }
  // Runs `f` with a copy of `bytes` in there.
  lend(bytes, f) {
    const p = this.take(bytes.byteLength || 1);
    new Uint8Array(this.e.memory.buffer, p, bytes.byteLength).set(new Uint8Array(bytes.buffer, bytes.byteOffset, bytes.byteLength));
    try { return f(p); } finally { this.e.blood_free(p, bytes.byteLength || 1); }
  }
  text() {
    const n = this.e.vis_text(this.h, this.frame_, 0);
    const p = this.take(n || 1);
    this.e.vis_text(this.h, p, n);
    const s = new TextDecoder().decode(new Uint8Array(this.e.memory.buffer, p, n));
    this.e.blood_free(p, n || 1);
    return s;
  }
  looks() { this.e.vis_looks(this.h); return JSON.parse(this.text()); }
  // { ok, ...what it is or what is wrong }
  read(source) {
    const b = new TextEncoder().encode(source);
    const ok = this.lend(b, p => this.e.vis_read(this.h, p, b.length)) === 1;
    return { ok, ...JSON.parse(this.text()) };
  }
  set(name, value) {
    const b = new TextEncoder().encode(`${name}=${value}`);
    return this.lend(b, p => this.e.vis_set(this.h, p, b.length)) === 1;
  }
  cover(rgba) { this.lend(rgba, p => this.e.vis_cover(this.h, p, rgba.length)); return JSON.parse(this.text()); }
  hear(samples) { if (samples.length) this.lend(samples, p => this.e.vis_hear(this.h, p, samples.length)); }
  forget() { this.e.vis_forget(this.h); }
  // What one picture needs, as views that last until the next call.
  picture(width, height, time, count, pace) {
    const n = this.e.vis_frame(this.h, width, height, time, count, pace, this.frame_, 32, this.params_, 4096, this.heard_, 8832, this.signals_, 29);
    const m = this.e.memory.buffer;
    return {
      frame: new Uint8Array(m, this.frame_, 32), params: new Uint8Array(m, this.params_, n),
      heard: new Float32Array(m, this.heard_, 8832), signals: new Float32Array(m, this.signals_, 29),
    };
  }
  // The demo song, left and right.
  song() {
    const n = this.e.vis_song(this.h);
    const p = this.take(88200 * 4), left = new Float32Array(n / 2), right = new Float32Array(n / 2);
    for (let at = 0; at < n; at += 88200) {
      this.e.vis_song_part(this.h, at, p, 88200);
      const part = new Float32Array(this.e.memory.buffer, p, 88200), end = Math.min(88200, n - at);
      for (let i = 0; i < end; i += 2) { left[(at + i) / 2] = part[i]; right[(at + i) / 2] = part[i + 1]; }
    }
    return [left, right];
  }
}

// As a worker it makes the demo song, so that the page does not stand still meanwhile.
if (typeof WorkerGlobalScope !== "undefined" && self instanceof WorkerGlobalScope) {
  const [left, right] = (await Vis.open("visuals.wasm")).song();
  self.postMessage([left, right], [left.buffer, right.buffer]);
}
