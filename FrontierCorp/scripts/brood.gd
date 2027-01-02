extends RefCounted

const FIRST := [0,10,30,100]
const BURST := [0,2,8,20]
const SWARM_CAP := 480
const TYPES := ["crawler","crawler","runner","crawler","spitter","crawler","drone"]
const SECONDS_PER_UNIT := {"stone":1.0,"concrete":2.0}
const DIR := [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]
const SIDE := ["восток","юг","запад","север"]
const FIELDS := ["max","quota","supply","hp","alive","span","strength","material","age","closed","cool","angered","batch","warned","rewarded","reserve"]
var sea=preload("res://scripts/shoal.gd").new()
var g
var w
var ships := []
var initialized := false
var clock := -1.0
var tick := 0.0
var wear_clock := -1
var wear_elapsed := 0.0
var repl := 0.0
var chosen := -1
var next_hit := {}
var coast_count:=-1
var last_count:=0
var last_fleet := ""
var last_alarm := ""
var next_launch := -1.0
var override_mode:=-1
var suspended_at:=-1.0

func _init(game):
	g=game

func now() -> float:
	return g.day_n+g.day_t

func active() -> bool:
	return g.module("monsters") and (override_mode==1 or (override_mode<0 and not g.enemies.peaceful()))

func set_enabled(on:bool):
	if Net.is_client() or not g.module("monsters"):return
	override_mode=1 if on else 0
	if not on:
		suspended_at=now()
	elif suspended_at>=0:
		var gap:=maxf(0,now()-suspended_at)
		for a in ships:a.next+=gap
		next_launch+=gap
		suspended_at=-1
	clock=now()
	for a in ships:a.node.visible=on
	if on and g.island!=null and ships.is_empty():
		w=g.world
		move_ships()
	sync(true)

func save() -> Dictionary:
	var data:=packet()
	data["sea"]=sea.save(g)
	data["swarm"]=[]
	for e in g.enemies.list:
		if e.alive and e.brood:
			data.swarm.append([e.type,e.pos.x,e.pos.z,e.hp,e.maxhp,e.dmg])
	return data

func packet() -> Dictionary:
	var fleet := []
	for a in ships:
		fleet.append([a.c.x,a.c.y,a.s,a.dir,a.next,a.waiting,a.remaining])
	var nests := []
	for n in g.world.nests:
		var record := {"x":n.cell.x,"z":n.cell.y}
		for k in FIELDS:record[k]=n.get(k)
		nests.append(record)
	return {"targets":sea.targets(),"bites":sea.stats(),"override":override_mode,"paused_at":suspended_at,"ships":fleet,"nests":nests,"stamp":clock,"init":initialized,"retry":next_launch}

func saved_quota(data:Dictionary, quota:int)->int:
	# Build 63 stored one fifth of the original material quota. Our saves
	# omit that tariff tag, so reloading cannot apply this conversion twice.
	return quota*5 if int(data.get("seal_tariff",1))==2 else quota

func restore(data: Dictionary):
	w=g.world
	if data.is_empty():return
	sea.restore(g,data)
	override_mode=int(data.get("override",-1))
	suspended_at=float(data.get("paused_at",-1))
	if not Net.is_client() and g.module("monsters"):
		for rec in data.get("swarm",[]):
			var e=g.enemies.spawn(str(rec[0]),Vector3(rec[1],0,rec[2]))
			if e:
				e.hp=float(rec[3])
				e.maxhp=float(rec[4])
				if rec.size()>5:e.dmg=float(rec[5])
				e.brood=true
	initialized=bool(data.init)
	clock=float(data.stamp)
	next_launch=float(data.get("retry",-1))
	for rec in data.nests:
		var c := Vector2i(int(rec.x),int(rec.z))
		var idx: int=w.nests.find_custom(func(n):return n.cell==c)
		if idx<0:
			idx=w.nests.size()
			w.add_nest(c)
			if idx>=w.nests.size():continue
		var n: Dictionary=w.nests[idx]
		for k in FIELDS:
			if rec.get(k)!=null:n[k]=rec[k]
		n.span=int(n.span)
		if g.day_n<50 and n.max>3000:
			n.hp=3000.0*float(n.hp)/float(n.max)
			n.max=3000.0
		n.supply=int(n.get("supply",0))
		if rec.get("quota")==null:n.erase("quota")
		else:n.quota=saved_quota(data,int(rec.quota))
		if not rec.has("quota") and (n.strength>0 or n.supply>0):
			n.quota=mini([0,1000,1500,2000][clampi(n.span,1,3)],price())
			if n.supply>=n.quota:
				n.reserve+=n.supply-n.quota
				n.supply=0
				n.strength=1.0
		n.batch=int(n.batch)
		n.reserve=int(n.reserve)
		draw_nest(n,idx)
	var sig := str(data.ships)
	if sig!=last_fleet:
		last_fleet=sig
		for a in ships:a.node.queue_free()
		ships.clear()
		for r in data.ships:
			var a := {"c":Vector2i(int(r[0]),int(r[1])),"s":int(r[2]),"dir":int(r[3]),"next":float(r[4]),"waiting":bool(r[5]),"remaining":int(r[6])}
			ships.append(a)
			draw_ship(a)
		if not ships.is_empty() and active():warning()
	for a in ships:a.node.visible=active()

