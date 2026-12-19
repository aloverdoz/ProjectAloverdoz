class_name Minimap
extends Control
## Миникарта (в углу экрана) и большая карта (клавиша M).
## Землю рисует шейдер прямо из карт мира, сверху — герой, штаб, здания, гнёзда, монстры и метки.
## Всё настраивается: Данные → «Правила игры» → «Миникарта…».

var game
var big := false          # большая карта: колесо — масштаб, перетаскивание — сдвиг, ЛКМ — метка, ПКМ — убрать
var view_m := 220.0       # сколько метров видно поперёк
var pan := Vector3.ZERO   # сдвиг большой карты от героя
var land: ColorRect
var mat: ShaderMaterial
var _acc := 0.0
var _drag := false
var _moved := 0.0


func setup(p_game, p_big: bool) -> void:
	game = p_game
	big = p_big
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP if big else Control.MOUSE_FILTER_IGNORE
	land = ColorRect.new()
	land.set_anchors_preset(Control.PRESET_FULL_RECT)
	land.mouse_filter = Control.MOUSE_FILTER_IGNORE
	land.show_behind_parent = true   # значки рисуются поверх земли
	mat = ShaderMaterial.new()
	mat.shader = preload("res://shaders/minimap.gdshader")
	land.material = mat
	add_child(land)
	view_m = float(DB.setting("bigmap_range" if big else "minimap_range", 900.0 if big else 220.0))
	if game.world.ocean:
		view_m=clampf(sqrt(game.world.island_cells.size())*5.4,110.,900.) if big else 76.
	_bind_world()


func _bind_world() -> void:
	var w = game.world
	if w == null or w.splat_tex == null:
		return
	mat.set_shader_parameter("splat", w.splat_tex)
	mat.set_shader_parameter("water", w.water_tex)
	mat.set_shader_parameter("height_map", w.height_tex)
	mat.set_shader_parameter("ore_map", w.ore_tex)
	mat.set_shader_parameter("occ", w.occ_tex)
	mat.set_shader_parameter("world_size", w.W * World.C)
	mat.set_shader_parameter("cell", World.C)
	mat.set_shader_parameter("wrap", w.wrap)
	if w.ground_mat:
		for pair in [["c_grass", "c_grass_a"], ["c_dirt", "c_dirt"], ["c_sand", "c_sand"], ["c_rock", "c_rock"], ["c_snow", "c_snow"]]:
			var v = w.ground_mat.get_shader_parameter(pair[1])
			if v != null:
				mat.set_shader_parameter(pair[0], v)
	set_meta("bound", true)


## Поворот: миникарта крутится вместе с камерой (верх — куда смотрит камера), большая — север сверху.
func _rot() -> float:
	if big or not bool(DB.setting("minimap_rotate", true)):
		return 0.0
	return game.cam_yaw


func _center() -> Vector3:
	var c: Vector3 = game.player.position + (pan if big else Vector3.ZERO)
	return World.wrap_pos(c) if game.world.wrap else c


func _process(delta: float) -> void:
	if not is_visible_in_tree() or game == null or game.player == null:
		return
	if not has_meta("bound"):
		_bind_world()
	var c := _center()
	if game.world.ocean:
		mat.set_shader_parameter("ocean",true)
		if big:_atlas(c)
		else:mat.set_shader_parameter("chart_origin",Vector2(game.world.chart_origin)*World.C)
	mat.set_shader_parameter("center", Vector2(c.x, c.z))
	mat.set_shader_parameter("view_m", view_m)
	mat.set_shader_parameter("rot", _rot())
	mat.set_shader_parameter("aspect", size.y / maxf(1.0, size.x))
	mat.set_shader_parameter("round_mask", not big and bool(DB.setting("minimap_round", true)))
	var fg = game.fog
	var fon: bool = fg != null and fg.on() and fg.tex != null
	mat.set_shader_parameter("fog_on", fon)
	# граница зоны берётся из общих значений шейдеров (zone.gd)
	if fon and mat.get_shader_parameter("fog_tex") != fg.tex:
		mat.set_shader_parameter("fog_tex", fg.tex)
	_acc += delta
	if _acc > 0.05:
		_acc = 0.0
		queue_redraw()


