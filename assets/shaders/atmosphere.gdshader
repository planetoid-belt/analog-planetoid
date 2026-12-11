shader_type spatial;
render_mode unshaded;

group_uniforms PlayerControlled;
/// How quickly density fades from the center toward the horizon edge.
instance uniform float density_falloff : hint_range(1.0, 10.0, 0.01) = 4.0;
/// Main tint of the atmosphere.
instance uniform vec3 atmosphere_color : source_color = vec3(0.0, 0.81, 0.98);
/// Enable to override atmosphere color with color of temperature texture
instance uniform bool use_temperature = true;
/// Sample point of temperature texture
instance uniform float temperature : hint_range(0.0, 1.0, 0.01) = 0.5;
/// Color gradient from cold to warm temperatures
uniform sampler2D temperature_texture : filter_nearest, repeat_disable;

group_uniforms Geometry;
/// Set to radius of the atmosphere mesh
uniform float base_radius = 4.0;
/// Set to radius of unaltered planetoid
uniform float planetoid_radius = 2.165;
/// Expands or shrinks the atmosphere shell along its surface normals.
instance uniform float shell_offset : hint_range(-1.0, 2.0, 0.01) = 0.0;
/// Set to position of sun
uniform vec3 sun_position;

group_uniforms Performance;
/// Number of ray marching sample points from camera
uniform int num_scatter_points = 10;
/// Number of ray marching sample points from each scatter point
uniform int num_optical_depth_points = 10;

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
	float height_above_surface = length(sample_point - planetoid_center) - planetoid_radius;
	float height_normalized = height_above_surface / (radius - planetoid_radius);
	float local_density = exp(-height_normalized * density_falloff) * (1.0 - height_normalized);
	return local_density;
}

float opticalDepth(vec3 planetoid_center, vec3 ray_origin, vec3 ray_dir, float ray_length) {
	vec3 density_sample_point = ray_origin;
	float step_size = ray_length / float(num_optical_depth_points - 1);
	float optical_depth = 0.0;

	for (int i = 0; i < num_optical_depth_points; i++) {
		float local_density = densityAtPoint(planetoid_center, density_sample_point);
		optical_depth += local_density * step_size;
		density_sample_point += ray_dir * step_size;
	}
	return optical_depth;
}

float calculateLight(vec3 planetoid_center, float ray_origin, vec3 ray_dir, float ray_length, vec3 dir_to_sun) {
	float radius = base_radius + shell_offset;
	vec3 scatter_point = ray_origin * ray_dir;
	float step_size = ray_length / float(num_scatter_points - 1);
	float scattered_light = 0.0;

	for (int i = 0; i < num_scatter_points; i++) {
		float sun_ray_length = raySphereIntersect(scatter_point, dir_to_sun, planetoid_center, radius).y;
		float sun_ray_optical_depth = opticalDepth(planetoid_center, scatter_point, dir_to_sun, sun_ray_length);
		float view_ray_optical_depth = opticalDepth(planetoid_center, scatter_point, -ray_dir, step_size * float(i));
		float transmittance = exp(-(sun_ray_optical_depth + view_ray_optical_depth));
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
	float radius = base_radius + shell_offset;
	vec2 hit_info = raySphereIntersect(vec3(0.0), normalize(VERTEX), NODE_POSITION_VIEW, radius);

	float depth_sample = texture(depth_texture, SCREEN_UV).r;
	vec4 upos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth_sample, 1.0);
	vec3 pixel_position = upos.xyz / upos.w;

	vec4 sun_view = VIEW_MATRIX * vec4(sun_position, 1.0);
	vec3 dir_to_sun = normalize((sun_view.xyz / sun_view.w) - NODE_POSITION_VIEW);
	float dst_through_atmos = (min(hit_info.y, length(pixel_position)) - hit_info.x);

	float light = calculateLight(NODE_POSITION_VIEW, hit_info.x, normalize(VERTEX), dst_through_atmos, dir_to_sun);
	ALPHA = (light * 0.7) + 0.3;

	if (use_temperature) {
		ALBEDO = texture(temperature_texture, vec2(temperature, 0.0)).rgb;
	}
	else {
		ALBEDO = atmosphere_color;
	}
}
