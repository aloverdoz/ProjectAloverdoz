extends RefCounted
# Small patches share one mesh per island and are batched by terrain chunk.
var mesh: ArrayMesh
var material := ShaderMaterial.new()
var rng:=RandomNumberGenerator.new()
var st:=SurfaceTool.new()

func triangle(a:Vector3,b:Vector3,c:Vector3,col:Color,tip:Color) -> void:
	st.set_normal((c-a).cross(b-a).normalized())
	st.set_color(col)
	st.add_vertex(a)
	st.add_vertex(b)
	st.set_color(tip)
	st.add_vertex(c)

func _init() -> void:
	rng.seed=7431
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 22:
		var root:=Vector3(rng.randf_range(-.13,.13),-.015,rng.randf_range(-.11,.11))
		var d:=Vector3.RIGHT.rotated(Vector3.UP,rng.randf()*TAU)
		var side:=d.cross(Vector3.UP)*rng.randf_range(.012,.024)
		var tip:=root+Vector3.UP*rng.randf_range(.105,.32)+d*rng.randf_range(.04,.19)
		var c:=Color(.48,.52,.176,0) if i%4 else Color(.63,.461,.201,0)
		triangle(root-side,root+side,tip,Color(.12,.126,.055,0),c)
	for i in 5:
		var p:=Vector3(.32,0,-.17)+Vector3(rng.randf_range(-.18,.16),0,rng.randf_range(-.15,.22))
		var r:=rng.randf_range(.034,.118)
		for j in 6:
			var a:=Vector3.RIGHT.rotated(Vector3.UP,j*TAU/6.)
			var b:=Vector3.RIGHT.rotated(Vector3.UP,(j+1)*TAU/6.)
			var c:=Color(.34,.30,.248) if i%2 else Color(.216,.204,.186)
			triangle(p+a*r,p+b*r,p+Vector3(-.21,.78,.14)*r,c*.72+Color(0,0,0,.28),c)
	mesh=st.commit()
	material.shader=preload("res://shaders/tuft.gdshader")
	mesh.surface_set_material(0,material)

func batch(node:MultiMeshInstance3D,count:int) -> MultiMesh:
	var detail:=node.get_node_or_null("Tufts") as MultiMeshInstance3D
	if detail==null:
		detail=MultiMeshInstance3D.new()
		detail.name="Tufts"
		detail.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		detail.visibility_range_end=56.
		detail.multimesh=MultiMesh.new()
		detail.multimesh.transform_format=MultiMesh.TRANSFORM_3D
		detail.multimesh.use_custom_data=true
		detail.multimesh.mesh=mesh
		node.add_child(detail)
	detail.multimesh.instance_count=count
	return detail.multimesh

func place(mm:MultiMesh,i:int,c:Vector2i,local:Vector2i,mask:Color) -> void:
	var seed_bits:=hash(c)
	var base:=World.cell_to_world(local)+Vector3.UP*.76
	var xf:=Transform3D(Basis.from_scale(Vector3.ZERO),base)
	if int(round(mask.r*255.)) & 16 == 0:
		var a:=float(seed_bits&1023)*TAU/1024.
		var size:=.65+float((seed_bits>>10)&255)*.0025
		var b:=Basis(Vector3.UP,a).scaled(Vector3.ONE*size)
		xf=Transform3D(b,base+b.x*.28)
	mm.set_instance_transform(i,xf)
	mm.set_instance_custom_data(i,Color(float((seed_bits>>18)&255)/384.,0,0))
