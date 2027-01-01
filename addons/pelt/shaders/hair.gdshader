shader_type spatial;
render_mode cull_disabled, world_vertex_coords, shadows_disabled;
// Single hairs. Both edges of a hair lie on its middle line; it is opened towards the camera here. See PeltData for the layout.
uniform vec3 tint = vec3(1.0);
uniform float longest = 0.1;         // metres that COLOR.a = 1 stands for
uniform float size = 1.0;            // the animal against its size when the coat was grown
uniform float width = 0.0026;        // metres
uniform float fatten = 1.0;          // fewer hairs far off, each wider
uniform float density = 1.0;         // share of the hairs that is drawn
uniform float near = 0.0;            // > 0 = hairs for close by only: hair by hair they are gone at this distance (metres)
uniform sampler2D offs : filter_nearest, repeat_disable, hint_default_transparent;          // PeltSim.texture: where the guide hairs are
uniform int points = 0;              // 0 = no simulation, sway() moves the hair
uniform float split = 0.0;           // TIME < split = the renderer draws last frame again, for the motion vectors of TAA / FSR2 (PeltClock)
uniform vec3 lag = vec3(0.0);        // without simulation: how far the tips hang behind, share of their length, world
uniform vec3 wind = vec3(0.0);       // without simulation: share of the length, world
uniform float sway_k = 1.0;
uniform bool no_tangent = false;     // Godot's Compatibility renderer loses the TANGENT of skinned meshes (seen in 4.8): light the side that faces the camera
varying vec3 v_t;
varying vec3 v_n;
varying float v_u;
varying float v_r;
varying vec3 v_c;          // COLOR is sRGB, except in the Compatibility renderer, which has converted it already

vec3 guide(int g, float u, int row0) {
	float y = u * float(points - 1);
	int k = min(int(y), points - 2);
	return mix(texelFetch(offs, ivec2(g, row0 + k), 0).xyz, texelFetch(offs, ivec2(g, row0 + k + 1), 0).xyz, y - float(k));
}

vec3 sway(vec3 out_n, vec3 along, float u, float len, float r, vec3 w, float time) {
	vec3 o = lag * (0.7 + 0.6 * r);
	float ph = dot(w, vec3(2.1, 0.7, 1.7)) + r * 2.0;
	o += wind * (0.6 + sin(time * 2.3 + ph) + 0.5 * sin(time * 5.1 + ph * 2.3 + r * 6.0));
	o -= out_n * min(dot(o, out_n) + 0.05, 0.0);          // never into the body
	o *= sway_k * len * pow(u, 1.6);
	return o - along * dot(o, o) / max(2.0 * len * u, 0.02 * size);          // a bent hair does not get longer
}

void vertex() {
	float len = COLOR.a * longest * size;
	vec3 t = normalize(NORMAL);
	vec3 o = normalize(TANGENT);
	if (no_tangent) {
		vec3 seen = normalize(CAMERA_POSITION_WORLD - VERTEX);
		o = normalize(seen - t * dot(seen, t) + vec3(0.0, 0.3, 0.0));
	}
	if (points > 0) {
		int row0 = TIME < split ? points : 0;
		vec3 c = mix(guide(int(CUSTOM0.y + 0.5), UV.y, row0), guide(int(CUSTOM0.x + 0.5), UV.y, row0), CUSTOM0.z) * CUSTOM0.w * (0.85 + 0.3 * UV2.x);
		VERTEX += c;
		t = normalize(t + c * UV.y / max(len, 0.03 * size));
	} else {
		VERTEX += sway(o, t, UV.y, len, UV2.x, VERTEX, TIME);
	}
	vec3 to = CAMERA_POSITION_WORLD - VERTEX;
	float d = length(to);
	vec3 side = normalize(cross(t, to / d));
	float w = width * size * fatten * (1.0 - 0.8 * UV.y * UV.y) * (0.7 + 0.6 * UV2.x) * mix(0.55, 1.0, smoothstep(0.03, 0.12, len));
	float px = abs(2.0 * d / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y));          // one pixel in metres here
	float ww = max(w, px * 1.15);
	float keep = clamp(w / ww, 0.0, 1.0);          // thinner than a pixel: whole hairs go and the rest stay a pixel wide (dotting them out is grain in motion)
	if (near > 0.0) keep *= 1.0 - smoothstep(near * 0.6, near, d);
	float mine = fract(UV2.x * 97.0);
	ww *= clamp((keep * density * 1.1 - mine) * 10.0, 0.0, 1.0);
	VERTEX += side * ww * (UV.x - 0.5);
	v_t = normalize((VIEW_MATRIX * vec4(t, 0.0)).xyz);
	v_n = o;
	v_u = UV.y;
	v_r = UV2.x;
	v_c = (OUTPUT_IS_SRGB ? COLOR.rgb : pow(COLOR.rgb, vec3(2.2))) * tint;
	NORMAL = o;
}

void fragment() {
	NORMAL = normalize((VIEW_MATRIX * vec4(v_n, 0.0)).xyz);
	ALBEDO = v_c * mix(0.30, 1.12, smoothstep(0.0, 0.75, v_u)) * (0.8 + 0.4 * v_r);
	AO = mix(0.35, 1.0, v_u);
	ROUGHNESS = 0.55;
	SPECULAR = 0.25;
}

void light() {          // hair light: bright across the hair, a gleam along it
	vec3 t = normalize(v_t);
	float tl = dot(t, LIGHT);
	float s = sqrt(max(1.0 - tl * tl, 0.0));
	float wrap = clamp((dot(NORMAL, LIGHT) + 0.35) / 1.35, 0.0, 1.0);
	DIFFUSE_LIGHT += ATTENUATION * LIGHT_COLOR * wrap * mix(1.0, s, 0.6) / PI * mix(0.5, 1.0, v_u) * 1.1;
	float th = dot(normalize(t + NORMAL * (v_r - 0.5) * 0.25), normalize(LIGHT + VIEW));
	float gleam = pow(sqrt(max(1.0 - th * th, 0.0)), 60.0);
	SPECULAR_LIGHT += ATTENUATION * LIGHT_COLOR * gleam * wrap * (0.05 + v_c * 0.7) * 0.35 * v_u;
}