## Точка мира -> точка на карте.
func to_screen(p: Vector3) -> Vector2:
	var d: Vector3 = World.delta(_center(), p)
	var r := _rot()
	var c := cos(r)
	var s := sin(r)
	var u := Vector2(c * d.x - s * d.z, s * d.x + c * d.z) / view_m
	return Vector2((u.x + 0.5) * size.x, u.y * size.x + size.y * 0.5)


## Точка на карте -> точка мира.
func to_world(sp: Vector2) -> Vector3:
	var u := Vector2(sp.x / size.x - 0.5, (sp.y - size.y * 0.5) / size.x)
	var r := _rot()
	var c := cos(r)
	var s := sin(r)
	var d := Vector2(c * u.x + s * u.y, -s * u.x + c * u.y) * view_m
	var p := _center() + Vector3(d.x, 0, d.y)
	return World.wrap_pos(p) if game.world.wrap else p


func _inside(sp: Vector2) -> bool:
	if big or not bool(DB.setting("minimap_round", true)):
		return Rect2(Vector2.ZERO, size).has_point(sp)
	return sp.distance_to(size * 0.5) < size.x * 0.5 - 3.0


# The large chart is independent of the moving terrain window. Blit whole
# neighbouring pages together so the shoreline filter can cross page edges.
var _atlas_bounds := Rect2i()
var _revision := -1
var _layers := {}
var _styles := {}

func _atlas(c:Vector3):
	var w=game.world
	var side:=512 if view_m<700 else 1024
	var focus:=Vector2i(floori(c.x/World.C),floori(c.z/World.C))
	var reuse:=_atlas_bounds.size.x==side and _atlas_bounds.grow(-side*3/8).has_point(focus)
	if reuse and _revision==w.chart_revision:return
	_revision=w.chart_revision
	if not reuse:
		_atlas_bounds=Rect2i(w.island_chunk(focus)*32-Vector2i.ONE*(side/2),Vector2i.ONE*side)
	var area:=Rect2i(0,0,32,32)
	var water:=Image.create(side,side,false,Image.FORMAT_R8)
	water.fill(Color.WHITE)
	var trees:=Image.create(side,side,false,Image.FORMAT_R8)
	var ore:=Image.create(side,side,false,Image.FORMAT_RGBA8)
	for key in w.chart_pages:
		var pos:Vector2i=key*32
		if not _atlas_bounds.has_point(pos):continue
		var page=w.chart_pages[key]
		var at:=pos-_atlas_bounds.position
		water.blit_rect(page.water,area,at)
		trees.blit_rect(page.occupied,area,at)
		ore.blit_rect(page.ore,area,at)
	var images:={"water":water,"occ":trees,"ore_map":ore}
	for id in images:
		if _layers.has(id) and _layers[id].get_width()==side:
			_layers[id].update(images[id])
		else:
			_layers[id]=ImageTexture.create_from_image(images[id])
			mat.set_shader_parameter(id,_layers[id])
	mat.set_shader_parameter("chart_origin",Vector2(_atlas_bounds.position)*World.C)
	mat.set_shader_parameter("world_size",float(side)*World.C)

func _badge(col:Color)->StyleBoxFlat:
	if not _styles.has(col):
		var style:=StyleBoxFlat.new()
		style.bg_color=col.darkened(.62)
		style.border_color=col.lightened(.16)
		style.set_border_width_all(1)
		style.set_corner_radius_all(4)
		style.anti_aliasing=true
		_styles[col]=style
	return _styles[col]

var _layout:=Vector2i(-1,-1)
var _records: Dictionary={}

# Store links once per edit, independent of map zoom and camera angle.
func _rebuild_links():
	_records.clear()
	var grid:Dictionary=game.factory.grid
	for b in game.factory.all:
		if b.dead or b.beh=="foundation":continue
		var mask:=0
		var linked:=false
		if b.beh in ["belt","merger","splitter","junction","pipe"] or b.type in ["smart_merger","smart_splitter","mole_junction"]:
			for i in 4:
				var other=grid.get(World.wc(b.cell+Factory.DIRS[i]))
				if other==null:continue
				if b.beh=="pipe":
					if other.beh!="pipe":continue
				elif other.beh=="pipe":continue
				elif b.beh=="belt" and other.beh=="belt" and b.next!=other and other.next!=b:continue
				linked=true
				if i>=2 and other.beh in ["belt","merger","splitter","junction","pipe"]:continue
				mask|=1<<i
		var mid:Vector3=b.center()
		var key:=Vector2i(floori(mid.x/32.),floori(mid.z/32.))
		if not _records.has(key):_records[key]=[]
		_records[key].append([b,mid,mask,linked])

