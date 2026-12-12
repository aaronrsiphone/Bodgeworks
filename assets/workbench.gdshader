shader_type spatial;
render_mode diffuse_burley;

// Metre squares stay aligned with the build grid. fwidth keeps distant lines
// quiet instead of flickering when the camera orbits the bench.
void fragment() {
	vec2 cell = UV * 25.0;
	vec2 edge = abs(fract(cell + 0.5) - 0.5) / max(fwidth(cell), vec2(0.001));
	float line = 1.0 - min(min(edge.x, edge.y), 1.0);
	float checker = mod(floor(cell.x) + floor(cell.y), 2.0);
	vec3 base = mix(vec3(0.075, 0.125, 0.18), vec3(0.09, 0.15, 0.205), checker);
	ALBEDO = mix(base, vec3(0.20, 0.40, 0.48), line * 0.58);
	ROUGHNESS = 0.78;
}
