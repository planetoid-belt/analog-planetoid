shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;


uniform float phase = 0.0;          // rotation angle around the planet axis
uniform float swirl = 0.0;          // slow evolution of the warp

uniform float cloud_scale = 2.5;  // higher = smaller and more clouds
uniform float coverage = 0.15;     // higher = fewer clouds
uniform float softness = 0.2;      
uniform float warp_amount = 4.0;   //higher = more curl
uniform float opacity = 0.7;

varying vec3 dir;

void vertex() {
	dir = normalize(VERTEX);        
}

// Code below from book of shaders chapters 10/11: pseudo-random number from a coordinate (3D version)
float random(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453123);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);

	float a = random(i);
	float b = random(i + vec3(1.0, 0.0, 0.0));
	float c = random(i + vec3(0.0, 1.0, 0.0));
	float d = random(i + vec3(1.0, 1.0, 0.0));
	float e = random(i + vec3(0.0, 0.0, 1.0));
	float g = random(i + vec3(1.0, 0.0, 1.0));
	float h = random(i + vec3(0.0, 1.0, 1.0));
	float k = random(i + vec3(1.0, 1.0, 1.0));

	return mix(mix(mix(a, b, f.x), mix(c, d, f.x), f.y),
	           mix(mix(e, g, f.x), mix(h, k, f.x), f.y), f.z);
}

// fractal Brownian motion
float fbm(vec3 p, int octaves) {
	float value = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < octaves; i++) {
		value += amplitude * noise(p);
		p *= 2.0;
		amplitude *= 0.5;
	}
	return value;
}

void fragment() {
	vec3 d = normalize(dir);

	// rotate the cloud field around the Y axis: this is what the MIDI speed drives
	float c = cos(phase);
	float s = sin(phase);
	vec3 p = vec3(c * d.x - s * d.z, d.y, s * d.x + c * d.z);

	// domain warping: use fbm to distort where we sample the main fbm
	vec3 q = vec3(
		fbm(p * 2.0 + vec3(0.0, swirl, 0.0), 3),
		fbm(p * 2.0 + vec3(5.2, 1.3, 2.8) + vec3(-swirl, 0.0, 0.0), 3),
		fbm(p * 2.0 + vec3(1.7, 9.2, 4.1) + vec3(0.0, 0.0, swirl), 3));

	float n = fbm(p * cloud_scale + (q - 0.5) * warp_amount, 4);

	// threshold the noise into cloud shapes with a soft edge
	float cloud = smoothstep(coverage, coverage + softness, n);

	ALBEDO = vec3(1.0);
	ALPHA = cloud * opacity;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}