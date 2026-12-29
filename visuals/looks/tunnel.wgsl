// @shader name("Tunnel")
// @about("A flight through a tunnel without an end. Every kick is a wave of light that runs ahead through its lamps; louder music flies faster, and each part of the song has lamps of its own.")
struct Params {
  // @color default(var(--cover-1, #ff2a3c)) label("Lamps")
  one: vec3f,
  // @color default(var(--cover-2, #5a7dff)) label("Other lamps")
  two: vec3f,
  // @range(0.3, 2) step(0.05) default(1) label("Speed")
  speed: f32,
  // @range(0, 2) step(0.05) default(1) label("Curves")
  curve: f32,
  // @range(0, 2) step(0.05) default(1) label("Glow")
  bloom: f32,
}

const GAP = 2.6;
const FLOOR = 0.62;

fn since(signal: f32) -> f32 { return -0.5 * log(max(signal, 0.000001)); }

// The middle of the tunnel at depth `z`.
fn middle(z: f32) -> vec2f {
  return params.curve * vec2f(1.35 * sin(z * 0.047) + 0.55 * sin(z * 0.113 + 1.0), 0.62 * sin(z * 0.061 + 2.0));
}

// Vivid, and never darker than a lamp may be.
fn lamp(c: vec3f) -> vec3f {
  let l = srgb_to_linear(c);
  let top = max(max(l.x, l.y), max(l.z, 0.02));
  let v = l / top;
  let low = min(min(v.x, v.y), v.z);
  return max(mix(vec3f(low), v, 1.25), vec3f(0.012));
}

// Follows a ray to the wall or the floor. Answers how far; `w` over 0.5 is the floor.
fn reach(from_: vec3f, way: vec3f) -> vec2f {
  var t = 0.02;
  var ground = 0.0;
  for (var i = 0; i < 34; i++) {
    let q = from_ + way * t;
    let c = q.xy - middle(q.z);
    let wall = 1.0 - length(c);
    let low = c.y + FLOOR;
    let d = min(wall, low);
    ground = select(0.0, 1.0, low < wall);
    if (d < 0.0012 * t + 0.0004 || t > 62.0) { break; }
    t += d * 0.96;
  }
  return vec2f(t, ground);
}

// The light at a place on the wall: the lamps in it, and what they throw on the concrete.
fn wall_light(q: vec3f, eye: f32, foot: f32, kind: i32, a: vec3f, b: vec3f, rough: f32) -> vec3f {
  let c = q.xy - middle(q.z);
  let ang = atan2(c.x, c.y);
  let far = max(q.z - eye, 0.0);
  var z = q.z;
  if (kind == 2) { z += ang / TAU * GAP; }
  let n = floor(z / GAP + 0.5);
  let dz = z - n * GAP;
  let h = hash11(n * 0.371 + 2.0);
  // A wave that left here a moment ago is that far ahead now.
  let ago = min(far / 26.0, 2.6);
  let beat = past(0.03, ago);
  let hit = clamp((beat - past(0.03, ago + 0.12)) * 3.6, 0.0, 1.0);
  let air = past(0.5, ago * 0.8);
  var on = 0.10 + 0.55 * beat * beat + 1.9 * hit;
  on *= sound.alive * 0.92 + 0.08;
  let ink = select(a, b, i32(abs(n)) % 4 == 3);
  // Lamps are a line in the wall; far away it is thinner than a pixel, and dimmer for it.
  let thin = 0.030;
  let w = max(thin, foot * 0.75);
  var line = exp(-pow(dz / w, 2.0)) * thin / w;
  var near_ = exp(-abs(dz) * 3.0);
  var arc = 1.0;
  if (kind == 1) {
    // Pieces of a ring, somewhere else each time.
    let mid = (h - 0.5) * 4.2;
    let off = abs(fract((ang - mid) / TAU + 0.5) - 0.5) * TAU;
    arc = smoothstep(0.95, 0.90, off);
    near_ *= 0.25 + 0.75 * exp(-max(off - 0.9, 0.0) * 2.2);
  }
  var col = ink * line * arc * on * 5.5 + vec3f(1.0) * line * arc * on * on * 1.5;
  if (kind == 3) {
    // Tubes along the way, in pieces.
    let side = abs(abs(ang) - 0.88);
    let ws = max(0.018, foot * 0.4);
    let piece = smoothstep(1.10, 1.00, abs(dz));
    col = (ink * 5.0 + vec3f(1.3) * on) * exp(-pow(side / ws, 2.0)) * 0.018 / ws * piece * on;
    near_ = 0.62 * exp(-side * 2.6);
  }
  // Two thin lines that lead the way.
  let rail = abs(abs(ang) - 1.93);
  let wr = max(0.007, foot * 0.35);
  col += mix(b, vec3f(1.0), 0.25) * exp(-pow(rail / wr, 2.0)) * 0.007 / wr * (0.35 + 1.4 * air);
  // Concrete in rings, with a seam and stains.
  let seam = smoothstep(0.03 + foot, 0.0, abs(abs(dz) - GAP * 0.5));
  let plate = 0.75 + 0.35 * rough - 0.5 * seam;
  col += ink * near_ * near_ * on * 0.34 * plate;
  return col;
}

