extends Node3D
## A small flock on one mesh. Wing flex and banking use the material clock.
func _ready():
	var tool:=SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-1.,1.]:
		var shoulder:=Vector3(.06*side,.02,0)
		var elbow:=Vector3(.47*side,.19,-.07)
		var tip:=Vector3(.97*side,.10,.27)
		var tail:=Vector3(.40*side,.10,.16)
		for p in [shoulder,elbow,tail,tail,elbow,tip,shoulder,tail,Vector3(0,0,.24),Vector3(0,0,-.32),shoulder,Vector3(0,-.06,.22),Vector3(0,0,-.32),shoulder,Vector3(0,.07,0),Vector3(0,0,.12),Vector3(.13*side,0,.39),Vector3.ZERO]:
			tool.add_vertex(p)
	var m:=MultiMesh.new()
	m.transform_format=MultiMesh.TRANSFORM_3D
	m.mesh=tool.commit()
	m.instance_count=5
	for i in 5:m.set_instance_transform(i,Transform3D(Basis.IDENTITY,Vector3(i*1.63,0,abs(i-2)*1.3)))
	var birds:=MultiMeshInstance3D.new()
	birds.multimesh=m
	birds.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	birds.custom_aabb=AABB(Vector3(-48,-2,-48),Vector3(96,16,96))
	var mat:=ShaderMaterial.new()
	mat.shader=Shader.new()
	mat.shader.code="""
shader_type spatial;
render_mode cull_disabled, unshaded;
varying float shade;
void vertex(){
 float t=TIME*.113+float(INSTANCE_ID)*.026;
 float flap=sin(TIME*6.6+float(INSTANCE_ID)*1.9)*smoothstep(-.4,.4,sin(t*4.));
 shade=smoothstep(.57,.89,abs(VERTEX.x));
 VERTEX.y+=flap*VERTEX.x*VERTEX.x*.38+VERTEX.x*.18;
 VERTEX.x+=27.+sin(t*3.)*4.;
 VERTEX.xz=mat2(vec2(cos(t),-sin(t)),vec2(sin(t),cos(t)))*VERTEX.xz;
 VERTEX.y+=6.3+sin(t*3.+float(INSTANCE_ID))*.9;
}
void fragment(){ALBEDO=mix(vec3(.85,.89,.92),vec3(.07,.12,.19),shade);}
"""
	birds.material_override=mat
	add_child(birds)
