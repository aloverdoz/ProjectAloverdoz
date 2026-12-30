extends RefCounted

const DRIFT_GOODS = preload("res://scripts/ocean_fishing.gd").GOODS
const OFFERINGS := ["iron_ingot", "gear", "iron_plate", "copper_ingot", "wire", "concrete", "reinforced_plate", "steel", "steel_beam", "circuit"]
const DEFAULT_ROWS := [
	{"stone": 25},
	{"iron_ingot": 25, "stone": 25},
	{"gear": 25, "iron_plate": 25, "stone": 25, "copper_ingot": 25},
	{"steel": 25, "wire": 125, "plank": 63, "stone": 25, "iron_rod": 25},
	{"stone": 38, "steel_beam": 30, "reinforced_plate": 38, "wire": 125, "plank": 50},
	{"stone": 50, "simple_frame": 38, "steel_beam": 50, "cable": 75, "bearing": 40},
	{"stone": 63, "rotor": 40, "stator": 40, "reinforced_plate": 75, "cable": 100},
	{"stone": 75, "motor": 50, "circuit": 63, "heavy_frame": 25, "steel_beam": 100}
]
# Each rule has a display name, default, minimum, maximum and step.
const SPECS := {
	"cache_seconds": ["Восстановление месторождения, сек.", 0.3, 0.2, 600, 0.1],
	"cache_credit_chance": ["Шанс найти 5 кредитов, %", 12.5, 0, 100, 0.1],
	"cache_min": ["Добыча за сбор, минимум", 1, 1, 100, 1],
	"cache_max": ["Добыча за сбор, максимум", 1, 1, 100, 1],
	"cargo_interval": ["Период доставки грузов, сек.", 300, 1, 7200, 1],
	"cargo_min": ["Контейнеров в партии, минимум", 2, 1, 40, 1],
	"cargo_max": ["Контейнеров в партии, максимум", 5, 1, 40, 1],
	"loot_min": ["Видов в контейнере, минимум", 1, 1, 9, 1],
	"loot_max": ["Видов в контейнере, максимум", 3, 1, 9, 1],
	"stack_min": ["Единиц в стопке, минимум", 1, 1, 100, 1],
	"stack_max": ["Единиц в стопке, максимум", 3, 1, 100, 1],
	"quest_period": ["Между следующими поставками, дней", 10, 1, 365, 1],
	"tv_seconds": ["Длительность сообщения ЦУ, сек.", 11, 2, 300, 1],
	"cover": ["Доля растительного покрова", 0.57, 0, 1, 0.01],
	"apron": ["Каменная отмостка вокруг зданий, м", 0.65, 0, 1.8, 0.05],
	"texture_scale": ["Масштаб рисунка грунта", 1.0, 0.25, 4, 0.05],
	"music_fade": ["Перекрытие композиций, сек.", 5.0, 0.1, 30, 0.1]
}
const CACHE_GOODS := ["stone", "branch", "log", "leaves", "iron_ore", "copper_ore", "fiber", "tree_seed"]
var rules := {}
var cache_site
var cache_ready_at := 0
var cache_retry := 0.
var game
var cargo_enabled := true
var depot_level := 1
var start_span := 10
var prices := {}
var due := 11
var request := {}
var paid := {}
var shore: Array = []
var shore_indices := {}
var fishing
var door: Node3D
var door_time := 0.
var weather_clock := 0.

func _init(g) -> void:
	game = g
	fishing = preload("res://scripts/ocean_fishing.gd").new(g)

