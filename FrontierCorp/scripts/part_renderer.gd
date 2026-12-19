class_name PartRenderer
extends Node3D
## Рисует тысячи одинаковых объектов одним вызовом (MultiMesh).
## Каждый «объект» состоит из нескольких деталей; у каждой детали свой MultiMesh.
## Это главный приём против лагов на больших заводах.

const STRIDE := 20  # 12 (Transform3D) + 4 (цвет) + 4 (custom)

var parts: Array = []          # [{mm, local, color, tint, role}]
var model_id := ""
var roles := {}
var transport_lod := false
var detailed: Array = []
var lod_wait := 0.0
static var lod_frame:=-1
static var changes:=0

func _allow_swap()->bool:
	var frame:=Engine.get_process_frames()
	if frame!=lod_frame:
		lod_frame=frame
		changes=0
	if changes>=12:
		lod_wait=.018+.006*float(get_instance_id()%5)
		return false
	changes+=1
	return true

var distance_level := 0
var owners: Array = []         # объект по индексу
var index_of: Dictionary = {}  # объект -> индекс
var capacity := 0
var base_xf: Array = []        # базовая матрица объекта
var tint: Array = []           # 0..1 (урон)
## 21: разбивка по участкам карты (метры; 0 — одним куском). Каждый участок — свой MultiMesh: камера
## и тени рисуют только участки в кадре, а не весь завод целиком (на больших картах — главный выигрыш).
var chunk := 0.0
var _defs: Array = []          # детали для новых участков
var _subs := {}                # Vector2i -> PartRenderer
var _owner_sub := {}           # объект -> PartRenderer участка
var _shadows_on := true


func _ready() -> void:
	set_process((transport_lod or not detailed.is_empty()) and not owners.is_empty())


func _process(delta: float) -> void:
	lod_wait -= delta
	if lod_wait > 0:
		return
	lod_wait = .42 + float(get_instance_id() % 11) * .019
	var camera := get_viewport().get_camera_3d()
	if camera == null or (not transport_lod and detailed.is_empty()):
		return
	var reference: Dictionary = parts.back() if transport_lod else detailed.front()
	var bounds: AABB = reference.mm.get_aabb()
	var eye := to_local(camera.global_position)
	var distance := eye.distance_to(eye.clamp(bounds.position,bounds.end))
	var px: float = get_viewport().mesh_lod_threshold
	if px <= 0:
		distance = 0.0
	var multiplier := clampf(2.0 / maxf(px, .25), .46, 2.5)
	if transport_lod:
		lod_wait = .15 + float(get_instance_id() % 7) * .013
		var radius:=30. if model_id in ["merger","splitter","smart_merger","smart_splitter","mole_junction"] else 76.
		var far_view := distance > radius * (1. if distance_level==0 else .87) * multiplier
		if int(far_view) != distance_level and _allow_swap():
			distance_level = int(far_view)
			for p in parts:
				p.mmi.visible = (p.role == "logistics_far") == far_view
		return
	var middle := 22.0 * multiplier
	var far_distance := 62.0 * multiplier
	var hysteresis := 1.10 if distance_level == 0 else .90
	var tier := 0 if distance < middle*hysteresis else (2 if distance > far_distance*(.9 if distance_level == 2 else 1.1) else 1)
	if tier == distance_level or not _allow_swap():
		return
	distance_level = tier
	for info in detailed:
		info.mm.mesh = info.original if tier == 0 else (info.middle if tier == 1 else info.far_mesh)


func add_part(mesh: Mesh, mat: Material, local: Transform3D, color: Color, shadows := true, tintable := true, role := "") -> int:
	_defs.append([mesh, mat, local, color, shadows, tintable, role])
	for k in _subs:
		_subs[k].add_part(mesh, mat, local, color, shadows, tintable, role)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	if mesh is ArrayMesh and mesh.has_meta("colony_lods") and mesh.get_surface_count() == 1 and mesh.surface_get_array_index_len(0) > 10500:
		detailed.append({"original":mesh, "mm":mm})
	mm.instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	if role == "logistics_far":
		mmi.visible = false
		transport_lod = true
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	if not roles.has(role):
		roles[role] = []
	roles[role].append(parts.size())
	parts.append({"mm": mm, "local": local, "color": color, "mmi": mmi, "tint": tintable, "role": role})
	return parts.size() - 1


# A single vertex-coloured mesh per distant chunk. Keep the original direction
# arrows and local axes. Edited/replaced models retain their own geometry.
static func _box(st: SurfaceTool, size: Vector3, pos: Vector3, color: Color) -> void:
	var box := BoxMesh.new()
	box.size = size
	_append_shape(st,box,Transform3D(Basis.IDENTITY,pos),color)


