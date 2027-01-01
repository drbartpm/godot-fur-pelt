#[compute]
#version 450
// guide hairs, see pelt_sim.gd
layout(local_size_x = 64) in;
layout(set = 0, binding = 0, std430) readonly buffer Rest { vec4 rest[]; };          // per guide: K points, normal, bones, weights
layout(set = 0, binding = 1, std430) readonly buffer Bones { vec4 bones[]; };        // 3 rows each
layout(set = 0, binding = 2, std430) buffer State { vec4 st[]; };                    // per point: place, speed (world)
layout(set = 0, binding = 3, rgba16f) uniform image2D offs;
layout(push_constant, std430) uniform P { vec4 wind_dt; vec4 par; vec4 misc; } p;    // par = stiffness, drag, damping, reset; misc = time, guides, points, bristle
void main() {
	int g = int(gl_GlobalInvocationID.x), n = int(p.misc.y), K = int(p.misc.z); if (g >= n) return;
	int r = g * (K + 3); vec4 bi = rest[r + K + 1], bw = rest[r + K + 2]; vec4 m0 = vec4(0), m1 = vec4(0), m2 = vec4(0);
	for (int i = 0; i < 4; i++) { int b = int(bi[i]) * 3; m0 += bones[b] * bw[i]; m1 += bones[b + 1] * bw[i]; m2 += bones[b + 2] * bw[i]; }
	vec3 nn = rest[r + K].xyz; nn = normalize(vec3(dot(m0.xyz, nn), dot(m1.xyz, nn), dot(m2.xyz, nn)));
	float dt = clamp(p.wind_dt.w, 0.001, 0.05); int s = g * K * 2; vec3 t[8], x[8], v[8]; float seg[8]; float len = 0.0;
	for (int k = 0; k < K; k++) { vec4 q = vec4(rest[r + k].xyz, 1.0); t[k] = vec3(dot(m0, q), dot(m1, q), dot(m2, q)); x[k] = st[s + k * 2].xyz; v[k] = st[s + k * 2 + 1].xyz; seg[k] = k > 0 ? distance(t[k], t[k - 1]) : 0.0; len += seg[k]; }
	vec3 up0 = nn * p.misc.w * 0.55 * smoothstep(0.1, 0.7, nn.y); vec3 at[8]; for (int k = 0; k < K; k++) { at[k] = t[k]; float u = float(k) / float(K - 1); t[k] += up0 * len * u * (2.0 - u); }          // hackles
	if (p.par.w > 0.5 || distance(x[0], t[0]) > 2.0) for (int k = 0; k < K; k++) { x[k] = t[k]; v[k] = vec3(0.0); }
	vec3 tv = (t[0] - x[0]) / dt, from = x[0]; float own = fract(float(g) * 0.61803); int sub = int(ceil(dt * 120.0)); float h = dt / float(sub);
	vec3 w = p.wind_dt.xyz * (0.7 + 0.5 * sin(p.misc.x * 1.9 + dot(t[0], vec3(1.3, 0.4, 1.1))) + 0.3 * sin(p.misc.x * 5.3 + dot(t[0], vec3(3.1, 1.0, 2.3))));
	for (int q = 0; q < sub; q++) {
		vec3 back = (t[0] - from) * (1.0 - float(q + 1) / float(sub)); x[0] = t[0] - back;          // the root goes with the skin, evenly through the frame
		for (int k = 1; k < K; k++) {
			float u = float(k) / float(K - 1), ks = min(p.par.x * (0.3 / max(len, 0.05)) * (1.0 + 2.5 * (1.0 - u)) * (0.92 + 0.16 * own), 4000.0);
			v[k] += (ks * (t[k] - back - x[k]) + p.par.y * (w - v[k])) * h; v[k] += (tv - v[k]) * (1.0 - exp(-p.par.z * h)); vec3 was = x[k]; x[k] += v[k] * h;
			vec3 d = x[k] - x[k - 1]; float l = length(d); x[k] = l > 1e-5 ? x[k - 1] + d / l * seg[k] : x[k - 1] + nn * seg[k];
			float up = dot(x[k] - x[0], nn), least = min(dot(t[k] - t[0], nn), 0.0) + 0.35 * max(dot(t[k] - t[0], nn), 0.0); if (up < least) x[k] += nn * (least - up);
			v[k] = (x[k] - was) / h;
		}
	}
	for (int k = 0; k < K; k++) {
		st[s + k * 2] = vec4(x[k], 0.0); st[s + k * 2 + 1] = vec4(k > 0 ? v[k] : tv, 0.0);
		imageStore(offs, ivec2(g, K + k), p.par.w > 0.5 ? vec4(0.0) : imageLoad(offs, ivec2(g, k))); imageStore(offs, ivec2(g, k), vec4(x[k] - at[k], 1.0));
	}
}
