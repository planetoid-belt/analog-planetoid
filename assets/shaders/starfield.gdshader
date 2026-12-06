shader_type sky;

uniform vec3 space_color : source_color =
	vec3(0.001, 0.0005, 0.010);

uniform vec3 space_blue : source_color =
	vec3(0.004, 0.002, 0.025);

// Parameters
uniform float stars_per : hint_range(0.0, 1.0) = 0.0; // percentage of stars in sky
uniform float star_brightness = 3.3;
uniform float twinkle_speed = 3.0;
uniform float star_movement = 0.00;
uniform float flare_scale = 0.1; 

// Random generator 
float hash21(vec2 p)
{	
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Divide sky into grid
float star_layer(
	vec3 dir,
	float grid,
	float density,
	float base_size
)
{	//spherical coords
	if (stars_per <= 0.0001) return 0.0;
	float lon = atan(dir.z, dir.x);
	float lat = asin(clamp(dir.y, -1.0, 1.0));

	vec2 uv = vec2(
		lon / 6.2831853 + 0.5, // normalise
		lat / 3.1415926 + 0.5
	);
	// drift, rotate horizontally with a small wobble vertically
	uv.x += TIME * star_movement;
	// uv.y += sin(TIME * 0.15) * 0.00015;

	uv *= grid;
	uv.x *= 2.0;   // give longitude more grid cells
	vec2 cell = floor(uv); // cell value
	vec2 local = fract(uv) - 0.5; // pixel poisition inside grid square

	float random = hash21(cell); // spawn and cap random by density (max num. of stars per cell)
	if (random > density * stars_per) return 0.0;

	vec2 star_position = vec2(
		hash21(cell + vec2(12.4, 75.2)),
		hash21(cell + vec2(83.1, 42.7))) - 0.5;

	float px = min(length(fwidth(dir)) * grid / 3.1415926, 0.5); // pixel size in cell units
	float size_random = hash21(cell + vec2(51.7, 19.3));
	float size = base_size * (0.65 + size_random * 1.6); // set star sizes
	float min_size = px * 1.5;
	float fade = clamp(size / max(min_size, 0.00001), 0.0, 1.0);
	size = max(size, min_size);

	// circular star 
	float star = 0.0;
	float squeeze = max(cos(lat), 0.6); // squeeze stars near poles so no elongation
	vec2 dir_vec = local - star_position * 0.4;
	dir_vec.x *= squeeze;
	if (base_size < 0.05) {
		float distance_to_star = length(dir_vec);
		star = 1.0 - smoothstep(0.0, size, distance_to_star); // bright center stars with smoothed edges
		star *= fade * fade;
	}
	else {
		float r = mix(0.18, 0.3, size_random);   // tip reach, contained so never passes cell edge        
		vec2 q = abs(dir_vec) / r;
		float body = 1.0 - smoothstep(0.0, 1.0, pow(q.x, 0.4) + pow(q.y, 0.4)); // symmetric stars
		body = pow(body, 2.0);
		float center = 1.0 - smoothstep(0.0, size * 0.5, length(dir_vec));
		star = max(body, center) * fade;
	}
	
	// each star gets a random phase and speed so they don't twinkle at the same time
	float phase = hash21(cell + vec2(14.2, 91.7)) * 6.2831853;
	float speed = 0.6 + hash21(cell + vec2(71.3, 23.8)) * 1.2;
	
	// twinkle math :P
	float wave = 0.5 + 0.5 * sin(TIME * twinkle_speed * speed + phase);
	float wave2 = 0.5 + 0.5 * sin(TIME * twinkle_speed * speed * 0.37 + phase * 1.73);
	float raw_twinkle = clamp(wave * 0.70 + wave2 * 0.30, 0.0, 1.0);
	float twinkle = mix(0.05, 1.0, pow(raw_twinkle, 2.2));
	star *= twinkle;

	float brightness = 0.40 + hash21(cell + vec2(41.2, 87.6)) * 1.25;
	star *= brightness;

	return star;
}


void sky()
{
	vec3 dir = normalize(EYEDIR);
	float depth = 0.5 + 0.5 * dir.y; // 0.0-1.0
	vec3 color = mix(space_color, space_blue, depth * 0.18); // blends sky colors, slight gradient 
	float stars = 0.0; // init stars
	
	// grid layers for depth
	stars += star_layer(dir, 30.0,  0.1,  0.050);   // big crosses (was 150.0, 0.04)
	stars += star_layer(dir, 270.0, 0.06,  0.026);   // dots (densities halved for the uv.x *= 2.0 change)
	stars += star_layer(dir, 430.0, 0.0275, 0.017);

	// tints background stars blue 
	vec3 star_color = vec3(0.72, 0.84, 1.0);

	
	color += star_color * stars * star_brightness;
	COLOR = color;
}