func read_state(data: Dictionary) -> void:
	rules = data.get("rules",{}).duplicate(true)
	if rules.has("cache_weights"):
		rules.cache_weights = migrate_cache_weights(rules.cache_weights)
		for id in rules.cache_weights:
			rules.cache_weights[id] = int(rules.cache_weights[id])
	if game.world != null: game.world.ground_rules(rule("cover"),rule("apron"),rule("texture_scale"))
	start_span = int(data.get("start_span",DB.shore_start_size() if data.is_empty() else 5))
	prices = data.get("prices", {}).duplicate(true)
	for n in prices:
		for item in prices[n]:
			prices[n][item] = int(prices[n][item])
	request = data.get("request", {}).duplicate(true)
	paid = data.get("paid", {}).duplicate(true)
	due = int(data.get("due", 11))
	if request.has("tree_seed"):
		request.erase("tree_seed")
		paid.erase("tree_seed")
		if request.is_empty():
			request["stone"] = 1
			paid["stone"] = 1
	cargo_enabled = bool(data.get("cargo_enabled",true))
	depot_level = maxi(1,int(data.get("depot_level",1)))
	if game.factory != null and game.factory.hq != null:
		game.factory.hq.inv.per_item_cap = capacity(depot_level)

func state() -> Dictionary:
	return {"cargo_enabled":cargo_enabled,"depot_level":depot_level,"rules":rules,"start_span":start_span,"prices":prices, "request":request, "paid":paid, "due":due}

func setup(data: Dictionary) -> void:
	read_state(data)
	refresh_coast()
	cache_ready_at = Time.get_ticks_msec()+int(minf(float(data.get("cache_left",0.)),rule("cache_seconds"))*1000.)
	for b in game.factory.all:
		if b.type=="shore_cache": cache_site=b; break
	if not Net.is_client(): ensure_cache()
	if request.is_empty() and not Net.is_client():
		new_request()
	fishing.setup(data.get("drift", []),float(data.get("next_drift",300. if data.has("drift") else 0.)))

func refresh_coast() -> void:
	shore.clear()
	shore_indices.clear()
	for c in game.world.island_cells: update_edge(c)

func update_edge(c: Vector2i) -> void:
	var land: Dictionary = game.world.island_cells
	var exposed: bool = land.has(c) and Factory.DIRS.any(func(d): return not land.has(c+d))
	if exposed and not shore_indices.has(c):
		shore_indices[c] = shore.size()
		shore.append(c)
	elif not exposed and shore_indices.has(c):
		var i: int = shore_indices[c]
		var last: Vector2i = shore.back()
		shore[i] = last
		shore_indices[last] = i
		shore.pop_back()
		shore_indices.erase(c)

func ring(c: Vector2i) -> int:
	var offset: Vector2i = c-game.world.center
	if Net.arch and Net.arch.islands():offset=c-Net.arch.homes.get(Net.arch.owner(c),game.world.center)
	var left := floori(start_span*.5)
	var right := start_span-left-1
	return maxi(1,maxi(maxi(-left-offset.x,offset.x-right),maxi(-left-offset.y,offset.y-right)))

func parcel(c: Vector2i, span := 1) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if span not in [1,2]: return cells
	var connected := false
	for x in span:
		for y in span:
			var tile := c + Vector2i(x,y)
			if not game.world.in_bounds(tile) or game.world.island_cells.has(tile):
				cells.clear()
				return cells
			cells.append(tile)
			if not connected:
				for dir in Factory.DIRS:
					if game.world.island_cells.has(tile + dir):
						connected = true
						break
	if not connected: cells.clear()
	return cells

func parcel_price(c: Vector2i, span: int) -> Dictionary:
	var price := {}
	for x in span:
		for y in span:
			var rate := cost(ring(c + Vector2i(x,y)))
			for id in rate: price[id] = int(price.get(id,0)) + int(rate[id])
	return price

func price_text(cell: Vector2i, span := 1) -> String:
	var price := parcel_price(cell,span)
	var parts := PackedStringArray()
	for k in price: parts.append("%s ×%d" % [Lang.t(DB.item_name(k)),price[k]])
	return "бесплатно" if parts.is_empty() else ", ".join(parts)

func nearest_edge(p: Vector3) -> Vector2i:
	var best := INF
	var cell: Vector2i = game.world.center
	for c in shore:
		var d := World.cell_to_world(c).distance_squared_to(p)
		if d < best:
			best = d
			cell = c
	for dir in Factory.DIRS:
		if not game.world.island_cells.has(cell+dir): return cell+dir
	return cell