static func _append_shape(st: SurfaceTool, shape: Mesh, xf: Transform3D, color: Color) -> void:
	var a := shape.surface_get_arrays(0)
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	st.set_color(color)
	for i in indices:
		st.set_normal((xf.basis * n[i]).normalized())
		st.add_vertex(xf * v[i])


# Low-cost silhouettes for the overview only. Never replace a custom model.
func add_factory_lod() -> bool:
	if model_id not in ["pole","pole_mk2","turret","cannon_turret","smelter_mk2","coal_generator","miner_mk2","assembler"]:return false
	var source:=ModelLib.parts_of(model_id,false)
	if source.is_empty() or not source[0][0].resource_path.begins_with("res://models20/"):return false
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dark:=Color("#273344")
	var light:=Color("#a8b8c5")
	var gold:=Color("#ffb644")
	var cyan:=Color("#54e0ef")
	var red:=Color("#a4492b")
	var w:=float(DB.building(model_id).get("size",1))*1.76
	_box(st,Vector3(w,.25,w),Vector3(0,.14,0),dark)
	if model_id.begins_with("pole"):
		_box(st,Vector3(.92,.56,.92),Vector3(0,.5,0),light)
		for x in [-.29,.29]:
			_box(st,Vector3(.14,3.8,.24),Vector3(x,2.,0),red)
		for y in [2.4,3.6]:
			_box(st,Vector3(1.9,.18,.32),Vector3(0,y,0),dark)
			for x in [-.78,.78]:_box(st,Vector3(.22,.35,.22),Vector3(x,y+.2,0),cyan)
	elif model_id.ends_with("turret"):
		_box(st,Vector3(1.34,.83,1.34),Vector3(0,.66,0),light)
		_box(st,Vector3(1.06,.23,1.06),Vector3(0,1.15,0),dark)
		_box(st,Vector3(.97,.08,.23),Vector3(0,1.29,.3),gold)
	elif model_id=="smelter_mk2" or model_id=="coal_generator":
		for x in [-.25,.25]:
			var tube:=CylinderMesh.new()
			tube.radial_segments=10
			tube.rings=0
			for r in [[w*.219,2.1,1.25,red],[w*.23,.24,2.22,dark],[w*.15,.62,2.6,light],[w*.09,1.25,3.4,dark],[w*.11,.21,4.,red]]:
				tube.top_radius=r[0];tube.bottom_radius=r[0];tube.height=r[1]
				_append_shape(st,tube,Transform3D(Basis.IDENTITY,Vector3(x*w,r[2],0)),r[3])
			_box(st,Vector3(w*.23,.48,.19),Vector3(x*w,.82,-w*.22),gold)
	else:
		_box(st,Vector3(w*.92,1.4,w*.78),Vector3(0,.94,0),light)
		_box(st,Vector3(w*.69,.92,w*.61),Vector3(0,1.97,0),dark)
		_box(st,Vector3(w*.59,.25,w*.63),Vector3(0,2.42,0),gold)
		for x in [-.32,.32]:
			_box(st,Vector3(.28,2.8,.35),Vector3(w*x,1.53,w*.26),light)
			_box(st,Vector3(.24,.26,.18),Vector3(w*x,1.2,-w*.4),cyan)
	st.index()
	var mat:=StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo=true
	mat.vertex_color_is_srgb=true
	add_part(st.commit(),mat,Transform3D.IDENTITY,Color.WHITE,false,false,"logistics_far")
	return true

