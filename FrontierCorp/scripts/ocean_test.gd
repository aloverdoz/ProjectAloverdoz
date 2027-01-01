extends RefCounted

static var failures := PackedStringArray()
static func check(label: String, ok: bool) -> void:
	print("OCEAN ", "OK " if ok else "FAIL ",label)
	if not ok: failures.append(label)

static func run(g) -> void:
	var w = g.world
	var f = g.factory
	var island = g.island
	var c: Vector2i = w.center
	if DB.has_meta("shore_test_reload"):
		check("reloaded island, rod, slab and custom price",w.island_cells.size()==25 and g.player.inv.count("salvage_rod")==1 and f.hq.type=="tide_slab" and island.cost(1)=={"log":2})
		check("saved world rules and one cache persist",is_equal_approx(island.rule("cover"),.72) and island.weights()=={"fiber":1} and f.all.filter(func(b): return b.type=="shore_cache").size()==1)
		check("deadline and partial offering persisted",island.due==21 and island.paid.get("branch")==1)
		check("extinguished fire persists",f.grid[c+Vector2i(0,2)].bstate.get("extinguished",false))
		g.day_n = 21
		island.deadline()
		check("5x5 -> 3x3 and overlapping buildings removed",w.island_cells.size()==9 and f.hq != null and not f.grid.has(c+Vector2i(0,2)) and not f.grid.has(c+Vector2i(1,-2)))
		island.deadline()
		check("deadline is idempotent",w.island_cells.size()==9 and island.due==31)
		var added := []
		for x in range(-4,6):
			for y in range(-3,4):
				var p := c+Vector2i(x,y)
				if not w.island_cells.has(p): added.append(p)
		island.change_land(added,[])
		island.change_land([],island.shore.duplicate())
		check("10x7 -> 8x5",w.island_cells.size()==40 and w.island_cells.has(c+Vector2i(4,2)))
		island.change_land([],[c+Vector2i(2,0)])
		check("inland water and cardinal neighbours",c+Vector2i(1,0) in island.shore and c+Vector2i(1,1) not in island.shore)
		var remote := Vector2i(-5000001,5000001)
		island.change_land([remote],[])
		g.player.inv.add("log",50)
		g.player.inv.add("stone",50)
		# Custom distant rows are charged by the same placement command.
		island.set_price(island.ring(remote+Vector2i.RIGHT),{"log":1})
		check("normal purchase beyond ten-million-wide coordinates",g.cmd("shore_expand",{"cell":remote+Vector2i.RIGHT})==true)
		w.center_chart(World.cell_to_world(remote))
		w.set_deposit(remote,0)
		w.set_occupied(remote,true)
		check("distant land, ocean, ore, height and local chart",not w.water_at(remote) and w.water_at(remote+Vector2i.DOWN) and w.deposit.has(remote) and w.h_cell(remote)>.7 and w.water.get_pixelv(remote-w.chart_origin).r<.1)
		var snapshot: Dictionary = JSON.parse_string(JSON.stringify(w.to_map()))
		var clone := World.new()
		clone.ocean=true
		clone.game=g
		g.add_child(clone)
		clone.load_map(snapshot)
		check("distant positive and negative coordinates survive sparse save",clone.island_cells.has(remote) and clone.island_cells.has(remote+Vector2i.RIGHT) and clone.deposit.has(remote))
		clone.queue_free()
		island.change_land([],w.island_cells.keys().filter(func(v): return not (abs(v.x-c.x)<=2 and abs(v.y-c.y)<=2)))
		var home := []
		for xx in range(-2,3):
			for yy in range(-2,3):
				if not w.island_cells.has(c+Vector2i(xx,yy)): home.append(c+Vector2i(xx,yy))
		island.change_land(home,[])
		island.prices.clear()
		for ring in range(1,9): island.set_price(ring,{"leaves":1})
		f.hq.inv.add("leaves",375)
		var total := 0
		for radius in range(3,11):
			for corners in [false,true]:
				for x in range(-radius,mini(radius+1,10)):
					for y in range(-radius,mini(radius+1,10)):
						if maxi(absi(x),absi(y))!=radius or (absi(x)==radius and absi(y)==radius)!=corners: continue
						if g.cmd("shore_expand",{"cell":c+Vector2i(x,y)})==true: total+=1
		check("5x5 to 20x20: 375 purchases at one common material each",total==375 and w.island_cells.size()==400)
		island.prices.clear()
		check("default costs increase after the early rows",island.cost(13).has("iron_ingot") and island.cost(12)=={"stone":25})
		print("OCEAN RESULT failures=",failures)
		g.get_tree().quit(0 if failures.is_empty() else 1)
		return
	check("new island with 100 plots and a curved shore",not w.island_cells.has(c+Vector2i(4,4)) and w.island_cells.has(c+Vector2i(-6,0)) and w.island_cells.size()==100 and island.start_span==10 and island.ring(c+Vector2i(-6,0))==1 and island.ring(c+Vector2i(5,0))==1)
	check("three initial furnace processes",DB.recipes_for("furnace").size()==3 and DB.recipes_for("furnace").has("charcoal"))
	check("island tutorial launches with shore-specific steps",g.tutorial.active and g.tutorial.cur().title=="Первая смена")
	var paths: Array = DB.data.music.day
	check("seven decodable MP3 tracks",paths.size()==7 and paths.all(func(path): var stream=g.sfx.stream(path); return stream is AudioStreamMP3 and stream.get_length()>20.))
	g.tech.done["t_workshop"]=true
	g.tech.done["t_metal"]=true
	g.tech.refresh_locks()
	check("first constructor has exactly three recipes",DB.recipes_for("constructor").size()==3 and ["iron_rod","gear","iron_plate"].all(func(id): return DB.recipes_for("constructor").has(id)))
	g.tech.done["t_tooling"]=true
	g.tech.refresh_locks()
	check("tooling unlocks screw recipe",not Tech.recipe_locked("screw"))
	for tech in ["t_tooling","t_metal","t_workshop"]: g.tech.done.erase(tech)
	g.tech.refresh_locks()
	var marker:=c+Vector2i(2,-2)
	w.set_deposit(marker,0)
	w.ordered_fields[marker]=[0,1,"normal"]
	g.hud.confirm_field(marker)
	g.hud.field_dialog.confirmed.emit()
	check("confirmed deletion removes selected deposit only",not w.ordered_fields.has(marker) and not w.deposit.has(marker))
	await g.get_tree().process_frame
	var monument = f.hq
	var moved := c + Vector2i(2,2)
	monument.inv.add("stone",1)
	check("monument relocates with its storage and identity",g.cmd("shore_move",{"cell":moved})==true and f.grid[moved]==monument and not f.grid.has(c) and monument.inv.count("stone")>0)
	g.cmd("shore_move",{"cell":c})
	monument.inv.remove("stone",1)
	var drift = island.fishing
	for cargo in drift.drift.duplicate(): drift.discard(cargo)
	drift.spawn_timer=0.
	drift.arrivals(0.)
	check("batch outside camera with inbound velocity",drift.drift.size()>=2 and drift.drift.size()<=5 and drift.drift.all(func(d): return not g.camera.is_position_in_frustum(d.node.position) and d.velocity.length()>.5))
	for cargo in drift.drift.duplicate(): drift.discard(cargo)
	drift.arrivals(299.)
	check("no cargo before five minutes",drift.drift.is_empty())
	drift.arrivals(1.)
	check("next cargo batch at five minutes",drift.drift.size()>=2 and drift.drift.size()<=5)
	var expected := {"stone":25}
	for idx in 7:
		var dest:=c+Vector2i(idx+5,0)
		var price:Dictionary=island.cost(idx+1)
		check("requested per-cell price, ring %d" % (idx+1),price==expected and island.ring(dest)==idx+1)
		for id in price: g.player.inv.add(id,price[id])
		var before: Dictionary=g.player.inv.totals()
		var ok:bool=g.cmd("shore_expand",{"cell":dest})==true
		for id in price: ok=ok and g.player.inv.count(id)==int(before[id])-int(price[id])
		check("full price charged on purchase, ring %d" % (idx+1),ok and w.island_cells.has(dest) and w.island_cells.size()==101+idx)
	var cache=island.cache_site
	check("renewable 1x1 deposit next to monument",cache!=null and cache.size==1 and cache.cell.distance_squared_to(c)==1)
	island.rules.cache_credit_chance = 0.
	var got := {}
	for id in island.CACHE_GOODS:
		g.admin.host_act("shore_rule",{"key":"cache_weights","value":{id:1}},1)
		island.cache_ready_at=0
		var before:int=g.player.inv.count(id)
		g.hover_cell=cache.cell
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		g._unhandled_impl(click)
		click.pressed = false
		g._unhandled_impl(click)
		g.player._update_swing(.26)
		g.player._update_swing(.24)
		if g.player.inv.count(id)==before+1: got[id]=true
		check("deposit rejects immediate second collection "+id,not g.cmd("shore_gather",{"cell":cache.cell}))
		g.player.inv.remove(id,1)
	check("left click with starter rod grants each requested resource",got.size()==island.CACHE_GOODS.size() and island.CACHE_GOODS.all(func(id): return got.has(id)))
	g.admin.host_act("shore_rule",{"key":"cache_weights","value":{"fiber":1}},1)
	island.cache_ready_at=0
	g._interact()
	check("E still collects from the same cache",g.player.inv.count("fiber")==1)
	g.player.inv.remove("fiber",1)
	island.cache_ready_at=0
	g.strategy=true
	g._click_world()
	g.strategy=false
	check("strategy click collects immediately",g.player.inv.count("fiber")==1)
	g.player.inv.remove("fiber",1)
	g.admin.host_act("shore_rule",{"key":"cover","value":.72},1)
	check("ground change applied by admin",is_equal_approx(w.island_mesh.material.get_shader_parameter("cover_amount"),.72))
	var tile:=c+Vector2i(3,-2)
	var machine=f.place("chest",tile,0)
	check("building and adjacent cells show stone",int(round(w.paving_bits(tile).r*255.)) & 16 and w.paving_bits(tile+Vector2i.RIGHT).r>0.)
	f.remove(machine)
	check("removal restores earth",w.paving_bits(tile).r==0.)
	var deck=g.sfx.deck
	deck.configure(paths,5.,-13.)
	var old=deck.voices[deck.current]
	deck.changing=false
	old.volume_linear=.2
	old.seek(old.stream.get_length()-3.)
	await g.get_tree().create_timer(.16).timeout
	deck._process(.016)
	check("next song starts while previous still plays",deck.changing and deck.voices[deck.current]!=old and old.playing and deck.voices[deck.current].playing)
	deck.fade_start-=int(deck.fade_length*500000)
	deck._process(.016)
	check("both music voices audible during overlap",old.volume_linear>.01 and deck.voices[deck.current].volume_linear>.01)
	var preset=preload("res://scripts/balance_preset.gd").capture(DB.data)
	check("all game data tables present in editor preset",(DB.DICT_TYPES+DB.SINGLE_TYPES).all(func(t): return preset.tables.has(t)) and preload("res://scripts/balance_preset.gd").issue(preset)=="")
	# Exercise the same widgets and file operation available to a local admin.
	var directory:=OS.get_temp_dir().path_join("frontier-shore-edit-"+str(OS.get_process_id()))
	DirAccess.make_dir_recursive_absolute(directory)
	var service:=preload("res://scripts/balance_preset.gd")
	service.write_text(directory.path_join("project.godot"),"")
	var previous:String=DB._base_override
	DB._base_override=directory
	var panel:=VBoxContainer.new()
	g.admin._open_tables(panel)
	var types:OptionButton=panel.get_child(0).get_child(0)
	var ids:OptionButton=panel.get_child(0).get_child(1)
	for i in types.item_count:
		if types.get_item_metadata(i)=="settings":
			types.select(i)
			types.item_selected.emit(i)
			break
	for i in ids.item_count:
		if ids.get_item_text(i)=="shore_start_size":
			ids.select(i)
			ids.item_selected.emit(i)
			break
	panel.get_child(1).text="9"
	panel.get_child(3).pressed.emit()
	var filename:=directory.path_join(service.FILE)
	var edited=JSON.parse_string(FileAccess.get_file_as_string(filename))
	check("in-game admin can select and persist data across all tables",types.item_count==27 and edited!=null and edited.tables.settings.shore_start_size==9 and service.issue(edited)=="")
	DB._base_override=previous
	panel.free()
	for filename_in_dir in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(filename_in_dir))
	DirAccess.remove_absolute(directory)
	# Continue from the land mask and price convention of the previous release.
	island.change_land([],w.island_cells.keys().filter(func(at): return abs(at.x-c.x)>2 or abs(at.y-c.y)>2))
	island.start_span=5
	check("legacy island and two harvestable trees",w.island_cells.size()==25 and w.nodes.size()==2 and w.nests.is_empty() and w.ground_chunks.size()<=4 and w.islands_by_chunk.size()==w.ground_chunks.size())
	check("occupied centre and dry player spawn",f.hq.type=="tide_slab" and f.hq.size==2 and w.island_cells.has(World.world_to_cell(g.player.position)) and g.player.selected_item()=="salvage_rod")
	check("no diagonal expansion",island.issue(c+Vector2i(3,3))!="")
	g.admin.host_act("shore_price",{"ring":1,"cost":{"log":2}},1)
	g.player.inv.add("log",2)
	var edge := c+Vector2i(3,1)
	g.ui_action("zone_pick")
	g.hover_cell = edge
	g.hud._update_mode_hud(.2)
	check("placement HUD quotes configured cell price",g.hud.mode_title.text.contains(island.price_text(edge)))
	g._click_world()
	g.cancel_build()
	check("world click charges configured price once",w.island_cells.has(edge) and g.player.inv.count("log")==0 and not island.expand(edge) and island.ring(c+Vector2i(4,0))==2)
	island.change_land([],[edge])
	var fish = island.fishing
	for d in fish.drift.duplicate():
		d.node.queue_free()
		fish.drift.erase(d)
	fish.spawn_timer = 1000.
	var sea := World.cell_to_world(c+Vector2i(0,4))
	check("only shipping containers drift",fish.add("leaves",sea,0.).is_empty())
	var crate: Dictionary = fish.add("crate",sea,.3)
	fish.tick(.45)
	var surface: Vector3 = w.ocean_surface(crate.node.position,fish.clock)
	check("cargo waterline and tilt match the visible swell",absf(crate.node.position.y-surface.x-.09)<.001 and crate.node.basis.y.dot(Vector3(-surface.y,1.,-surface.z).normalized())>.999)
	var before: Dictionary = g.player.inv.totals()
	g.hover_point = sea
	g._click_world()
	fish.tick(1.)
	g._click_world()
	fish.tick(3.)
	var received := {}
	for id in fish.GOODS:
		var gain: int = g.player.inv.count(id)-int(before.get(id,0))
		if gain>0: received[id]=gain
	check("crate reeled in and credited once",fish.by_id(crate.id).is_empty() and received.size()>=1 and received.size()<=3 and received.values().all(func(v): return v>=1 and v<=3))
	for id in received: g.player.inv.remove(id,received[id])
	g._click_world()
	fish.tick(1.)
	fish.tick(float(fish.lines[g.player].bite)+.15)
	g._click_world()
	fish.tick(3.)
	check("fish hooked on bite",g.player.inv.count("reef_fish")==1)
	g.player.food = 10.
	for i in g.player.inv.size():
		var s = g.player.inv.slots[i]
		if s != null and s.id=="reef_fish":
			g.cmd("use_item",{"si":i,"sid":"reef_fish"})
	check("catch can be eaten",g.player.food>10. and g.player.inv.count("reef_fish")==0)
	var kinds := {}
	var limits_ok := true
	for kind in fish.TYPES:
		for i in 150:
			var roll: Dictionary = fish.loot(kind)
			limits_ok = limits_ok and roll.size()>=1 and roll.size()<=3 and roll.values().all(func(v): return v>=1 and v<=3)
			for k in roll: kinds[k]=true
	check("300 crate/barrel rolls: 1–3 unique kinds, 1–3 each, all nine eligible",limits_ok and kinds.size()==9 and not kinds.has("plank"))
	var dry: Vector3 = World.cell_to_world(c+Vector2i(2,0))
	dry.y = .76
	var wet := dry+Vector3.RIGHT*2.
	var probe: Dictionary = fish.add("barrel",wet,0.)
	probe.velocity=Vector3.LEFT*2.
	fish.tick(1.5)
	var beach: Vector3=probe.node.position
	fish.tick(.5)
	check("cargo stops against shore while bobbing",probe.stopped and w.water_at(World.world_to_cell(beach)) and is_equal_approx(beach.x,probe.node.position.x))
	fish.discard(probe)
	var original: Vector3 = g.player.position
	g.player.position = dry
	check("walking and jumping off the edge are blocked",g.player._blocked(wet))
	g.player.position = wet+Vector3.RIGHT*3.
	g.player.position.y = -.36
	g.player._unstuck()
	check("in water can swim toward land",g.player.in_water() and not g.player._blocked(g.player.position+Vector3.LEFT*.35))
	g.player.position = wet
	g.player.position.y = -.36
	check("shore needs a jump from below",g.player._blocked(dry))
	g.player.jump()
	for i in 16: g.player._update_jump(.025,-.36)
	check("normal jump clears the shoreline",g.player.airborne and not g.player._blocked(dry))
	g.player.position = original
	g.player.airborne = false
	g.player.vel_y = 0.
	g.player.inv.add("tree_seed",1)
	for idx in g.player.inv.size():
		var slot = g.player.inv.slots[idx]
		if slot != null and slot.id=="tree_seed":
			g.cmd("use_item",{"si":idx,"sid":"tree_seed"})
	var saplings: Array = w.nodes.keys().filter(func(cell): return str(w.nodes[cell].res).begins_with("young_"))
	check("tree seed is consumed and grows a tree on owned land",g.player.inv.count("tree_seed")==0 and saplings.size()==1 and w.island_cells.has(saplings[0]))
	for cell in saplings: w.remove_node(cell)
	var roof = f.place("shore_canopy",c+Vector2i(-1,1),0)
	var covered = f.place("campfire",c+Vector2i(0,1),0)
	var bare = f.place("campfire",c+Vector2i(0,2),0)
	check("roof matches adjacent fire placement",island.sheltered(covered.center()) and not island.sheltered(bare.center()))
	island.fire_weather(6.,1.)
	check("rain extinguishes only uncovered fire",bare.bstate.get("extinguished",false) and not covered.bstate.get("extinguished",false))
	g.player.inv.add("branch",1)
	g.cmd("shore_relight",{"b":bare})
	check("relight consumes kindling",not bare.bstate.get("extinguished",false) and g.player.inv.count("branch")==0)
	island.fire_weather(6.,1.)
	var iron := -1
	for idx in w.deposits.size():
		if w.deposits[idx].item=="iron_ore": iron=idx
	check("offshore ore rejected",w.order_issue(iron,c+Vector2i(8,0))!="")
	var origin := c+Vector2i(-2,1)
	f.remove(roof)
	check("shoreline order crosses water rejected",w.order_issue(iron,c+Vector2i(-2,2))!="")
	check("paid iron deposit",g.cmd("shore_field",{"idx":iron,"cell":origin})==true and w.deposit.has(origin) and g.credits<1200)
	g.hud.confirm_field(origin)
	check("field stays intact while confirmation is open",w.ordered_fields.has(origin) and is_instance_valid(g.hud.field_dialog))
	g.hud.field_dialog.canceled.emit()
	await g.get_tree().process_frame
	check("cancel keeps deposit",w.ordered_fields.has(origin))
	f.place("furnace",c+Vector2i(1,-2),0)
	DB.researched["iron_ore"]=true
	var reachable: Dictionary = island.reachable()
	check("reachable production respects installed stations and ores",reachable.has("iron_ingot") and not reachable.has("uranium") and not reachable.has("fuel_rod"))
	island.request={"branch":3,"log":2}
	island.paid={"branch":0,"log":0}
	g.player.inv.add("branch",1)
	g.cmd("shore_offer",{})
	check("partial offering",island.paid.branch==1 and not island.complete())
	g.player.inv.add("branch",2)
	f.hq.inv.add("log",2)
	g.cmd("shore_offer",{})
	g.day_n=11
	island.deadline()
	check("fulfilled quest protects island and rolls new deadline",w.island_cells.size()==25 and island.due==21)
	if DisplayServer.get_name()=="headless":
		g.get_tree().root.size=Vector2i(1600,900)
		await g.get_tree().process_frame
	g.hud.open("inventory")
	for i in 4: await g.get_tree().process_frame
	var window=g.hud.windows.inventory
	var grid_size: Vector2=g.hud.inv_grid.size
	window.place(Vector2(4,4))
	window.begin_resize(3)
	window.origin_mouse-=Vector2(160,90)
	window.last_mouse=window.origin_mouse
	window.end_resize()
	for i in 6: await g.get_tree().process_frame
	check("inventory contents grow with dragged window",g.hud.inv_grid.size.x>grid_size.x+20.)
	g.hud.close("inventory")
	window.reset_user_size()
	var spots := {}
	for i in 24:
		var pos: Vector3 = island.wave_origin()
		spots[World.world_to_cell(pos)]=true
	check("random gate uses shore",spots.size()>1 and spots.keys().all(func(p): return p in island.shore))
	g.enemies.start_wave()
	check("wave actually emerges from visible door",not g.enemies.list.is_empty() and g.enemies.list.all(func(e): return World.world_to_cell(e.pos)==World.world_to_cell(island.door.position)))
	island.request={"branch":3}
	island.paid={"branch":0}
	g.player.inv.add("branch",1)
	g.cmd("shore_offer",{})
	var serialized = JSON.parse_string(JSON.stringify(g.save_dict()))
	serialized.ocean_island.rules.cache_weights={"coal":1}
	serialized.ocean_island.erase("start_span")
	serialized.buildings = serialized.buildings.filter(func(b): return b.t!="shore_cache")
	DB.set_meta("new_game",{"save":serialized})
	DB.set_meta("shore_test_reload",true)
	g.get_tree().reload_current_scene.call_deferred()