func cost(n: int) -> Dictionary:
	if prices.has(str(n)):
		return prices[str(n)]
	return ring_price(n)

static func ring_price(n: int) -> Dictionary:
	var overrides: Dictionary = DB.setting("shore_ring_prices",{})
	if overrides.has(str(n)): return overrides[str(n)]
	var rows: Array = DB.setting("shore_row_costs",DEFAULT_ROWS)
	if rows.is_empty(): rows=DEFAULT_ROWS
	var tier := ceili(maxi(n,1) / 15.0)
	var index:=clampi(tier-1,0,rows.size()-1)
	var result: Dictionary = rows[index].duplicate()
	# Later rows keep the industrial mix, with a gradually increasing surcharge.
	var extra:=maxi(tier-rows.size(),0)
	var factor:=1.+.25*log(1.+extra)/log(2.)
	for id in result: result[id]=ceili(float(result[id])*factor)
	return result


func set_price(n: int, value) -> String:
	if not value is Dictionary or n < 1:
		return "Укажите номер ряда и набор ресурсов"
	var valid := {}
	for k in value:
		var amount = value[k]
		if not DB.data.items.has(k) or typeof(amount) not in [TYPE_INT,TYPE_FLOAT] or float(amount) != floorf(float(amount)) or float(amount) < 1 or float(amount) > 100000:
			return "Проверьте код предмета и количество (1–100000)"
		valid[k] = int(amount)
	prices[str(n)] = valid
	sync()
	return "Цена ряда %d сохранена" % n

func issue(c: Vector2i, span := 1) -> String:
	if parcel(c,span).is_empty():
		return "Выберите свободный участок воды %d×%d у берега" % [span,span]
	var price := parcel_price(c,span)
	for k in price:
		if game.factory.available(k) < int(price[k]):
			return "Не хватает материалов"
	return ""

func expand(c: Vector2i, span := 1) -> bool:
	var why := issue(c,span)
	if why != "":
		game.notify(why, Color.ORANGE)
		return false
	var cells := parcel(c,span)
	game.factory.pay(parcel_price(c,span))
	change_land(cells, [])
	sync(cells, [])
	return true

func excavation_issue(c: Vector2i) -> String:
	var w = game.world
	if not w.island_cells.has(c): return "Здесь уже вода"
	if game.factory.grid.has(c) or game.factory.found_top(c) != null: return "Сначала разберите постройку или фундамент"
	if w.deposit.has(c): return "Сначала освободите клетку от месторождения"
	if w.nodes.has(c) or w.nest_cells.has(c): return "Сначала очистите площадку"
	return ""

func excavate(c: Vector2i) -> bool:
	var why := excavation_issue(c)
	if why != "":
		game.notify(why,Color.ORANGE)
		return false
	change_land([], [c])
	sync([], [c])
	return true

func sync(added := [], removed := []) -> void:
	if Net.is_host():
		Net._self().rpc("shore_event", state(), added, removed)

func reachable() -> Dictionary:
	var known := {}
	for id in DRIFT_GOODS:
		known[id] = true
	var stations := {"hand":true}
	for b in game.factory.all:
		if not b.dead and b.beh in ["station", "crafter"]:
			stations[b.p("station", "")] = true
	for c in game.world.deposit:
		var id: String = game.world.deposit_item(c)
		var miner = game.factory.grid.get(c)
		var mined: bool = miner != null and miner.beh == "miner" and miner.recipe == id
		if id != "" and not DB.is_fluid(id) and (game.world.can_mine(c) or mined):
			known[id] = true
	var changed := true
	while changed:
		changed = false
		for rid in DB.data.recipes:
			var r: Dictionary = DB.data.recipes[rid]
			if Tech.recipe_locked(rid) or not DB.recipe_known(rid) or not r.get("stations", []).any(func(s): return stations.has(s)):
				continue
			var inputs: Dictionary = r.get("in", {})
			if inputs.is_empty() or not inputs.keys().all(func(k): return known.has(k)):
				continue
			for id in r.get("out", {}):
				if not known.has(id):
					known[id] = true
					changed = true
	return known

