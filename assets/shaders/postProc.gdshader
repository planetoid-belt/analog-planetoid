shader_type spatial;
render_mode unshaded;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;

/**
The color palette used by the shader. 
Make sure to specify the correct [code]paletteWidth[/code] & [code]paletteHeight[/code]
*/
uniform sampler2D palette: filter_nearest;

/** 
Assuming uniform squares of colors in a palette, how many colors wide is it? 
I.e How many colors are in a palette row? 
*/
uniform int paletteWidth;

/** 
Assuming uniform squares of colors in a palette, how many colors tall is it? 
I.e how many rows of colors are there? 
*/
uniform int paletteHeight;
const float pixelSize = 1.0;

vec3 pixelate(vec2 viewportSize, vec2 screenUV) {
	vec2 numPixels = viewportSize / pixelSize;
	vec2 sampleUV = screenUV * numPixels;
	sampleUV = floor(sampleUV) / numPixels;
	vec3 finalColor = texture(screen_texture, sampleUV).rgb;
	return finalColor;
}

void applyPalette(inout vec3 color) {
	float closestDistance = 999.9;
	vec3 closestColor;
	for (int y = 0; y < paletteHeight; y++) {
		for (int x = 0; x < paletteWidth; x++) {
			vec3 paletteColor = texelFetch(palette, ivec2(x, y), 0).rgb;
			float paletteDistance = distance(color, paletteColor);
			if (paletteDistance < closestDistance) {
				closestColor = paletteColor;
				closestDistance = paletteDistance;
			}
		}
	}
	color = closestColor;
}

void vertex() {
	// Called for every vertex the material is visible on.
}

void fragment() {
	vec3 color = pixelate(VIEWPORT_SIZE, SCREEN_UV);
	applyPalette(color);
	ALBEDO = color;
}