var last_state:Dictionary={}
var refresh_at:=0
func sync(force:=false):
	if not Net.is_host():return
	var d:=packet()
	var stamp=d.stamp
	d.erase("stamp")
	if not force and Time.get_ticks_msec()<refresh_at and d==last_state:return
	refresh_at=Time.get_ticks_msec()+10000
	last_state=d.duplicate(true)
	d.stamp=stamp
	Net._self().rpc("brood_state",d)

func clear_site(c: Vector2i,ignore=null,spacing:=30) -> bool:
	for n in w.nests:
		if n.cell==c:return false
		if not n.closed and World.dist(n.pos,World.cell_to_world(c))<spacing*World.C:return false
	for b in ships:
		if b!=ignore and b.c.distance_squared_to(c)<spacing*spacing:return false
	return true

func seed_land():
	var rng:=RandomNumberGenerator.new()
	rng.seed=w.used_seed+2689
	for i in 450:
		if w.nests.size()>=clampi(w.W/32,2,24):break
		var c:=Vector2i(rng.randi_range(5,w.W-6),rng.randi_range(5,w.W-6))
		if c.distance_to(w.center)<30 or not clear_site(c):continue
		var ok:=true
		for q in w.field_cells(c-Vector2i.ONE,3):
			if w.water_at(q) or w.nodes.has(q) or w.deposit.has(q) or g.factory.grid.has(q):
				ok=false
				break
		if ok:w.add_nest(c)

func draw_ship(a: Dictionary):
	var node:=Node3D.new()
	w.add_child(node)
	a.node=node
	var rock:=MeshInstance3D.new()
	rock.mesh=ModelLib.unit_mesh("box",1,0,.16)
	rock.scale=Vector3(a.s*World.C,1.18,a.s*World.C)
	rock.position.y=-.61
	var mat:=StandardMaterial3D.new()
	mat.albedo_color=Color("#654039")
	rock.material_override=mat
	node.add_child(rock)
	var pit:=ModelLib.make_node("brood_nest",false,true)
	var queen:=ModelLib.make_node("brood_queen",false,true)
	node.add_child(pit)
	node.add_child(queen)
	queen.scale=Vector3.ONE*.65
	pit.scale=Vector3.ONE*.74
	# Identical beetles share the same mesh and material on each raft.
	var workers:=ModelLib.make_renderer("brood_worker",false,false,true)
	node.add_child(workers)
	for i in FIRST[a.s]:
		var angle:float=i*2.39996
		var radius:float=.61+(a.s-.65)*sqrt((i+.5)/FIRST[a.s])
		var at:=Vector3(cos(angle),0,sin(angle))*radius
		var pose:=Basis(Vector3.UP,-angle).scaled(Vector3.ONE*.18)
		workers.add(i,Transform3D(pose,at),1.,float(i)/FIRST[a.s])
	var sign:=label(node,2.4)
	a.sign=sign
	position_ship(a)

func label(parent:Node3D,y:float) -> Label3D:
	var l:=Label3D.new()
	parent.add_child(l)
	l.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	l.position.y=y
	l.font_size=32
	l.pixel_size=.012
	l.outline_size=8
	l.modulate=Color("#ffb261")
	return l