func new_request() -> void:
	request.clear()
	paid.clear()
	var known := reachable()
	var pool := OFFERINGS.filter(func(k): return known.has(k))
	var industrial := not pool.is_empty()
	if pool.is_empty():
		pool = DRIFT_GOODS.filter(func(id): return id != "tree_seed")
	pool.shuffle()
	var count := mini(pool.size(), 2 if due <= 11 else randi_range(1, 3))
	for i in count:
		request[pool[i]] = (mini(100,20 + 10*floori(float(due)/10)) if industrial else randi_range(5,12))
		paid[pool[i]] = 0

func complete() -> bool:
	return not request.is_empty() and request.keys().all(func(k): return int(paid.get(k,0)) >= int(request[k]))

func deliver() -> bool:
	var depot=game.factory.personal_b if game.factory.personal_b!=null else game.factory.hq
	if depot == null or (not game.strategy and World.dist(game.player.position,depot.center()) > 11.):
		return false
	var sent := {}
	for k in request:
		var n := mini(int(request[k])-int(paid.get(k,0)),game.factory.available(k))
		if n > 0:
			sent[k] = n
			paid[k] = int(paid.get(k,0))+n
	game.factory.pay(sent)
	game.notify("Ресурсы доставлены. Берег защищён до смены задания." if complete() else ("Часть ресурсов доставлена" if not sent.is_empty() else "Подходящих припасов пока нет"), UI.ACCENT)
	sync()
	return not sent.is_empty()

func description() -> String:
	var lines := PackedStringArray()
	for k in request:
		lines.append("%s  %d / %d" % [Lang.t(DB.item_name(k)), paid.get(k,0),request[k]])
	return "Доставьте ресурсы до - День %d · осталось %d дн.\n%s\n%s" % [due,maxi(0,due-game.day_n),"  ·  ".join(lines),"Берег защищён." if complete() else "Если пропустить срок, прилив смоет один слой всех клеток, граничащих с водой, и постройки на них. Если суша закончится, игра завершится."]

func deadline() -> void:
	while game.day_n >= due and not game.game_over:
		var lost := []
		if not complete():
			lost = shore.filter(func(cell):return not game.world.nest_cells.has(cell))
			change_land([], lost)
			game.notify("Прилив смыл береговых клеток: %d" % lost.size(), Color.CORAL)
		due += int(rule("quest_period"))
		if not game.game_over:
			new_request()
			game.notify("У монумента новый заказ", UI.ACCENT)
		sync([], lost)

func change_land(added: Array, removed: Array) -> void:
	var w = game.world
	var f = game.factory
	var cleared := {}
	for c in added:game.brood.sea.lost.erase(c)
	for c in removed:
		cleared[c] = true
		game.brood.sea.bites.erase(c)
	# Decide the entire lost shoreline before touching any cells or footprints.
	var slab_lost: bool = f.hq != null and f.footprint("tide_slab",f.hq.cell).any(func(c): return cleared.has(c))
	for c in removed:
		if f.grid.has(c):
			f.remove(f.grid[c])
		for b in f.found.get(c, []).duplicate():
			f.remove(b)
		w.remove_node(c)
	if not cleared.is_empty():
		for origin in w.ordered_fields.keys():
			var footprint: Array = w.field_cells(origin, int(w.ordered_fields[origin][1]))
			if footprint.any(func(c): return cleared.has(c)):
				for c in footprint:
					w.set_deposit(c,-1)
					w.dep_override.erase(c)
				w.ordered_fields.erase(origin)
				w.pending_strikes.erase(origin)
	for c in removed:
		if w.deposit.has(c):
			w.set_deposit(c,-1)
		w.set_land(c,false)
	if not cleared.is_empty():
		w.respawns = w.respawns.filter(func(r): return not cleared.has(r.cell))
	for c in added:
		w.set_land(c,true)
	w.rebuild_shore()
	for changed in [added,removed]:
		for c in changed:
			update_edge(c)
			for d in Factory.DIRS: update_edge(c+d)
	if slab_lost:
		f.hq = null
		if w.island_cells.is_empty():
			if not game.game_over: game.on_hq_destroyed()
			return
		var spots: Array = w.island_cells.keys()
		spots.sort_custom(func(a,b): return a.distance_squared_to(w.center)<b.distance_squared_to(w.center))
		var free := spots.filter(func(c): return move_issue(c) == "")
		if free.is_empty():
			# Surviving machines keep their tiles. The base has lost its slab.
			game.on_hq_destroyed()
			return
		f.place("tide_slab",free[0],0)
	if not removed.is_empty() and cleared.has(World.world_to_cell(game.player.position)):
		game.player.position = landing()

