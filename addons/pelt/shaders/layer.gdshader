shader_type spatial;
render_mode shadows_disabled, cull_back;
// Short fur in layers. The pattern hangs on the rest place of the skin (CUSTOM0, metres), so a hair stands on the same spot in every layer.
uniform sampler2D tex : source_color, hint_default_white, filter_linear_mipmap;
uniform vec3 tint = vec3(1.0);
uniform float longest = 0.1;         // metres that COLOR.a = 1 stands for
uniform float unit = 1.0;            // metres of fur -> units of the posed mesh
uniform float grain = 260.0;         // hairs per metre
uniform vec3 comb = vec3(0.0, -0.75, -0.6);
uniform float h : hint_range(0.0, 1.0) = 0.5;          // height of this layer
uniform float tallest = 0.055;       // the layers never stand higher than this
uniform float tallest_near = 0.055;  // the same from close by, where single hairs stand over them
uniform float near = 5.0;
varying vec3 rest;
varying float len;
varying float close;

float hash(ivec3 p) {          // whole numbers: a sine hash falls apart far from the origin
	uint n = uint(p.x) * 73856093u ^ uint(p.y) * 19349663u ^ uint(p.z) * 83492791u;
	n = (n ^ (n >> 13u)) * 1274126177u;
	return float((n ^ (n >> 16u)) & 65535u) / 65535.0;
}

void vertex() {
	len = COLOR.a * longest;
	float d = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	close = tallest_near < tallest ? 1.0 - smoothstep(near * 0.6, near, d) : 0.0;
	float l = min(len, mix(tallest, tallest_near, close)) * step(0.002, len) * unit;
	rest = CUSTOM0.xyz;
	vec3 n = normalize(NORMAL);
	vec3 c = comb - n * dot(comb, n);
	VERTEX += (n * 0.62 * h + c * h * h * 0.85) * l;
}

void fragment() {
	if (len < 0.003) discard;
	vec3 q = rest * grain;
	q += 0.45 * sin(q.yzx * 1.9 + 1.7 * sin(q.zxy * 0.83));          // bent: a straight grid shows as rows
	float r = hash(ivec3(floor(q)));
	float d = length(fract(q) - 0.5);
	// from close by the lowest layers are a closed undercoat, without pits down to the skin
	if (r < h * 0.9 - 0.08 * close || d > mix(0.62, 0.18, h) + 0.45 * close * clamp(1.0 - h * 2.5, 0.0, 1.0)) discard;
	ALBEDO = texture(tex, UV).rgb * (OUTPUT_IS_SRGB ? COLOR.rgb : pow(COLOR.rgb, vec3(2.2))) * tint * mix(mix(0.4, 0.6, close), 1.15, h) * (0.8 + 0.4 * r);
	AO = mix(0.4, 1.0, h);
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
}
