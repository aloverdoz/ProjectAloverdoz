shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/fov.gdshaderinc"
varying vec3 world;
void vertex(){
	world = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
}
void fragment(){
	float visibility = mix(.13,1.,fov_vis(world));
	ALBEDO = COLOR.rgb * visibility;
	METALLIC = .22;
	SPECULAR = .16;
	ROUGHNESS = .42;
	EMISSION = COLOR.rgb * COLOR.a * .86 * visibility;
}