func landing() -> Vector3:
	var w = game.world
	var p: Vector2i = game.factory.hq.cell if game.factory.hq != null else w.center
	var best: Vector2i = p
	var dist := INF
	for c in w.island_cells:
		var d: float = p.distance_squared_to(c)
		if d < dist and not game.factory.grid.has(c) and not w.blocks(c):
			best = c
			dist = d
	var pos := World.cell_to_world(best)
	pos.y = w.h_cell(best)
	return pos

func sheltered(p: Vector3) -> bool:
	var c := World.world_to_cell(p)
	for d in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]:
		var b = game.factory.grid.get(c+d)
		if b != null and b.type == "shore_canopy":
			var local: Vector3 = game.factory._xform(b).affine_inverse() * p
			if local.x >= -.68 and local.x <= 2.44 and absf(local.z) <= 1. and local.y < 2.65:
				return true
	return false

func fire_weather(dt: float, rain: float) -> void:
	for b in game.factory.lights:
		if b.type != "campfire" or b.bstate.get("extinguished",false):
			continue
		if rain > .12 and not sheltered(b.center()):
			b.bstate["wet"] = float(b.bstate.get("wet",0.)) + dt*rain
			if b.bstate.wet >= 4.:
				set_fire(b,false)
		else:
			b.bstate.erase("wet")

func set_fire(b, lit: bool) -> void:
	b.bstate["extinguished"] = not lit
	b.bstate.erase("wet")
	fire_visual(b,lit)
	if Net.is_host():
		Net._self().rpc("shore_fire",b.cell,lit)

func fire_visual(b, lit: bool) -> void:
	var renderer: PartRenderer = game.factory.renderer(b.type)
	for i in renderer.parts_with_role("flame"):
		var local: Transform3D = renderer.parts[i].local
		if not lit:
			local.basis = local.basis.scaled(Vector3.ONE*.001)
			local.origin = Vector3.ZERO
		renderer.set_part_xform(b,i,local)
	if not lit and b.light: b.light.hide()

func relight(b) -> bool:
	if b == null or b.dead or b.type != "campfire" or not b.bstate.get("extinguished",false):
		return false
	if game.events.rain > .12 and not sheltered(b.center()):
		game.notify("Дождь заливает костёр. Поверните навес полотном к огню.", Color.ORANGE)
		return false
	if game.factory.available("branch") < 1:
		game.notify("Для розжига нужна ветка", Color.ORANGE)
		return false
	game.factory.pay({"branch":1})
	set_fire(b,true)
	return true

func shore_spawn(near: Vector3) -> Vector3:
	var best := Vector2i.ZERO
	var distance := INF
	for c in shore:
		if game.factory.grid.has(c) or game.world.blocks(c): continue
		var d: float = near.distance_squared_to(World.cell_to_world(c))
		if d < distance:
			best = c
			distance = d
	if distance == INF: return landing()
	return World.cell_to_world(best) + Vector3.UP * game.world.h_cell(best)