func position_ship(a:Dictionary):
	a.node.position=World.cell_to_world(a.c)+Vector3.UP*.76+Vector3(1,0,1)*(a.s-1)*World.C*.5
	a.sign.text=Lang.t("Рой %d×%d · %d жуков\n%s")%[a.s,a.s,FIRST[a.s],Lang.t("Ждёт места") if a.waiting else Lang.t("До берега: %d")%a.remaining]

func launch(spacing:=30):
	var dirs:=DIR.duplicate()
	dirs.shuffle()
	for a in ships:dirs.erase(DIR[a.dir])
	for d in dirs:
		var s:=1 if g.day_n<50 else (2 if g.day_n<100 else (3 if g.day_n<150 else randi_range(1,3)))
		var coast:Array=g.island.shore.duplicate()
		if coast.is_empty():return
		coast.shuffle()
		var edge:int=coast.map(func(c):return c.x*d.x+c.y*d.y).max()
		for p in coast:
			if p.x*d.x+p.y*d.y!=edge:continue
			var c:Vector2i=p+d*11+Vector2i(mini(d.x,0),mini(d.y,0))*(s-1)
			if not clear_site(c,null,spacing):continue
			var a:={"c":c,"s":s,"dir":DIR.find(d),"next":now()+1,"waiting":false,"remaining":10}
			ships.append(a)
			draw_ship(a)
			return

	if spacing==30:launch(4)

func warning():
	var threats:=[]
	for a in ships:threats.append(Lang.t("%s %d×%d · %d кл.")%[Lang.t(SIDE[a.dir]),a.s,a.s,a.remaining])
	var msg:=Lang.t("Острова роя")+": "+", ".join(threats)
	if threats.size() and msg!=last_alarm:
		g.notify(msg,Color.ORANGE)
		last_alarm=msg

func goal(a:Dictionary) -> Vector2i:
	var best:=2147483647
	var offset:=Vector2i.ZERO
	for p in g.island.shore:
		var t:Vector2i=p-a.c
		var v:=t-t.clamp(Vector2i.ZERO,Vector2i.ONE*(a.s-1))
		var dist:=absi(v.x)+absi(v.y)
		if dist<best:
			best=dist
			offset=v
	a.remaining=maxi(0,best-1)
	return offset

func move_ships():
	var arrived:=false
	var changed:bool=coast_count!=w.island_cells.size()
	coast_count=w.island_cells.size()
	for a in ships.duplicate():
		var due:bool=now()+.000001>=a.next
		if not due and not changed:continue
		if due:a.next+=1
		if a.next<now():a.next=now()+1
		var v:=goal(a)
		if not due and a.remaining>0:
			position_ship(a)
			continue
		var dx:=Vector2i(signi(v.x),0)
		var dy:=Vector2i(0,signi(v.y))
		var steps:=[dx,dy] if abs(v.x)>=abs(v.y) else [dy,dx]
		var moved:=false
		if a.remaining>0:
			for step in steps:
				if step==Vector2i.ZERO or not clear_site(a.c+step,a,4):continue
				a.c+=step
				moved=true
				break
		goal(a)
		if a.remaining==0 and clear_site(a.c,a,4):
			var land:Array=w.field_cells(a.c,a.s)
			if land.all(func(c):return w.water_at(c) and not g.factory.grid.has(c) and not g.factory.found.has(c)):
				g.island.change_land(land,[])
				g.island.sync(land,[])
				w.add_nest(a.c)
				g.fx.dirt(World.cell_to_world(a.c)+Vector3.UP*.8,float(a.s))
				var n:Dictionary=w.nests.back()
				n.span=a.s
				n.max=float(n.max)*[0.0,1.0,1.5,2.0][int(a.s)]*minf(1.5,1.0+maxi(0,g.day_n-150)*.002)
				n.hp=n.max
				for d in DIR:
					var src=g.factory.grid.get(a.c+d)
					if src!=null and src.beh=="belt" and src.item!="":g.factory._schedule(src,g.factory.tick_i+1)
				n.cool=2.0
				n["fresh"]=true
				hatch(n,FIRST[a.s])
				a.node.queue_free()
				ships.erase(a)
				arrived=true
				g.notify(Lang.t("Рой высадился! +%d клеток. Уничтожьте главную личинку.")%land.size(),Color.CORAL)
				continue
		if not moved and due:
			# Slide along a blocked coastline until the full footprint can dock.
			var tangent:Vector2i=DIR[(int(a.dir)+1)%4]
			var lateral:Vector2i=tangent*int(a.get("slide",1))
			var alt:Vector2i=a.c+lateral
			if clear_site(alt,a,4) and w.field_cells(alt,a.s).all(func(c):return w.water_at(c) and not g.factory.grid.has(c) and not g.factory.found.has(c)):
				a.c=alt
				goal(a)
				moved=true
			else:a.slide=-int(a.get("slide",1))
		if not moved and not a.waiting:g.notify("Рой ждёт у берега. Освободите место для логова или запечатайте старое.",Color.ORANGE)
		a.waiting=not moved
		position_ship(a)
		if a.remaining in [5,1]:warning()
	if g.day_n>=150 and last_count<150 and not ships.is_empty() and last_count>0:
		for j in maxi(0,randi_range(1,3)-ships.size()):launch()
		warning()
	last_count=g.day_n
	if ships.is_empty() and now()>=next_launch:
		for i in (randi_range(1,3) if g.day_n>=150 else 1):launch()
		next_launch=now()+1
		warning()
	elif arrived:
		var refill:=mini(3-ships.size(),randi_range(1,3)) if g.day_n>=150 else 1
		for j in refill:launch()
		warning()