func _factory(px:float):
	var scale:=World.C*px
	var axes:Vector2=Vector2.RIGHT.rotated(_rot())*scale
	var paths:=PackedVector2Array()
	var pipes:=PackedVector2Array()
	var sites:=[]
	var center:=_center()
	var start:=size*.5
	var rect:=Rect2(Vector2.ZERO,size)
	var circle:=not big and bool(DB.setting("minimap_round",true))
	var radius:=size.x*.5-maxf(5.,scale+2.)
	var version:=Vector2i(game.factory.rev,game.factory.chart_turns)
	if version!=_layout:
		_layout=version
		_rebuild_links()
	var down:=Vector2(-axes.y,axes.x)
	var steps:=[axes,down,-axes,-down]
	# Reject whole 16-cell groups using the visible map's bounding circle.
	var reach:=view_m*(.5 if circle else size.length()/(2.*maxf(1.,size.x)))+25.
	for key in _records:
		var offset:=World.delta(center,Vector3(key.x*32.+16.,center.y,key.y*32.+16.))
		if offset.length_squared()>reach*reach:continue
		for entry in _records[key]:
			var b=entry[0]
			var d:=World.delta(center,entry[1])
			var sp:=start+(d.x*axes+d.z*down)/World.C
			if not rect.has_point(sp) or (circle and sp.distance_to(start)>radius):continue
			if entry[2]:
				var segments:=pipes if b.beh=="pipe" else paths
				for i in 4:
					if entry[2]&(1<<i):
						segments.append(sp)
						segments.append(sp+steps[i])
			if not entry[3] or (scale>10 and b.beh not in ["pipe","belt"]):
				sites.append([b,sp])
	for index in 2:
		var lines:=pipes if index else paths
		if lines.is_empty():continue
		var width:=clampf(scale*.38,1.1,5.)
		draw_multiline(lines,Color("#162938"),width+1.6,true)
		draw_multiline(lines,Color("#70ddf2") if index else Color("#aec4cd"),width,true)
	for rec in sites:
		var b=rec[0]
		var sp:Vector2=rec[1]
		var category:String=DB.building(b.type).get("category","")
		var col:=DB.color(DB.data.categories.get(category,{}).get("color","#9ab9cb"))
		var extent:=maxf(2.4,b.size*scale*.9)
		if extent<10. or not big:
			var dot:=clampf(extent*.42,1.1,5.0)
			draw_circle(sp,dot+.7,Color("#112438"),true,-1,true)
			draw_circle(sp,dot,col,true,-1,true)
		else:
			var box:=Rect2(sp-Vector2.ONE*extent*.5,Vector2.ONE*extent)
			draw_style_box(_badge(col),box)
			var key:String="building:"+b.type
			var icon=Icons.get_icon(key) if extent>=18 or (extent>=14 and b.size>1) else null
			if icon and Icons.busy!=key and key not in Icons.queue:draw_texture_rect(icon,box.grow(-1),false)
			else:draw_circle(sp,extent*.23,col,true,-1,true)