func wave_origin() -> Vector3:
	if shore.is_empty():
		return game.player.position
	var open := shore.filter(func(c): return not game.factory.grid.has(c) and not game.world.blocks(c))
	var cell: Vector2i = shore.pick_random() if open.is_empty() else open.pick_random()
	show_door(cell)
	if Net.is_host():
		Net._self().rpc("shore_door",cell)
	return World.cell_to_world(cell) + Vector3.UP * game.world.h_cell(cell)

func show_door(c: Vector2i) -> void:
	if not is_instance_valid(door):
		door = ModelLib.make_node("ruin_arch")
		game.add_child(door)
		door.scale = Vector3.ONE * .56
	door.position = World.cell_to_world(c)+Vector3.UP * game.world.h_cell(c)
	door.show()
	door_time = 10.

func tick(dt: float) -> void:
	fishing.tick(dt)
	if not Net.is_client() and (cache_site==null or cache_site.dead) and not game.game_over:
		cache_retry -= dt
		if cache_retry <= 0.:
			cache_retry = 5.
			ensure_cache()
	if door_time > 0.:
		door_time -= dt
		if door_time <= 0.: door.hide()
	if not Net.is_client():
		deadline()
		weather_clock += dt
		if weather_clock >= 1.:
			fire_weather(weather_clock,game.events.rain)
			weather_clock = 0.

func move_issue(cell: Vector2i) -> String:
	var f = game.factory
	for tile in f.footprint("tide_slab",cell):
		if not game.world.island_cells.has(tile): return "Монументу нужна площадка 2×2 на суше"
		if (f.grid.has(tile) and f.grid[tile] != f.hq) or game.world.nodes.has(tile) or game.world.deposit.has(tile): return "Освободите площадку 2×2"
		if game.player and not game.strategy and tile in game.player.occupied_cells(): return "Здесь стоит персонаж"
	return ""

func relocate(cell: Vector2i) -> bool:
	var f = game.factory
	var b = f.hq
	if b == null or b.type != "tide_slab": return false
	if not Net.is_client():
		var why := move_issue(cell)
		if why != "":
			game.notify(why,Color.ORANGE)
			return false
	var old: Vector2i = b.cell
	for tile in f.footprint(b.type,old):
		f.grid.erase(tile)
		game.world.set_occupied(tile,false)
		game.world.dep_cover(tile)
	f._clear_sockets(b)
	b.cell = cell
	for tile in f.footprint(b.type,cell):
		f.grid[tile] = b
		game.world.set_occupied(tile,true)
		game.world.dep_cover(tile)
	for tile in f.footprint(b.type,old):
		for dir in Factory.DIRS:
			var neighbour = f.grid.get(tile+dir)
			if neighbour != null: f._relink_around(neighbour)
	var base: Array = f.base_for(b.type,cell)
	b.y = base[0]
	b.top = base[2]
	f.set_ports(b)
	f.renderer(b.type).set_xform(b,f._xform(b))
	f._relink_around(b)
	f._update_sockets(b)
	f.power_dirty = true
	f.rev += 1
	return true

func rule(key: String) -> float:
	var defaults: Dictionary = DB.setting("island_rules",{})
	var fallback = DB.data.music.get("crossfade",5.) if key=="music_fade" else SPECS[key][1]
	return clampf(float(rules.get(key,defaults.get(key,fallback))),float(SPECS[key][2]),float(SPECS[key][3]))

func migrate_cache_weights(table: Dictionary) -> Dictionary:
	if not table.has("coal"): return table
	var migrated := table.duplicate()
	migrated["fiber"] = migrated.get("fiber",migrated.coal)
	migrated.erase("coal")
	return migrated


func weights() -> Dictionary:
	var equal := {}
	for id in CACHE_GOODS: equal[id]=1
	var fallback: Dictionary = DB.setting("island_rules",{}).get("cache_weights",equal)
	return rules.get("cache_weights",migrate_cache_weights(fallback))