func hatch(n:Dictionary,amount:int):
	var left:=mini(amount,SWARM_CAP-g.enemies.list.size())
	for i in maxi(left,0):
		var pos:Vector3=n.pos+Vector3.RIGHT.rotated(Vector3.UP,randf()*TAU)*randf_range(.15,.83)
		var e=g.enemies.spawn(TYPES.pick_random(),pos)
		if e:
			e.brood=true
			var evo:=clampf((g.day_n-1.0)/300.0,0.0,1.0)
			e.hp*=1.0+evo*.7
			e.maxhp=e.hp
			e.dmg*=1.0+evo*.35
	n.batch=0 # Do not bank missed reinforcements while at the population cap.

func draw_nest(n:Dictionary,idx:int):
	if n.closed:
		if not n.node.visible:return
		n.node.hide()
		for c in w.nest_cells.keys():
			if w.nest_cells[c]==idx:w.nest_cells.erase(c)
		return
	w.nest_cells[n.cell]=idx
	n.node.show()
	n.node.scale=Vector3.ONE
	n.core.visible=n.alive
	n.light.visible=n.alive
	n.seal.visible=n.strength>0
	if not n.has("sign"):n.sign=label(n.node,2.6 if w.ocean else 3.8)
	n.sign.text=(Lang.t("Личинка · %d / %d")%[ceili(n.hp),n.max] if n.alive else (Lang.t("Саркофаг · %d%% · %.1f/20 д.")%[ceili(n.strength*100),n.age] if n.strength>0 else Lang.t("Логово · закрыть")))
	if not n.alive and n.strength<=0 and n.get("supply",0)>0:
		n.sign.text="%s · %.1f%%"%[Lang.t("Доставлено"),100.0*n.supply/cost(n)]
	n.sign.modulate=Color.SALMON if n.alive or n.strength<=.5 else Color.AQUAMARINE

func down(n:Dictionary):
	w=g.world
	n.alive=false
	n.hp=0
	n.cool=2
	n.batch=0
	n.angered=true
	n.reserve=0
	if not n.rewarded:
		n.rewarded=true
		g.add_credits(400)
		g.add_xp(50)
	g.notify("Личинка погибла. Нажмите на логово и установите саркофаг.",Color.GOLD)
	draw_nest(n,w.nests.find(n))
	sync(true)

func price()->int:
	return 250 if g.day_n<50 else (1000 if g.day_n<=150 else 10000)

func cost(n:Dictionary)->int:
	return int(n.get("quota",price()))

func contribute(n:Dictionary,item:String,amount:int):
	n.quota=cost(n)
	n.material=item
	n.supply=int(n.get("supply",0))+amount
	if n.supply>=n.quota:
		n.supply=0
		n.strength=1.0