func _draw() -> void:
	if game == null or game.factory == null:
		return
	var px := size.x / view_m    # пикселей на метр
	if big and game.world.ocean and view_m>1200.:
		var footprint: float = World.ISLAND_CHUNK*World.C*px
		for key in game.world.chart_tiles:
			if _atlas_bounds.has_point(key*32):continue
			var at := to_screen(World.cell_to_world(key*game.world.ISLAND_CHUNK)-Vector3(World.C/2.,0,World.C/2.))
			if not Rect2(Vector2.ZERO,size).grow(footprint*1.5).has_point(at): continue
			draw_set_transform(at,_rot(),Vector2.ONE*px*World.C)
			draw_texture(game.world.chart_tiles[key],Vector2.ZERO)
		draw_set_transform(Vector2.ZERO,0.,Vector2.ONE)
	_factory(px)
	if game.island!=null and game.brood!=null:
		for r in game.brood.sea.targets():
			var alert:=_clamp_edge(to_screen(World.cell_to_world(Vector2i(r[0],r[1]))))
			draw_circle(alert,8,Color("#351320"))
			draw_arc(alert,7,0,TAU,20,Color("#ff594f"),2,true)
			draw_line(alert+Vector2.UP*4,alert+Vector2.DOWN,Color.WHITE,2)
			draw_circle(alert+Vector2.DOWN*4,1.3,Color.WHITE)
		for ship in (game.brood.ships if game.brood.active() else []):
			draw_arc(_clamp_edge(to_screen(World.cell_to_world(ship.c))),5,0,TAU,16,Color.GOLD,2,true)
	# штаб
	if game.factory.hq:
		var hp := to_screen(game.factory.hq.center())
		if _inside(hp) or big:
			hp = _clamp_edge(hp)
			draw_circle(hp,8.,Color("#112438"),true,-1,true)
			draw_arc(hp,7.,0,TAU,32,UI.ACCENT,1.5,true)
			draw_polyline(PackedVector2Array([hp+Vector2(-4,1),hp+Vector2(0,-3),hp+Vector2(4,1)]),UI.ACCENT,2.,true)
			draw_rect(Rect2(hp+Vector2(-2,0),Vector2(4,4)),UI.ACCENT)
	# гнёзда
	for n in game.world.nests:
		if not n.alive or (game.fog and not game.fog.explored(n.pos)):
			continue
		var np := to_screen(n.pos)
		if _inside(np):
			draw_circle(np, maxf(4.0, 6.0 * px), Color(0.7, 0.15, 0.85))
			draw_arc(np, maxf(5.0, 7.0 * px), 0, TAU, 16, Color(0, 0, 0, 0.7), 1.5)
	# подземелья (открытые туманом): оранжевые — не пройдены, серые — пройдены
	if game.dungeons:
		for d in game.dungeons.list:
			var dw: Vector3 = World.cell_to_world(d.cell)
			if game.fog and not game.fog.explored(dw):
				continue
			var dp := to_screen(dw)
			if _inside(dp) or big:
				dp = _clamp_edge(dp)
				draw_rect(Rect2(dp - Vector2(6, 6), Vector2(12, 12)), Color(0, 0, 0, 0.8))
				draw_rect(Rect2(dp - Vector2(4.5, 4.5), Vector2(9, 9)), Color(0.55, 0.55, 0.55) if d.done else Color(1.0, 0.55, 0.15))
				if big:
					draw_string(get_theme_font("font", "Label"), dp + Vector2(9, 5), "Подземелье" + (" (пройдено)" if d.done else ""), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)
	# монстры рядом с героем
	if bool(DB.setting("minimap_enemies", true)):
		var vr: float = game.view_range()
		for e in game.enemies.list:
			if not e.alive or World.dist(e.pos, game.player.position) > vr:
				continue
			if (game.fog and not game.fog.explored(e.pos)) or (game.zone and not game.zone.inside(e.pos)):
				continue
			var ep := to_screen(e.pos)
			if _inside(ep):
				# 1.7: мирные (торговцы, путники) — зелёные, враги — красные
				draw_circle(ep, 3.0, Color(0.3, 0.95, 0.4) if e.peaceful else Color(1, 0.25, 0.2))
	# сундуки на месте гибели
	for g in game.graves:
		var gp := _clamp_edge(to_screen(g.pos))
		draw_rect(Rect2(gp - Vector2(4, 4), Vector2(8, 8)), Color(1, 0.3, 0.3))
	# метки игрока
	for m in game.marks:
		var mp := _clamp_edge(to_screen(Vector3(m.x, 0, m.z)))
		var mc := DB.color(m.get("color", "#ffd040"))
		var pts := PackedVector2Array([mp + Vector2(0, -7), mp + Vector2(6, 0), mp + Vector2(0, 7), mp + Vector2(-6, 0)])
		draw_colored_polygon(pts, mc)
		draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0, 0, 0, 0.8), 1.5)
		if big and str(m.get("name", "")) != "":
			draw_string(get_theme_font("font", "Label"), mp + Vector2(9, 5), str(m.name), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
	# герой: стрелка по направлению взгляда
	var pp := to_screen(game.player.position)
	var a: float = game.player.hips.rotation.y
	var fwd := Vector3(cos(a), 0, -sin(a))
	var tip := to_screen(game.player.position + fwd * view_m * 0.04) - pp
	var dir := tip.normalized() if tip.length() > 0.01 else Vector2.UP
	var side := Vector2(-dir.y, dir.x)
	var arrow := PackedVector2Array([pp + dir * 9.0, pp - dir * 6.0 + side * 6.0, pp - dir * 3.0, pp - dir * 6.0 - side * 6.0])
	draw_colored_polygon(arrow, Color.WHITE)
	draw_polyline(arrow + PackedVector2Array([arrow[0]]), Color(0, 0, 0, 0.9), 1.5,true)
	# север
	var north := Vector2.UP.rotated(_rot())
	var np2 := size * 0.5 + north.normalized() * (size.x * 0.5 - 12.0)
	if not big:
		draw_circle(np2, 9.0, Color(0.08, 0.09, 0.11))
		draw_string(get_theme_font("font", "Label"), np2 + Vector2(-5, 5), "С", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 0.45, 0.4))
	else:
		draw_string(get_theme_font("font", "Label"), Vector2(size.x - 30, 24), "С ↑", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 0.45, 0.4))
		draw_rect(Rect2(0,size.y-30,size.x,30),Color(.025,.075,.11,.87))
		draw_string(get_theme_font("font", "Label"), Vector2(10, size.y - 10), "%d м поперёк · колесо — масштаб · тянуть — сдвиг · ЛКМ — метка · ПКМ — убрать метку · пробел — к герою" % int(view_m),
			HORIZONTAL_ALIGNMENT_LEFT, size.x-20, 13, Color(1, 1, 1, 0.93))


