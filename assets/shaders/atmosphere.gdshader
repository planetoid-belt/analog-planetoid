shader_type spatial;
render_mode unshaded;

void vertex() {
	// Called for every vertex the material is visible on.
}

void fragment() {
	float depth = dot(-VERTEX, NORMAL) / length(VERTEX);
	float density = depth * depth / 4.0;
	ALPHA = density;
	ALBEDO = vec3(0.2, 0.6, 1.0);
}

//void light() {
//	// Called for every pixel for every light affecting the material.
//	// Uncomment to replace the default light processing function with this one.
//}