func finish(n:Dictionary):
	if n.closed:return
	n.closed=true
	if n.reserve>0:g.factory.refund({n.material:n.reserve})
	n.reserve=0
	draw_nest(n,w.nests.find(n))
	g.notify("Логово запечатано навсегда.",Color.AQUAMARINE)
	sync(true)
	if g.victory_mode()=="nests" and w.nests.all(func(x):return x.closed):g.win()

func feed(cell:Vector2i,item:String)->bool:
	var n:Dictionary=g.world.nests[g.world.nest_cells[cell]]
	if n.alive or n.closed or not item in SECONDS_PER_UNIT or (n.material!="" and item!=n.material):return false
	var cap:=cost(n)
	if n.strength<=0:
		contribute(n,item,1)
		return true
	if n.reserve>=cap:return false
	n.reserve+=1
	return true

func advance(n:Dictionary,days:float,seconds:float,real_seconds:float):
	if n.closed:return
	if n.get("fresh",false):
		n.erase("fresh")
		return
	if n.strength>0:
		var duration:float=SECONDS_PER_UNIT[n.material]
		var cap:=cost(n)
		# Only charge the fraction before permanent closure, even on a long frame.
		var fraction:=clampf((20.0-n.age)/days,0.0,1.0) if days>0 else 1.0
		var worn:float=real_seconds*fraction/(duration*cap)
		var spent:=mini(n.reserve,floori(worn*cap+.00001))
		n.reserve-=spent
		n.strength-=worn-float(spent)/cap
		if n.reserve>0:
			var top:=mini(n.reserve,floori((1.0-n.strength)*cap+.00001))
			n.strength+=float(top)/cap
			n.reserve-=top
		n.age+=days
		if n.age>=19.999999 and n.strength>=-.000001:
			finish(n)
			return
		if n.strength<=.500001 and not n.warned:
			g.notify("Саркофаг повреждён. Жуки прорываются!",Color.SALMON)
			n.warned=true
		if n.strength<=.000001:
			n.strength=0.0
			n.age=0.0
			n.material=""
			n.erase("quota")
			n.alive=true
			n.hp=n.max
			n.warned=false
			g.notify("Саркофаг разрушен! Личинка возродилась.",Color.SALMON)
	var near:bool=w.ocean or n.angered or (not g.strategy and g.near_any_hero(n.pos)<World.C*15)
	if not near and g.strategy:near=World.dist(n.pos,g.hover_point)<World.C*12
	if not near and n.get("factory_rev",-1)!=g.factory.rev:
		n["factory_rev"]=g.factory.rev
		for building in g.factory.all:
			if World.dist(n.pos,building.center())<World.C*12:
				n.angered=true
				break
	if n.strength<=.500001 and (near or n.angered or not n.alive):
		n.cool-=seconds
		if n.cool<=.000001:
			n.cool=maxf(-.19,n.cool)+(2.0 if n.alive else (12.0 if n.strength>0 else 6.0))
			n.batch=0
			hatch(n,BURST[n.span] if n.alive else 2)
	if n.strength>.500001:n.warned=false

func update(dt:float):
	w=g.world
	if Net.is_client():return
	if g.island!=null:sea.update(g,dt)
	if not active():
		if Net.is_host():
			repl+=dt
			if repl>=1:
				repl=0
				sync()
		clock=now()
		wear_clock=-1
		return
	var stamp:=Time.get_ticks_usec()
	if wear_clock>=0:wear_elapsed+=float(stamp-wear_clock)*.000001
	wear_clock=stamp
	tick+=dt
	if tick<.2 and wear_elapsed<.2:return
	var elapsed:=tick
	tick=0
	var days:=maxf(0,now()-clock) if clock>=0 else 0.0
	clock=now()
	if not initialized:
		initialized=true
		if not w.ocean and w.nests.is_empty():seed_land()
	if w.ocean:move_ships()
	for i in w.nests.size():
		var n:Dictionary=w.nests[i]
		advance(n,days,elapsed,wear_elapsed)
		if not n.closed:draw_nest(n,i)
	wear_elapsed=0.0
	repl+=elapsed
	if repl>=1:
		repl=0
		sync()