func update_rule(key: String, value) -> String:
	if key=="cache_weights":
		if not value is Dictionary: return "Ожидаются веса ресурсов"
		var total:=0
		for id in value:
			var v=value[id]
			if id not in CACHE_GOODS or typeof(v) not in [TYPE_INT,TYPE_FLOAT] or v!=floorf(v) or v<0 or v>1000: return "Вес должен быть целым от 0 до 1000"
			total+=int(v)
		if total==0: return "Хотя бы один ресурс должен иметь положительный вес"
		rules[key]=value.duplicate(true)
	else:
		if not SPECS.has(key) or typeof(value) not in [TYPE_FLOAT,TYPE_INT]: return "Неизвестный параметр"
		var spec: Array=SPECS[key]
		if not is_finite(value) or value<spec[2] or value>spec[3] or (spec[4]==1 and value!=floorf(value)): return "Проверьте допустимый диапазон"
		if key.ends_with("_min") and value>rule(key.trim_suffix("_min")+"_max"): return "Минимум выше максимума"
		if key.ends_with("_max") and value<rule(key.trim_suffix("_max")+"_min"): return "Максимум ниже минимума"
		rules[key]=value
		if key=="cargo_interval": fishing.spawn_timer=minf(fishing.spawn_timer,value)
		if key=="cache_seconds": cache_ready_at=mini(cache_ready_at,Time.get_ticks_msec()+int(value*1000.))
	game.world.ground_rules(rule("cover"),rule("apron"),rule("texture_scale"))
	sync()
	return "Настройка сохранена в этом мире"

func ensure_cache() -> void:
	if game.factory.hq==null or (cache_site!=null and not cache_site.dead): return
	var center: Vector2i=game.factory.hq.cell
	var best = null
	var distance := INF
	var player_tiles: Array=game.player.occupied_cells() if game.player and not game.strategy else []
	for c in game.world.island_cells:
		var d: float=c.distance_squared_to(center)
		if d>=distance or game.factory.grid.has(c) or game.factory.found.has(c) or game.world.nodes.has(c) or game.world.deposit.has(c) or c in player_tiles: continue
		best=c
		distance=d
		if d==1.: break
	if best!=null:
		cache_site=game.factory.place("shore_cache",best,0)
		if Net.is_host(): Net._self().rpc("shore_cache_spawn",best)

func cache_left() -> float:
	return maxf(0.,float(cache_ready_at-Time.get_ticks_msec())*.001)

func gather_cache(cell: Vector2i) -> bool:
	var b=game.factory.grid.get(cell)
	if b==null or b.type!="shore_cache" or not game.player.alive: return false
	if not game.strategy and World.dist(game.player.position,b.center())>9.:
		game.coop.tell("Подойдите ближе к месторождению",Color.ORANGE)
		return false
	var left:=cache_left()
	if left>0.:
		game.coop.tell("Новая находка через %.1f с" % left,UI.ACCENT)
		return false
	if randf() * 100.0 < rule("cache_credit_chance"):
		game.add_credits(5,false)
		game.coop.tell("Месторождение · +5 кредитов",UI.GOOD)
		cache_ready_at=Time.get_ticks_msec()+int(rule("cache_seconds")*1000.)
		game.sfx.play_ui("tick")
		return true
	var table:=weights()
	var total:=0
	for id in CACHE_GOODS: total+=int(table.get(id,0))
	if total<=0: return false
	var roll:=randi_range(1,total)
	for id in CACHE_GOODS:
		roll-=int(table.get(id,0))
		if roll>0: continue
		var count:=randi_range(int(rule("cache_min")),int(rule("cache_max")))
		if not game.player.inv.can_add(id,count):
			game.coop.tell("Освободите место в рюкзаке",Color.ORANGE)
			return false
		game.player.inv.add(id,count)
		cache_ready_at=Time.get_ticks_msec()+int(rule("cache_seconds")*1000.)
		game.coop.tell("Месторождение · %s ×%d" % [DB.item_name(id),count],UI.GOOD)
		game.sfx.play_ui("tick")
		return true
	return false

