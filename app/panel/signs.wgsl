// Signs and coloured glyphs: a mask or a picture out of an atlas, as icon_fs in mac/shaders.metal.inc.
fn slot_cov(ix: u32, pt: vec2f) -> f32 {
    if (ix >= arrayLength(&clips) || ix == 0xffffu) { return 1.0; }
    return clip_coverage(clips[ix], pt, 0.5 / max(u.scale, 1.0));
}
@fragment
fn mask_fs(in: GlyphVOut) -> @location(0) vec4f {
    let a = textureSampleLevel(atlas, atlas_samp, in.uv, 0.0).r * slot_cov(in.clip_ix, in.pt);
    if (a <= 0.002) { discard; }
    return in.color * a;
}
@fragment
fn color_fs(in: GlyphVOut) -> @location(0) vec4f {
    let c = textureSampleLevel(atlas, atlas_samp, in.uv, 0.0);
    let a = c.a * slot_cov(in.clip_ix & 0xffffu, in.pt);
    if (a <= 0.002) { discard; }
    return vec4f(c.rgb * a, a) * in.color.a;
}