func add_transport_lod() -> void:
	if add_factory_lod():return
	# The overview uses selected structural parts and direction marks in one draw.
	var model := ModelLib.model(model_id)
	var overview := SurfaceTool.new()
	var started := false
	for part in model.get("parts", []):
		if not part.get("overview", false): continue
		if not started:
			overview.begin(Mesh.PRIMITIVE_TRIANGLES)
			started = true
		var simple: Dictionary = part.duplicate()
		if simple.has("seg"): simple.seg = mini(8, simple.seg)
		_append_shape(overview, ModelLib.part_mesh(simple), ModelLib.part_xform(simple).scaled(Vector3.ONE * float(model.get("scale",1.0))), DB.color(simple.color))
	if started:
		overview.index()
		var surface := StandardMaterial3D.new()
		surface.vertex_color_use_as_albedo = true
		surface.vertex_color_is_srgb = true
		add_part(overview.commit(),surface,Transform3D.IDENTITY,Color.WHITE,false,false,"logistics_far")
		return
	if model_id not in ["merger","splitter","smart_merger","smart_splitter","mole_junction"]:
		return
	var src := ModelLib.parts_of(model_id,false)
	if src.size() < 5: return
	for p in src:
		if not p[0].resource_path.begins_with("res://models20/"+model_id+"/"): return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steel := Color("555766")
	var base := Color("252635")
	_box(st,Vector3(1.88,.27,1.88),Vector3(0,.15,0),base)
	if model_id == "mole_junction":
		_box(st,Vector3(1.84,.49,1.72),Vector3(0,.51,0),steel)
		_box(st,Vector3(1.9,.45,1.27),Vector3(0,.72,0),Color("354683"))
		for x in [-.67,.67]:
			_box(st,Vector3(.16,.18,1.45),Vector3(x,.91,0),base)
	else:
		var splitter := model_id.ends_with("splitter")
		var accent := Color("ffcf45") if splitter else Color("69ddff")
		_box(st,Vector3(1.82,.64,1.82),Vector3(0,.60,0),Color("263570") if splitter else Color("514334"))
		_box(st,Vector3(1.36,.1,1.36),Vector3(0,.88,0),base)
		for i in 4:
			_append_shape(st,src[i][0],src[i][2],accent)
		for x in [-.79,.79]:
			for z in [-.79,.79]:
				_box(st,Vector3(.16,.19,.16),Vector3(x,.91,z),accent)
		var rotor := CylinderMesh.new()
		rotor.top_radius = .33
		rotor.bottom_radius = .38
		rotor.height = .15
		rotor.radial_segments = 8
		rotor.rings = 0
		_append_shape(st,rotor,Transform3D(Basis.IDENTITY,Vector3(0,1,0)),steel)
		_box(st,Vector3(.62,.08,.13),Vector3(0,1.12,0),Color.WHITE)
		if model_id.begins_with("smart"):
			_box(st,Vector3(.25,.32,.25),Vector3(0,1.23,0),accent)
	st.index()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	add_part(st.commit(),mat,Transform3D.IDENTITY,Color.WHITE,false,false,"logistics_far")


func _grow() -> void:
	var newcap: int = max(16, capacity * 2)
	for p in parts:
		var mm: MultiMesh = p.mm
		var vis := mm.visible_instance_count
		var old := mm.buffer if capacity > 0 else PackedFloat32Array()
		mm.instance_count = newcap
		var buf := old.duplicate()
		buf.resize(newcap * STRIDE)
		mm.buffer = buf
		mm.visible_instance_count = vis if capacity > 0 else 0
	capacity = newcap


func _sub_at(p: Vector3) -> PartRenderer:
	var k := Vector2i(floori(p.x / chunk), floori(p.z / chunk))
	var r: PartRenderer = _subs.get(k)
	if r == null:
		r = PartRenderer.new()
		r.model_id = model_id
		r.name = "c%d_%d" % [k.x, k.y]
		for i in _defs.size():
			var d: Array = _defs[i]
			r.add_part(d[0], d[1], d[2], d[3], d[4], d[5], d[6])
			r.parts[i].mmi.visibility_range_end = parts[i].mmi.visibility_range_end
			r.parts[i].mmi.visibility_range_end_margin = parts[i].mmi.visibility_range_end_margin
		if not _shadows_on:
			r.set_shadows(false)
		add_child(r)
		_subs[k] = r
	return r


func add(owner, xf: Transform3D, active := 0.0, phase := -1.0) -> void:
	if chunk > 0.0:
		if _owner_sub.has(owner):
			remove(owner)
		var sr := _sub_at(xf.origin)
		_owner_sub[owner] = sr
		sr.add(owner, xf, active, phase)
		return
	if owners.size() >= capacity:
		_grow()
	var i := owners.size()
	owners.append(owner)
	if owners.size() == 1 and (transport_lod or not detailed.is_empty()):
		lod_wait=.011*float(get_instance_id()%15)
		for info in detailed:
			if not info.has("middle"):
				info.middle = DistanceMesh.variant(info.original,false)
				info.far_mesh = DistanceMesh.variant(info.original,true)
		set_process(true)
	base_xf.append(xf)
	tint.append(0.0)
	index_of[owner] = i
	if phase < 0.0:
		phase = randf()
	for p in parts:
		var mm: MultiMesh = p.mm
		mm.set_instance_transform(i, xf * p.local)
		mm.set_instance_color(i, p.color)
		mm.set_instance_custom_data(i, Color(active, phase, 0, 0))
		mm.visible_instance_count = owners.size()


func has(owner) -> bool:
	if chunk > 0.0:
		return _owner_sub.has(owner)
	return index_of.has(owner)