fn shade(uv: vec2f, px: vec2f) -> vec4f {
  let p = aspect_uv(px);
  let dot_ = 1.0 / min(frame.resolution.x, frame.resolution.y);
  let kick = since(sound.kick);
  let part = i32(sound.part + 0.5);

  // The flight: runs with the loudness, and each kick gives a push.
  let push = sound.kicks - exp(-kick * 5.0);
  let eye_z = (sound.flow * 6.5 + frame.time * 1.6 + push * 0.55) * params.speed;
  let at = middle(eye_z);
  let ahead = middle(eye_z + 5.0) - at;
  let look = normalize(vec3f(ahead * 0.85, 5.0));
  let lean = -ahead.x * 0.055 + 0.02 * sin(frame.time * 0.31);
  let q = rot2(p, lean);
  let right = normalize(vec3f(look.z, 0.0, -look.x));
  let up = cross(look, right);
  let zoom = 0.80 - 0.05 * exp(-kick * 7.0) * sound.alive - 0.07 * sound.drop;
  let way = normalize(look * zoom + right * q.x + up * q.y);
  let from_ = vec3f(at + vec2f(0.0, -0.06), eye_z);

  let kind = ((part % 4) + 4) % 4;
  let a = lamp(select(params.one, params.two, part % 2 != 0));
  let b = lamp(select(params.two, params.one, part % 2 != 0));

  let r = reach(from_, way);
  var hit = from_ + way * r.x;
  let c = hit.xy - middle(hit.z);
  // How long a pixel is on the wall there.
  let slope = max(length(way.xy - (middle(hit.z + 0.1) - middle(hit.z)) * 10.0 * way.z), 0.03);
  let foot = r.x * dot_ * 1.25 / slope;
  var col = vec3f(0.0);
  if (r.y < 0.5) {
    let rough = gnoise(vec2f(atan2(c.x, c.y) * 5.0, hit.z * 2.3)) * 0.6 + gnoise(vec2f(atan2(c.x, c.y) * 19.0, hit.z * 9.0)) * 0.4 * smoothstep(0.12, 0.02, foot);
    col = wall_light(hit, eye_z, foot, kind, a, b, rough);
  } else {
    // A wet floor: it shows the lamps once more, in long streaks.
    let wet = 0.5 + 0.5 * gnoise(vec2f(hit.x * 1.6, hit.z * 0.7));
    let wave_ = vec2f(gnoise(vec2f(hit.x * 9.0, hit.z * 5.0)), gnoise(vec2f(hit.x * 6.0 + 9.0, hit.z * 1.7))) * vec2f(0.012, 0.030);
    let back = normalize(vec3f(way.x + wave_.x, -way.y + wave_.y, way.z));
    let s = reach(hit + vec3f(0.0, 0.004, 0.0), back);
    let there = hit + back * s.x;
    let shine = pow(1.0 - clamp(back.y, 0.0, 1.0), 3.0);
    let light = wall_light(there, eye_z, max((r.x + s.x) * dot_ * 1.6 / slope, 0.055), kind, a, b, 0.0);
    col = light * mix(0.10, 0.62, shine) * mix(0.45, 1.0, smoothstep(0.35, 0.65, wet));
  }

  // Haze hangs in it: far lamps drown in their own light.
  let thick = 1.0 - exp(-r.x * 0.040);
  let end_ = past(0.03, min(r.x / 26.0, 2.6));
  col = mix(col, a * (0.012 + 0.20 * end_ * end_ * sound.alive + 0.20 * sound.drop), thick * 0.75);
  // Bloom, from the picture before.
  let before = glow(uv, 0.035).rgb;
  let wide = glow(uv, 0.11).rgb;
  col += (before * before * 0.24 + wide * wide * 0.075) * params.bloom;
  col = vec3f(1.0) - exp(-col * 1.35);
  let far = length((uv - 0.5) * vec2f(1.0, 0.85));
  col *= 1.0 - 0.45 * smoothstep(0.32, 0.72, far);
  return vec4f(clamp(linear_to_srgb(col) + grain(px, 0.014), vec3f(0.0), vec3f(1.0)), 1.0);
}
