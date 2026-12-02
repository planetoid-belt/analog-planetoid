shader_type spatial;
render_mode unshaded;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
uniform sampler2D palette: filter_nearest;
uniform int paletteWidth;
uniform int paletteHeight;
const float pixelSize = 4.0;

vec3 pixelate(vec2 viewportSize, vec2 screenUV) {
	vec2 numPixels = viewportSize / pixelSize;
	vec2 sampleUV = screenUV * numPixels;
	sampleUV = floor(sampleUV) / numPixels;
	vec3 finalColor = texture(screen_texture, sampleUV).rgb;
	return finalColor;
}

void applyPalette(inout vec3 color) {
	float closestDistance = 3.0;
	for (int y = 0; y < paletteHeight; y++) {
		for (int x = 0; x < paletteWidth; x++) {
			vec3 paletteColor = texelFetch(palette, ivec2(x, y), 0).rgb;
			float colorDistance = distance(color, paletteColor);
			if (colorDistance < closestDistance) {
				color = paletteColor;
				closestDistance = colorDistance;
			}
		}
	}
	// color = vec3(distance(vec3(0.0, 0.0, 0.0), vec3(1.0, 1.0, 1.0)) / 3.0, 0.0, 0.0);
}

void vertex() {
	// Called for every vertex the material is visible on.
}

void fragment() {
	vec3 color = pixelate(VIEWPORT_SIZE, SCREEN_UV);
	applyPalette(color);
	ALBEDO = color;
}
