shader_type canvas_item;
render_mode unshaded;

uniform int pixelSize = 1;
uniform bool usePalette = true;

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

vec4 pixelate(vec2 screenPixelSize, vec2 screenUV) {
	vec3 colorSum;
	ivec2 texelCoord = ivec2(screenUV / screenPixelSize);
	ivec2 texelCorner = texelCoord - texelCoord % pixelSize;
	for (int y; y < pixelSize; y++) {
		for (int x; x < pixelSize; x++) {
			ivec2 texelSample = texelCorner + ivec2(x, y);
			colorSum += texelFetch(screen_texture, texelSample, 0).rgb;
		}
	}
	colorSum /= float(pixelSize);
	vec2 numPixels = 1.0 / (screenPixelSize * float(pixelSize));
	vec2 sampleUV = (floor(screenUV * numPixels) + 0.5) / numPixels;
	//return texture(screen_texture, sampleUV);
	return vec4(colorSum, 1.0);
}

void applyPalette(inout vec3 color) {
	float closestDistance = 999.9;
	vec3 closestColor = color;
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
	vec4 sampled = pixelate(SCREEN_PIXEL_SIZE, SCREEN_UV);
	vec3 color = sampled.rgb;
	if (usePalette) applyPalette(color);
	COLOR = vec4(color, sampled.a);
}
