shader_type canvas_item;
// Photo mode's film look (addons/photo_mode/README.md): a full-screen pass on
// a ColorRect, only while photo mode shows it (never in normal play). Works on
// the finished (tonemapped, sRGB) image. Every default is "no effect".
// Grain and vignette are sized against `ref_height` pixels, so a 4x photo has
// the same look as the screen.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;

uniform float exposure : hint_range(-2.0, 2.0) = 0.0;   // stops
uniform float contrast : hint_range(0.5, 2.0) = 1.0;
uniform float saturation : hint_range(0.0, 2.0) = 1.0;
uniform float warmth : hint_range(-1.0, 1.0) = 0.0;     // blue <-> amber
uniform float tint : hint_range(-1.0, 1.0) = 0.0;       // magenta <-> green
uniform float fade : hint_range(0.0, 0.5) = 0.0;        // lifted blacks
uniform float mono : hint_range(0.0, 1.0) = 0.0;        // black and white
uniform float sepia : hint_range(0.0, 1.0) = 0.0;
uniform float halation : hint_range(0.0, 1.0) = 0.0;    // red glow round highlights
uniform float vignette : hint_range(0.0, 1.0) = 0.0;
uniform float grain : hint_range(0.0, 1.0) = 0.0;
uniform float grain_seed = 0.0;
uniform float ref_height = 1080.0;
// A tiled photo (photo_mode.gd capture): this tile's corner and size in the
// whole picture (0..1), so the vignette, grain and glow span the whole of it.
uniform vec2 tile_origin = vec2(0.0);
uniform float tile_scale = 1.0;

float hash(vec2 p) {
	p = fract(p * vec2(443.897, 441.423));
	p += dot(p, p.yx + 19.19);
	return fract((p.x + p.y) * p.x);
}

float luma(vec3 c) {
	return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 full = tile_origin + uv * tile_scale;
	vec3 col = texture(screen_tex, uv).rgb;

	if (halation > 0.0) {
		// A wide, cheap ring of samples: bright parts bleed a warm red glow.
		float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
		vec2 r = vec2(15.0 / (ref_height * aspect), 15.0 / ref_height) / tile_scale;
		vec3 glow = vec3(0.0);
		for (int i = 0; i < 8; i++) {
			float a = float(i) * 0.785398;
			vec3 s = texture(screen_tex, uv + vec2(cos(a), sin(a)) * r).rgb;
			glow += max(s - 0.7, 0.0);
		}
		col += glow / 8.0 * vec3(1.0, 0.35, 0.15) * halation * 2.0;
	}

	col *= exp2(exposure);
	col *= vec3(1.0 + warmth * 0.12 + tint * 0.05, 1.0 - tint * 0.08, 1.0 - warmth * 0.14 + tint * 0.05);
	float l = luma(col);
	col = mix(vec3(l), col, saturation);
	col = (col - 0.5) * contrast + 0.5;
	if (mono > 0.0 || sepia > 0.0) {
		float g = luma(col);
		col = mix(col, vec3(g), max(mono, sepia));
		col = mix(col, g * vec3(1.07, 0.92, 0.72), sepia);
	}
	col = fade + col * (1.0 - fade);

	vec2 c = full - 0.5;
	if (vignette > 0.0) {
		float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
		float d = length(c * vec2(aspect, 1.0)) / length(vec2(aspect, 1.0) * 0.5);
		col *= 1.0 - vignette * 0.85 * smoothstep(0.35, 1.05, d);
	}
	if (grain > 0.0) {
		// Grain cells of about 1.5 screen pixels at ref_height, stronger in the mids.
		float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
		vec2 cell = floor(full * vec2(ref_height * aspect, ref_height) / 1.5);
		float n = hash(cell + grain_seed) + hash(cell * 1.7 + grain_seed + 3.1) - 1.0;
		float m = luma(col);
		col += n * grain * 0.14 * (0.35 + 4.0 * m * (1.0 - m));
	}
	COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
}