func click() -> bool:
	w=g.world
	var c:Vector2i=g.hover_cell
	var index:int=w.nest_cells.get(c,-1)
	if index>=0 and not w.nests[index].alive:
		if not g.strategy and World.dist(g.player.position,w.nests[index].pos)>12:
			g.notify("Подойдите к логову.",Color.ORANGE)
			return true
		chosen=index
		if not g.hud.windows.has("brood"):g.hud._win("brood","Логово роя",524,panel)
		g.hud.open("brood")
		return true
	if g.strategy:
		if index>=0:
			g.cmd("hive_hit",{"cell":c})
			return true
		var e=g.enemies.nearest(g.hover_point,1.55)
		if e:
			g.cmd("hive_hit",{"cell":World.world_to_cell(e.pos),"mob":true,"x":e.pos.x,"z":e.pos.z})
			return true
	return false

func command(action:String,a:Dictionary):
	w=g.world
	if action=="buy_point":
		if g.credits<50000 or not g.factory.all.any(func(x):return x.type=="research_lab" and not x.dead):return false
		g.credits-=50000
		g.tech.research+=1
		return true
	var i:int=w.nest_cells.get(a.get("cell"),-1)
	if action=="hive_hit":
		if not g.strategy:return false
		var peer:int=Net._self().actor if Net.active() else 0
		var ms:=Time.get_ticks_msec()
		if next_hit.get(peer,0)>ms:return false
		next_hit[peer]=ms+125
		if a.get("mob",false):
			var e=g.enemies.nearest(Vector3(float(a.x),0,float(a.z)),2.5)
			if not e:return false
			g.enemies.hit(e,35,true)
			return true
		if i<0 or not w.nests[i].alive:return false
		g.damage_nest(w.nests[i],65)
		return true
	if i<0:return false
	var n:Dictionary=w.nests[i]
	if n.alive or n.closed or (not g.strategy and World.dist(g.player.position,n.pos)>12):return false
	var m:=str(a.get("material",""))
	if m=="close":
		if n.age<19.999999 or n.strength<=0:return false
		finish(n)
		return true
	elif m in SECONDS_PER_UNIT:
		if n.material!="" and n.material!=m:return false
		var cap:=cost(n)
		var repair_need:=ceili((1.0-n.strength)*cap-.000001)
		var amount:=mini(cap-int(n.get("supply",0)),g.factory.available(m))
		if n.strength>0:amount=mini(cap-n.reserve+repair_need,mini(cap,g.factory.available(m)))
		if amount<=0:
			g.notify("%s · %d / %d"%[DB.item_name(m),g.factory.available(m),cap],Color.ORANGE)
			return false
		g.factory.pay({m:amount})
		if n.strength<=0:
			contribute(n,m,amount)
		else:
			var repair:=mini(amount,repair_need)
			n.strength=minf(1.0,n.strength+float(repair)/cap)
			n.reserve+=amount-repair
	else:return false
	draw_nest(n,i)
	sync(true)
	return true

func panel():
	var window=g.hud.windows.brood
	if chosen<0 or chosen>=w.nests.size() or w.nests[chosen].alive or w.nests[chosen].closed:
		g.hud.close("brood")
		return
	var n:Dictionary=w.nests[chosen]
	var key:=str([chosen,n.material,n.strength>0,cost(n)])
	if window.get_meta("brood_key","")!=key:
		window.set_meta("brood_key",key)
		var v=window.body
		UI.clear(v)
		v.add_child(UI.section("Саркофаг"))
		window.set_meta("meter",UI.bar(v,UI.GOOD,14))
		var details:=UI.label("",15)
		v.add_child(details)
		window.set_meta("details",details)
		v.add_child(UI.small("При 50% прочности и ниже вырываются жуки. При разрушении возвращается личинка. Запас расходуется на автоматический ремонт."))
		var site:Vector2i=n.cell
		for mat in SECONDS_PER_UNIT:
			if n.material!="" and n.material!=mat:continue
			var text:=DB.item_name(mat)+" · "+(str(cost(n)) if n.strength<=0 else Lang.t("Ремонт и запас · до %d")%cost(n))+" · "+Lang.t("1 шт. / %d с")%int(SECONDS_PER_UNIT[mat])
			v.add_child(UI.button(text,func():g.cmd("hive_cover",{"cell":site,"material":mat})))
		v.add_child(UI.small("Лента → логово · установка и ремонт. Через 20 суток закроется само."))
	window.get_meta("meter").value=100*n.strength
	window.get_meta("details").text=Lang.t("Прочность %.1f%%   ·   Резерв %d   ·   %.2f / 20 д.\nКамень %d   ·   Бетон %d")%[100*n.strength,n.reserve,n.age,g.factory.available("stone"),g.factory.available("concrete")]
	if n.strength<=0:
		var progress:=100.0*int(n.get("supply",0))/cost(n)
		window.get_meta("meter").value=progress
		window.get_meta("details").text="%s %d / %d · %.1f%%\n%s %d   ·   %s %d"%[Lang.t("Доставлено"),n.get("supply",0),cost(n),progress,DB.item_name("stone"),g.factory.available("stone"),DB.item_name("concrete"),g.factory.available("concrete")]