const CAP_LIMIT := 2000000000
# Divisors express how many basic materials a component is worth in the upgrade.
const DEPOT_RECIPES := [
	{"stone":1},
	{"stone":1,"iron_ingot":1},
	{"stone":1,"iron_ingot":1,"copper_ingot":1},
	{"stone":1,"iron_ingot":1,"copper_ingot":1,"gear":2,"wire":2},
	{"concrete":1,"iron_plate":2,"cable":3,"reinforced_plate":5},
	{"steel":2,"steel_beam":3,"bearing":5,"simple_frame":6},
	{"copper_ingot":1,"steel_pipe":3,"rotor":6,"stator":6,"circuit":8},
	{"glass":2,"steel_sheet":3,"motor":10,"modular_frame":8},
	{"concrete":1,"plastic":3,"rubber":4,"heavy_frame":12,"pump_unit":12},
	{"iron_plate":2,"silicon":4,"pcb":8,"computer":16},
	{"copper_ingot":1,"aluminum_sheet":4,"aluminum_casing":5,"cooling_module":16},
	{"steel":2,"tungsten_carbide":6,"drill_head":12,"heat_exchanger":12},
	{"glass":2,"titanium_frame":8,"turbine":16,"ai_module":20},
	{"concrete":1,"stainless_steel":5,"rare_earth_magnet":10,"quantum_processor":24}
]

static func capacity(level: int) -> int:
	var levels: Dictionary = DB.setting("monument_levels", {})
	if levels.has(str(level)):
		return clampi(int(levels[str(level)].get("capacity",500 * level)),1,CAP_LIMIT)
	var n := 500
	if level >= 2: n = 1000
	for step in range(3,mini(level,60)+1):
		n = mini(CAP_LIMIT, floori(n * 1.5 / 50) * 50)
		if n == CAP_LIMIT: break
	return n

static func upgrade_price(target: int) -> Dictionary:
	if target <= 1: return {}
	var cap := capacity(target-1)
	var levels: Dictionary = DB.setting("monument_levels", {})
	var idx := target - 2
	if idx >= DEPOT_RECIPES.size():
		idx = 7 + (idx-7) % (DEPOT_RECIPES.size()-7)
	var price := {}
	for id in DEPOT_RECIPES[idx]:
		price[id] = maxi(1,floori(float(cap)/DEPOT_RECIPES[idx][id]))
	return levels.get(str(target),{}).get("cost",price)

func depot_price() -> Dictionary:
	return upgrade_price(depot_level+1)

func upgrade_depot() -> bool:
	if capacity(depot_level+1) <= capacity(depot_level): return false
	var price := depot_price()
	for id in price:
		if game.factory.available(id) < int(price[id]): return false
	game.factory.pay(price)
	depot_level += 1
	game.factory.hq.inv.per_item_cap = capacity(depot_level)
	sync()
	return true

func legacy_slab_origin(records: Array):
	var occupied := {}
	var old = null
	for record in records:
		var tile := Vector2i(int(record.c[0]),int(record.c[1]))
		if record.t == "tide_slab":
			old = tile
		else:
			for c in game.factory.footprint(record.t,tile): occupied[c] = true
	if old == null: return null
	var candidates: Array = game.world.island_cells.keys()
	candidates.sort_custom(func(a,b): return a.distance_squared_to(old)<b.distance_squared_to(old))
	for require_land in [true,false]:
		for cell in candidates:
			var tiles: Array = game.factory.footprint("tide_slab",cell)
			if tiles.any(func(c): return occupied.has(c) or game.world.nodes.has(c) or game.world.deposit.has(c) or (require_land and not game.world.island_cells.has(c))): continue
			for c in tiles:
				if not game.world.island_cells.has(c): game.world.set_land(c,true)
			game.world.rebuild_shore()
			return cell
	# Completely packed legacy base: extend the rightmost shore for the larger slab.
	var coast: Vector2i = old
	for c in candidates:
		if c.x > coast.x: coast = c
	var origin := coast+Vector2i.RIGHT
	for c in game.factory.footprint("tide_slab",origin): game.world.set_land(c,true)
	game.world.rebuild_shore()
	return origin
