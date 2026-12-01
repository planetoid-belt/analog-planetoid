shader_type spatial;
render_mode unshaded;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
const float pixelSize = 4.0;

void vertex() {
	// Called for every vertex the material is visible on.
}

void fragment() {
	vec2 numPixels = VIEWPORT_SIZE / pixelSize;
	vec2 sampleUV = SCREEN_UV * numPixels;
	sampleUV = floor(sampleUV) / numPixels;
	vec3 c = textureLod(screen_texture, sampleUV, 0.0).rgb;
	ALBEDO = c;
}

//void light() {
//	// Called for every pixel for every light affecting the material.
//	// Uncomment to replace the default light processing function with this one.
//}