func overview():
	var box=g.hud.windows.hives.body
	var rows:=[]
	for n in g.world.nests:
		if not n.closed:rows.append(n)
	if box.get_child_count()==0:
		box.add_child(UI.title(Lang.t("Логова роя"),16))
		box.add_child(UI.vbox(8))
		if g.island!=null:
			box.add_child(UI.label("",15,UI.ACCENT))
			box.add_child(UI.rich(Lang.t("Красный знак на карте — атака акулы. Жёлтое кольцо — остров роя.")))
			box.add_child(UI.rich(Lang.t("После гибели личинки подведите ленту с бетоном или камнем. Поддерживайте саркофаг 20 суток.")))
			if not Net.is_client():
				var opt:=CheckBox.new()
				opt.text=Lang.t("Восстанавливать берег из запасов штаба")
				opt.button_pressed=sea.rebuild
				opt.toggled.connect(func(on):sea.rebuild=on)
				box.add_child(opt)
				box.add_child(UI.rich(Lang.t("Через минуту после атаки списывается цена клетки. Здания нужно отстроить заново.")))
	if g.island!=null:
		box.get_child(2).text=Lang.t("Атакуют %d · вцепились %d")%[sea.targets().size(),sea.bites.size()]
		if not Net.is_client():box.get_child(2).text+="   "+Lang.t("Потеряно %d")%sea.lost.size()
	var list=box.get_child(1)
	box.get_child(0).text=Lang.t("Нет активных логов") if rows.is_empty() else Lang.t("Логова роя")+" · "+str(rows.size())
	while list.get_child_count()>rows.size():
		var old=list.get_child(-1)
		list.remove_child(old)
		old.queue_free()
	for i in rows.size():
		var n=rows[i]
		var sealed:bool=n.strength>0
		var stage:=0 if n.alive else (2 if sealed else 1)
		if i>=list.get_child_count():
			var card:=UI.panel(.84)
			list.add_child(card)
			var column:=UI.vbox(4)
			card.add_child(column)
			column.add_child(UI.label("",15,UI.ACCENT))
			column.add_child(UI.rich("",14))
			UI.bar(column,Color.AQUAMARINE,7)
		var body=list.get_child(i).get_child(0)
		body.get_child(0).text="%s   ·   %d×%d"%[n.cell,n.span,n.span]
		var status:String
		var ratio:float
		if stage==0:
			status=Lang.t("Личинка · %d / %d")%[ceili(n.hp),n.max]
			ratio=float(n.hp)/maxf(1,n.max)
		elif stage==1:
			status="%s   %d / %d"%[Lang.t("Доставлено"),n.get("supply",0),cost(n)]
			ratio=float(n.get("supply",0))/cost(n)
		else:
			status="%s · %.1f%%   ·   "%[Lang.t(DB.item_name(n.material)),100*n.strength]+Lang.t("Резерв %d / %d · осталось %.1f сут.")%[n.reserve,cost(n),maxf(0,20-n.age)]
			ratio=n.strength
		body.get_child(1).text=status
		var meter=body.get_child(2)
		meter.value=100*ratio
		meter.modulate=Color(1.7,.45,.4) if stage==0 or (stage==2 and ratio<=.5) else Color.WHITE
