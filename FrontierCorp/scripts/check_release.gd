extends RefCounted

# Run with --headless -- --check-release in an isolated user directory.
static var failures := 0

static func check(ok, label):
	if not ok:
		print("QA FAIL ",label)
		failures += 1

static func cargo(f):
	var totals={}
	var count=0
	for b in f.all:
		if b.item!="":
			totals[b.item]=totals.get(b.item,0)+1
			count+=1
	check(count==f.items_on_belts,"counter")
	return totals

static func run(g):
	var tree=g.get_tree()
	var h=g.hud
	var c=g.world.center
	var f=g.factory
	if DB.has_meta("qa66"):
		var data=DB.get_meta("qa66")
		failures=data.errors
		check(cargo(f)==data.items,"reload cargo")
		var buses=0
		for b in f.all:
			if b.type=="main_bus":
				buses+=1
				check(not b.bstate.has("belt_level") and is_equal_approx(b.period,0.003),"legacy speed")
		check(buses==data.buses,"bus count")
		for i in 30:f._process(Factory.TICK)
		check(cargo(f)==data.items,"resumed cargo")
		print("QA reload ",buses," buses ",cargo(f)," failures=",failures)
		tree.quit(0 if failures==0 else 1)
		return
	h.close_all()
	h.open_building(f.hq)
	for j in 4:await tree.process_frame
	var btn=null
	for b in h.windows.building.find_children("*","Button",true,false):
		if b.text.contains("Расширить остров"):btn=b
	if btn==null:tree.quit(2);return
	btn.pressed.emit()
	check(g.zone_pick,"expand button")
	for span in [1,2]:
		g.shore_span=span
		for offset in [Vector2i(99,99),Vector2i.ZERO,Vector2i(4,4),Vector2i(5,5),Vector2i(5,-2)]:
			g.hover_cell=c+offset
			g.mode_info()
			g.placement_requirements()
			h._update_shortage()
			h._update_mode_hud(.2)
			g._update_wire_hl(.2)
			await tree.process_frame
	for j in 8:await tree.process_frame
	f.hq.inv.add("stone",500)
	var initial=g.world.island_cells.size()
	for span in [1,2]:
		var tile=c+Vector2i(5,1 if span==1 else -2)
		check(g.cmd("shore_expand",{"cell":tile,"span":span})==true,"purchase "+str(span))
		check(g.cmd("shore_expand",{"cell":tile,"span":span})!=true,"duplicate")
	check(g.world.island_cells.size()==initial+5,"area")
	g.zone_pick=false
	h.close_all()
	print("QA expansion ",failures," windows ",h.windows.keys())
	for id in h.windows.keys():
		if id in ["building","npc"]:continue
		h.open(id)
		for j in 3:await tree.process_frame
		check(h.windows[id].visible,"window "+id)
		h.close_all()
	var images:={}
	for id in DB.data.items:
		var texture:=ModelLib.item_icon(id)
		if texture==null or texture.get_width()!=256 or texture.get_height()!=256:
			check(false,"icon "+id)
			continue
		var path:=texture.resource_path
		check(path==str(DB.item(id).get("icon","")) and not images.has(path),"icon "+id)
		images[path]=true
	print("QA icons ",images.size())
	g.flags.free_build=true
	var land=[]
	for y in range(-44,62):
		for x in range(-44,45):
			var cell=c+Vector2i(x,y)
			if not g.world.island_cells.has(cell):land.append(cell)
	g.island.change_land(land,[])
	var bp = g.blueprints
	bp.begin_select()
	bp.click(Vector2i(-999, 0))
	bp.update(Vector2i(-998, 0))
	check(bp.frame != null and bp.frame.visible, "blueprint selection at x=-999")
	bp.cancel()
	var belt_blueprint = {"items":[{"t":"belt","x":0,"z":0,"d":0,"cfg":{"held_inlet":3,"belt_in_side":3}}],"w":1,"h":1}
	for rotation in 4:
		var at = c+Vector2i(40,-42+rotation*3)
		check(bp.paste(belt_blueprint,at,rotation)==1,"paste corner "+str(rotation))
		var segment = f.building_at(at)
		var inlet = (3+rotation)%4
		check(segment!=null and segment.dir==rotation and segment.kind==1 and segment.cfg.get("held_inlet")==inlet and segment.cfg.get("belt_in_side")==inlet,"rotated belt inlet "+str(rotation))
		if segment!=null:f.remove(segment)
	check(belt_blueprint.items[0].cfg.held_inlet==3 and belt_blueprint.items[0].cfg.belt_in_side==3,"blueprint unchanged")
	print("QA blueprint rotations 4 failures=",failures)
	var n=0
	var placed=0
	var blocked=[]
	for id in DB.data.buildings:
		var tile=c+Vector2i(-40+n%17*5,6+floori(n/17.0)*5)
		n+=1
		if id=="water_pump":
			tile=c+Vector2i(-35,61)
		elif DB.building(id).get("behavior")=="miner" or id=="geothermal":
			var ore="iron_ore"
			if id.begins_with("oil"):ore="oil"
			elif id=="gas_extractor":ore="natural_gas"
			elif id in ["geothermal","magma_tap"]:ore="magma"
			for idx in g.world.deposits.size():
				if g.world.deposits[idx].item==ore:g.world.set_deposit(tile,idx)
		g.select_build(id)
		g.hover_cell=tile
		g.mode_info()
		g.mode_text()
		h._update_shortage()
		g.cancel_build()
		if id==f.hq.type or f.can_place(id,tile)!="":
			blocked.append(id)
			continue
		var b=f.place(id,tile,n%4)
		check(b!=null,id)
		h.open_building(b)
		h.close_all()
		placed+=1
	check(blocked==["sacrifice"],"unexpected placement restrictions")
	print("QA buildings ",n," placed ",placed," skipped ",blocked)
	for j in 4:await tree.process_frame
	f.loading=true
	var monitors=[]
	var buses=f.all.filter(func(b):return b.type=="main_bus")
	for r in 15:
		var p=c+Vector2i(-40+16*(r%5),-38+13*floori(r/5.0))
		var pos=p
		var horizontal=[]
		for d in 4:
			for j in (12 if d%2==0 else 4):
				var t="main_bus" if d==2 else "belt_mk5"
				if d==0 and j==3:t="splitter"
				if d==0 and j==9:t="merger"
				if d%2==0 and j in [5,7]:t="mole_junction"
				horizontal.append(f.place(t,pos,d))
				pos+=Factory.DIRS[d]
		horizontal.append(f.place("belt_mk5",p+Vector2i(3,-1),3))
		for x in range(3,10):
			horizontal.append(f.place("mole_junction" if x in [5,7] else "belt_mk5",p+Vector2i(x,-2),0 if x<9 else 1))
		horizontal.append(f.place("belt_mk5",p+Vector2i(9,-1),1))
		monitors.append_array([horizontal[3],horizontal[9],horizontal[6],horizontal[-1]])
		for i in horizontal.size():
			var b=horizontal[i]
			if b.beh!="belt":continue
			if b.type=="main_bus":
				buses.append(b)
				check(f.upgrade_target(b.type,b.cell)==null,"upgrade")
			f.reinforce(b,10)
			if i%4!=0:f.set_item(b,"iron_ore" if i%2 else "stone")
		pos=p+Vector2i(5,-4)
		for d in 4:
			for j in (2 if d%2==0 else 10):
				if f.building_at(pos)==null:
					var v=f.place("belt_mk5",pos,d)
					f.reinforce(v,10)
					if j%4!=0:f.set_item(v,"copper_ore")
					if d==1 and j==1:monitors.append(v)
				pos+=Factory.DIRS[d]
	f.loading=false
	# Pack a dead end, then complete the return path without removing cargo.
	var start=c+Vector2i(-35,-5)
	var last
	for j in 32:
		last=f.place("main_bus",start+Vector2i(j,0),0)
		buses.append(last)
		f.set_item(last,"log")
	check(g.cmd("place",{"type":"main_bus","cell":start,"dir":0})==null,"repeated bus placement")
	var expected=cargo(f)
	for j in 10:f._process(Factory.TICK)
	check(last.passed==0 and cargo(f)==expected,"blocked")
	var corner=start+Vector2i(32,0)
	for d in [1,2,3]:
		for j in (32 if d==2 else 2):
			buses.append(f.place("main_bus",corner,d))
			corner+=Factory.DIRS[d]
	monitors.append(last)
	print("QA start ",expected)
	for i in 150:
		if i%25==0:print("QA tick ",i," passed ",last.passed)
		f._process(Factory.TICK)
		check(cargo(f)==expected,"tick "+str(i))
	var passes=0
	for b in monitors:
		check(b.passed>0,"flow "+str(b.cell))
		passes+=b.passed
	print("QA flow ",passes," checks ",monitors.size()," cargo ",cargo(f))
	var saved=JSON.parse_string(JSON.stringify(g.save_dict()))
	for rec in saved.buildings:
		if rec.t=="main_bus":
			if not rec.has("bstate"):rec.bstate={}
			rec.bstate.belt_level=10
	DB.set_meta("qa66",{"items":expected,"buses":buses.size(),"errors":failures})
	DB.set_meta("new_game",{"save":saved})
	tree.reload_current_scene.call_deferred()
