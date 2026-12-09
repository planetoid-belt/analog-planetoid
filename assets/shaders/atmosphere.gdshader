shader_type spatial;
render_mode unshaded;

uniform vec3 sun_position;
uniform int num_scatter_points = 4;

group_uniforms Color;
/// Main tint of the atmosphere.
uniform vec3 atmosphere_color : source_color = vec3(0.2, 0.6, 1.0);
/// Optional tint for the outer horizon rim when rim_intensity > 0.
//uniform vec3 rim_color : source_color = vec3(0.4, 0.8, 1.0);

group_uniforms Density;
/// Optical thickness (opacity multiplier) of the atmosphere.
//uniform float thickness : hint_range(0.0, 2.0, 0.01) = 0.25;
/// How quickly density fades from the center toward the horizon edge.
uniform float density_falloff : hint_range(0.1, 8.0, 0.05) = 1.0;
/// Maximum allowed opacity so thick atmospheres can stay translucent.
//uniform float max_alpha : hint_range(0.0, 1.0, 0.01) = 1.0;

//group_uniforms Rim;
// Adds a glowing halo along the silhouette edge of the atmosphere.
//uniform float rim_intensity : hint_range(0.0, 2.0, 0.01) = 0.0;
// Controls how tight the rim glow is near the edge.
//uniform float rim_falloff : hint_range(0.5, 8.0, 0.05) = 3.0;

group_uniforms Geometry;
// Set to radius of the atmosphere mesh
uniform float base_radius = 3.0;
// Set to radius of unaltered planetoid
uniform float planetoid_radius = 2.165;
// Expands or shrinks the atmosphere shell along its surface normals.
uniform float shell_offset : hint_range(-1.0, 2.0, 0.01) = 0.0;

uniform sampler2D depth_texture : hint_depth_texture;

vec2 raySphereIntersect(vec3 ray_origin, vec3 ray_dir, vec3 sphere_center, float sphere_radius) {
    float a = dot(ray_dir, ray_dir);
    vec3 origin_center = ray_origin - sphere_center;
    float b = 2.0 * dot(ray_dir, origin_center);
    float c = dot(origin_center, origin_center) - (sphere_radius * sphere_radius);
    float disc = b * b - 4.0 * a* c;
    if (disc < 0.0) {
        return vec2(-1.0, -1.0);
    }
	return vec2(-b - sqrt(disc), -b + sqrt(disc)) / (2.0 * a);
}

float densityAtPoint(vec3 planetoid_center, vec3 sample_point) {
	float radius = base_radius + shell_offset;
	float height_above_surface = length(sample_point - planetoid_center) - radius;
	float height_normalized = height_above_surface / (radius - planetoid_radius);
	float local_density = exp(-height_normalized * density_falloff) * (1.0 - height_normalized);
	return local_density;
}

float calculateLight(vec3 planetoid_center, vec3 ray_dir, float ray_length) {
	vec3 scatter_point = vec3(0.0);
	float step_size = ray_length / float(num_scatter_points - 1);
	float scattered_light = 0.0;
	for (int i = 0; i < num_scatter_points; i++) {
		float transmittance = 1.0;
		float local_density = densityAtPoint(planetoid_center, scatter_point);
		scattered_light += local_density * transmittance * step_size;
		scatter_point += ray_dir * step_size;
	}
	
	return scattered_light;
}

void vertex() {
	VERTEX += NORMAL * shell_offset;
}

void fragment() {
	//float depth = clamp(dot(normalize(-VERTEX), normalize(NORMAL)), 0.0, 1.0);
	//float core_density = pow(depth, falloff) * thickness;
	//float rim = pow(1.0 - depth, rim_falloff) * rim_intensity;

	//float total_alpha = core_density + rim;
	//float rim_weight = clamp(rim / max(total_alpha, 0.0001), 0.0, 1.0);

	//ALBEDO = mix(atmosphere_color, rim_color, rim_weight);
	ALBEDO = atmosphere_color;
	//ALPHA = clamp(total_alpha, 0.0, max_alpha);
	ALPHA = 1.0;
	float radius = base_radius + shell_offset;
	vec2 hit_info = raySphereIntersect(vec3(0.0), normalize(VERTEX), NODE_POSITION_VIEW, radius);
	float depth_sample = texture(depth_texture, SCREEN_UV).r;
    vec4 upos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth_sample, 1.0);
    vec3 pixel_position = upos.xyz / upos.w;
	float dst_through_atmos = (min(hit_info.y, length(pixel_position)) - hit_info.x) / radius;
	ALPHA = max(0.0, dst_through_atmos);
}
