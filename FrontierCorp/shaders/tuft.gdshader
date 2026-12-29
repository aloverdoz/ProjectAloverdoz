shader_type spatial;
render_mode cull_disabled;
uniform float cover = .57;
varying vec3 tint;
void vertex(){
	vec3 p = MODEL_MATRIX[3].xyz;
	float fade = 1.-smoothstep(27.,52.,distance(p,CAMERA_POSITION_WORLD));
	float blade = 1.-COLOR.a;
	float enabled = step(INSTANCE_CUSTOM.r,cover);
	float wind = .032*sin(1.7*TIME + p.x*.74 + p.z*.38);
	VERTEX.x += wind*blade*max(0.,VERTEX.y)*4.;
	VERTEX *= fade*mix(1.,enabled,blade);
	tint=COLOR.rgb;
}
void fragment(){
	ALBEDO=tint;
	EMISSION=tint*.40;
	ROUGHNESS=.95;
	if (!FRONT_FACING) NORMAL=-NORMAL;
}
