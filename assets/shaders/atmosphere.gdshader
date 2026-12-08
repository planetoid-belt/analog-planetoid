shader_type spatial;
render_mode unshaded;

group_uniforms Color;
/// Main tint of the atmosphere.
uniform vec3 atmosphere_color : source_color = vec3(0.2, 0.6, 1.0);
/// Optional tint for the outer horizon rim when rim_intensity > 0.
uniform vec3 rim_color : source_color = vec3(0.4, 0.8, 1.0);

group_uniforms Density;
/// Optical thickness (opacity multiplier) of the atmosphere.
uniform float thickness : hint_range(0.0, 2.0, 0.01) = 0.25;
/// How quickly density fades from the center toward the horizon edge.
uniform float falloff : hint_range(0.1, 8.0, 0.05) = 2.0;
/// Maximum allowed opacity so thick atmospheres can stay translucent.
uniform float max_alpha : hint_range(0.0, 1.0, 0.01) = 1.0;

group_uniforms Rim;
// Adds a glowing halo along the silhouette edge of the atmosphere.
uniform float rim_intensity : hint_range(0.0, 2.0, 0.01) = 0.0;
// Controls how tight the rim glow is near the edge.
uniform float rim_falloff : hint_range(0.5, 8.0, 0.05) = 3.0;

group_uniforms Geometry;
// Expands or shrinks the atmosphere shell along its surface normals.
uniform float shell_offset : hint_range(-1.0, 2.0, 0.01) = 0.0;

void vertex() {
	VERTEX += NORMAL * shell_offset;
}

void fragment() {
	float depth = clamp(dot(normalize(-VERTEX), normalize(NORMAL)), 0.0, 1.0);
	float core_density = pow(depth, falloff) * thickness;
	float rim = pow(1.0 - depth, rim_falloff) * rim_intensity;

	float total_alpha = core_density + rim;
	float rim_weight = clamp(rim / max(total_alpha, 0.0001), 0.0, 1.0);

	ALBEDO = mix(atmosphere_color, rim_color, rim_weight);
	ALPHA = clamp(total_alpha, 0.0, max_alpha);
}