## Важные значки (штаб, метки) у края карты, если они дальше видимого.
func _clamp_edge(p: Vector2) -> Vector2:
	var c := size * 0.5
	var d := p - c
	var lim := size.x * 0.5 - 8.0
	if big:
		return Vector2(clampf(p.x, 8.0, size.x - 8.0), clampf(p.y, 8.0, size.y - 8.0))
	if bool(DB.setting("minimap_round", true)):
		return c + d.limit_length(lim)
	return Vector2(clampf(p.x, 8.0, size.x - 8.0), clampf(p.y, 8.0, size.y - 8.0))


func _gui_input(ev: InputEvent) -> void:
	if not big:
		return
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			view_m = maxf(34.0, view_m * 0.85)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			view_m = minf(12000.,view_m*1.18) if game.world.ocean else minf(game.world.W * World.C * 1.2, view_m * 1.18)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_drag = true
				_moved = 0.0
			else:
				_drag = false
				if _moved < 6.0:
					add_mark(to_world(mb.position))
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			remove_mark_near(mb.position)
		accept_event()
	elif ev is InputEventMouseMotion and _drag:
		var mm := ev as InputEventMouseMotion
		_moved += mm.relative.length()
		pan -= Vector3(mm.relative.x, 0, mm.relative.y) * view_m / size.x
		accept_event()
	elif ev is InputEventKey and ev.pressed and (ev as InputEventKey).keycode == KEY_SPACE:
		pan = Vector3.ZERO
		accept_event()


func add_mark(p: Vector3) -> void:
	var cols := ["#ffd040", "#40c8ff", "#ff6a5a", "#7dff6a", "#d07dff"]
	game.marks.append({"x": snappedf(p.x, 0.1), "z": snappedf(p.z, 0.1), "name": "Метка %d" % (game.marks.size() + 1), "color": cols[game.marks.size() % cols.size()]})
	game.sfx.play_ui("click")
	queue_redraw()


func remove_mark_near(sp: Vector2) -> void:
	for i in range(game.marks.size() - 1, -1, -1):
		var m: Dictionary = game.marks[i]
		if to_screen(Vector3(m.x, 0, m.z)).distance_to(sp) < 12.0:
			game.marks.remove_at(i)
			game.sfx.play_ui("click")
			queue_redraw()
			return
