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
	METALLIC = .55;
	SPECULAR = .42;
	ROUGHNESS = .37;
	EMISSION = COLOR.rgb * (.085 + COLOR.a * .77) * visibility;
}