func remove(owner) -> void:
	if chunk > 0.0:
		var sr = _owner_sub.get(owner)
		if sr != null:
			sr.remove(owner)
			_owner_sub.erase(owner)
		return
	if not index_of.has(owner):
		return
	var i: int = index_of[owner]
	var last := owners.size() - 1
	if i != last:
		var other = owners[last]
		owners[i] = other
		base_xf[i] = base_xf[last]
		tint[i] = tint[last]
		index_of[other] = i
		for p in parts:
			var mm: MultiMesh = p.mm
			mm.set_instance_transform(i, mm.get_instance_transform(last))
			mm.set_instance_color(i, mm.get_instance_color(last))
			mm.set_instance_custom_data(i, mm.get_instance_custom_data(last))
	owners.pop_back()
	if owners.is_empty():
		set_process(false)
	base_xf.pop_back()
	tint.pop_back()
	index_of.erase(owner)
	for p in parts:
		p.mm.visible_instance_count = owners.size()


func set_xform(owner, xf: Transform3D) -> void:
	if chunk > 0.0:
		var sr = _owner_sub.get(owner)
		if sr == null:
			return
		if sr != _sub_at(xf.origin):
			# переехал на другой участок (вагонетка, лифт): переносим с цветом и анимацией
			var i0: int = sr.index_of[owner]
			var cd: Color = sr.parts[0].mm.get_instance_custom_data(i0) if not sr.parts.is_empty() else Color()
			var t0: float = sr.tint[i0]
			remove(owner)
			add(owner, xf, cd.r, cd.g)
			if t0 > 0.0:
				set_tint(owner, t0)
			return
		sr.set_xform(owner, xf)
		return
	var i: int = index_of.get(owner, -1)
	if i < 0:
		return
	base_xf[i] = xf
	for p in parts:
		p.mm.set_instance_transform(i, xf * p.local)


## Поворот отдельной детали (например, башни турели) относительно объекта.
func set_part_xform(owner, part: int, local: Transform3D) -> void:
	if chunk > 0.0:
		var sr = _owner_sub.get(owner)
		if sr != null:
			sr.set_part_xform(owner, part, local)
		return
	var i: int = index_of.get(owner, -1)
	if i < 0:
		return
	parts[part].mm.set_instance_transform(i, base_xf[i] * local)


func set_active(owner, active: float) -> void:
	if chunk > 0.0:
		var sr = _owner_sub.get(owner)
		if sr != null:
			sr.set_active(owner, active)
		return
	var i: int = index_of.get(owner, -1)
	if i < 0:
		return
	for p in parts:
		var c: Color = p.mm.get_instance_custom_data(i)
		c.r = active
		p.mm.set_instance_custom_data(i, c)


## Подкрашивает объект: 0 = норма, 1 = почти разрушен. flash > 0 = вспышка при попадании.
func set_tint(owner, dmg: float, flash := 0.0) -> void:
	if chunk > 0.0:
		var sr = _owner_sub.get(owner)
		if sr != null:
			sr.set_tint(owner, dmg, flash)
		return
	var i: int = index_of.get(owner, -1)
	if i < 0:
		return
	tint[i] = dmg
	for p in parts:
		if not p.tint:
			continue
		var c: Color = p.color
		c = c.lerp(Color(0.25, 0.05, 0.03), clamp(dmg, 0.0, 1.0) * 0.6)
		if flash > 0.0:
			c = c.lerp(Color(1.25, 1.1, 1.05), flash * 0.6)
		p.mm.set_instance_color(i, c)


func set_part_color(owner, part: int, c: Color) -> void:
	if chunk > 0.0:
		var sr = _owner_sub.get(owner)
		if sr != null:
			sr.set_part_color(owner, part, c)
		return
	var i: int = index_of.get(owner, -1)
	if i >= 0:
		parts[part].mm.set_instance_color(i, c)


func set_part_custom(owner, part: int, c: Color) -> void:
	if chunk > 0.0:
		var sr = _owner_sub.get(owner)
		if sr != null:
			sr.set_part_custom(owner, part, c)
		return
	var i: int = index_of.get(owner, -1)
	if i >= 0:
		parts[part].mm.set_instance_custom_data(i, c)


func parts_with_role(role: String) -> Array:
	return roles.get(role, [])


func set_shadows(on: bool) -> void:
	_shadows_on = on
	for k in _subs:
		_subs[k].set_shadows(on)
	for p in parts:
		p.mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func count() -> int:
	if chunk > 0.0:
		return _owner_sub.size()
	return owners.size()
