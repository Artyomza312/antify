// The WebGPU side. Two pictures take turns, as in metal.blood: the one being drawn, and the last one it may look at.
// A picture is only begun when the one before is done, and a new visual first shows on a few pixels what it costs: work
// given to the graphics card cannot be called back, and the rest of the screen waits for it too.
const TOO_LONG = 250; // ms
export class Screen {
  static async open(canvas, show) {
    if (!navigator.gpu) return null;
    const adapter = await navigator.gpu.requestAdapter({ powerPreference: "high-performance" });
    if (!adapter) return null;
    const device = await adapter.requestDevice();
    return new Screen(canvas, device, show);
  }
  constructor(canvas, device, show) {
    this.canvas = canvas;
    this.device = device;
    this.context = canvas.getContext("webgpu");
    this.format = navigator.gpu.getPreferredCanvasFormat();
    this.context.configure({ device, format: this.format, alphaMode: "opaque" });
    const U = GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST;
    const room = size => device.createBuffer({ size, usage: U });
    this.frame = room(32);
    this.params = room(4096);
    this.heard = room(8832 * 4);
    this.count = room(16);
    this.smooth = device.createSampler({ magFilter: "linear", minFilter: "linear", mipmapFilter: "linear" });
    const module = device.createShaderModule({ code: show });
    const line = (entryPoint, format) => device.createRenderPipeline({
      layout: "auto", vertex: { module, entryPoint: "show_vs" }, fragment: { module, entryPoint, targets: [{ format }] },
    });
    this.show = line("show_fs", this.format);
    this.half = line("half_fs", "rgba16float");
    this.n = 0;
    this.draws = null;
    this.busy = false;
    this.blurs = true; // whether the visual asks for the last picture blurred, which takes smaller copies of it
    this.late = 0;
    this.took = 0; // ms the last picture took, with the way there and back
  }
  size(width, height) {
    if (this.width === width && this.height === height) return;
    this.width = this.canvas.width = width;
    this.height = this.canvas.height = height;
    this.pictures?.forEach(p => p.texture.destroy());
    const levels = Math.floor(Math.log2(Math.max(width, height))) + 1;
    this.pictures = [0, 1].map(() => {
      const texture = this.device.createTexture({
        size: [width, height], format: "rgba16float", mipLevelCount: levels, usage: GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.TEXTURE_BINDING,
      });
      const views = Array.from({ length: levels }, (_, i) => texture.createView({ baseMipLevel: i, mipLevelCount: 1 }));
      const shrink = views.slice(0, -1).map(view => this.device.createBindGroup({
        layout: this.half.getBindGroupLayout(0), entries: [{ binding: 0, resource: view }, { binding: 1, resource: this.smooth }],
      }));
      const shown = this.device.createBindGroup({
        layout: this.show.getBindGroupLayout(0),
        entries: [{ binding: 0, resource: views[0] }, { binding: 1, resource: this.smooth }, { binding: 2, resource: { buffer: this.count } }],
      });
      return { texture, views, shrink, shown, all: texture.createView() };
    });
    this.bind();
  }
  bind() {
    if (this.draws) this.groups = this.pictures.map(p => this.group(this.draws, p, this.bytes));
  }
  group(draws, p, bytes) {
    return this.device.createBindGroup({
      layout: draws.getBindGroupLayout(0),
      entries: [
        { binding: 0, resource: { buffer: this.frame } }, { binding: 1, resource: { buffer: this.params, size: bytes } },
        { binding: 2, resource: { buffer: this.heard } }, { binding: 3, resource: p.all }, { binding: 4, resource: this.smooth },
      ],
    });
  }
  // Milliseconds a whole picture would take, tried on 64 pixels, then a thousand, then sixteen thousand; Infinity when even
  // those take too long.
  async trial(draws, bytes, { frame, params, heard }) {
    const q = this.device.queue, area = this.width * this.height;
    while (this.busy) await new Promise(r => setTimeout(r, 4));
    this.busy = true;
    q.writeBuffer(this.frame, 0, frame);
    q.writeBuffer(this.params, 0, params);
    q.writeBuffer(this.heard, 0, heard);
    const group = this.group(draws, this.pictures[(this.n + 1) % 2], bytes);
    let guess = 0;
    for (const side of [8, 32, 128]) {
      const w = Math.min(side, this.width), h = Math.min(side, this.height);
      const e = this.device.createCommandEncoder();
      const p = e.beginRenderPass({ colorAttachments: [{ view: this.pictures[this.n % 2].views[0], loadOp: "load", storeOp: "store" }] });
      p.setPipeline(draws);
      p.setBindGroup(0, group);
      p.setScissorRect((this.width - w) >> 1, (this.height - h) >> 1, w, h);
      p.draw(3);
      p.end();
      const from = performance.now();
      q.submit([e.finish()]);
      await q.onSubmittedWorkDone();
      const took = performance.now() - from;
      // The way there and back is a few milliseconds by itself.
      guess = Math.max(took - 6, 0) * area / (w * h);
      if (took > TOO_LONG || (side === 32 && guess > 20000)) { guess = Infinity; break; }
    }
    this.busy = false;
    return guess;
  }
  // Another visual: a function that puts it on the screen, and the milliseconds a picture would take (`guess`); or what the
  // browser says is wrong, with its line in the module. `first` is what `Vis.picture` gives for it.
  async change(wgsl, first) {
    const bytes = first.params.length;
    const device = this.device;
    device.pushErrorScope("validation");
    const module = device.createShaderModule({ code: wgsl });
    let draws = null;
    try {
      draws = await device.createRenderPipelineAsync({
        layout: "auto", vertex: { module, entryPoint: "shader_vs" }, fragment: { module, entryPoint: "vis_fs", targets: [{ format: "rgba16float" }] },
      });
    } catch { /* told below */ }
    const wrong = await device.popErrorScope();
    if (!draws || wrong) {
      const said = (await module.getCompilationInfo()).messages.find(m => m.type === "error");
      return { line: said?.lineNum ?? 0, what: said?.message ?? wrong?.message ?? "this browser cannot draw it" };
    }
    return { put: () => { this.draws = draws; this.bytes = bytes; this.bind(); }, guess: await this.trial(draws, bytes, first) };
  }
  draw({ frame, params, heard }) {
    if (this.busy || !this.groups || params.length !== this.bytes) return;
    const q = this.device.queue;
    q.writeBuffer(this.frame, 0, frame);
    q.writeBuffer(this.params, 0, params);
    q.writeBuffer(this.heard, 0, heard);
    q.writeBuffer(this.count, 0, new Uint32Array([this.n % 4096, 0, 0, 0]));
    const next = this.pictures[this.n % 2], last = this.groups[(this.n + 1) % 2];
    const e = this.device.createCommandEncoder();
    const pass = (view, pipeline, group) => {
      const p = e.beginRenderPass({ colorAttachments: [{ view, loadOp: "clear", storeOp: "store", clearValue: [0, 0, 0, 0] }] });
      p.setPipeline(pipeline);
      p.setBindGroup(0, group);
      p.draw(3);
      p.end();
    };
    pass(next.views[0], this.draws, last);
    if (this.blurs) next.shrink.forEach((group, i) => pass(next.views[i + 1], this.half, group));
    pass(this.context.getCurrentTexture().createView(), this.show, next.shown);
    this.busy = true;
    const from = performance.now();
    q.submit([e.finish()]);
    q.onSubmittedWorkDone().then(() => {
      this.busy = false;
      this.took = performance.now() - from;
      if (this.took > TOO_LONG && document.visibilityState === "visible" && ++this.late > 2) { this.draws = this.groups = null; this.stopped?.(); } else if (this.took <= TOO_LONG) this.late = 0;
    });
    this.n++;
  }
}
