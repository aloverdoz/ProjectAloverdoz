extends RefCounted

const LIMIT:=5
const BITE_TIME:=10.0
const SPEED:=8.0
var slots:Dictionary={}
var bites:Dictionary={}
var events:Array=[]
var day:=-1
var pending:=0
var repair_tick:=0.0
var loaded:Dictionary={}
var shark_mode:=-1
func sharks_on(g)->bool:
	return shark_mode==1 or (shark_mode<0 and g.brood.active())

func toggle_sharks(g,on:bool):
	if Net.is_client():return
	shark_mode=1 if on else 0
	if not on:
		events.clear()
		pending=0
		loaded.clear()
		bites.clear()
		refresh_marks(g)
		for id in slots:
			var s=slots[id]
			if s.mob!=null and s.mob.alive:g.enemies.remove_silent(s.mob)
			s.mob=null
			s.mode=0
	else:
		day=-1
	g.brood.sync(true)

var rebuild:=false
var lost:Dictionary={}
var labels:Dictionary={}
var remote_targets:Array=[]
var retry:=0.0

func targets()->Array:
	if Net.is_client():return remote_targets
	var result:=[]
	for id in slots:
		var s=slots[id]
		if s.mode in [1,2] and s.mob!=null and s.mob.alive:result.append([s.cell.x,s.cell.y])
	return result

func refresh_marks(g):
	if DisplayServer.get_name()=="headless":return
	for c in labels.keys():
		if not bites.has(c):
			labels[c].queue_free()
			labels.erase(c)
	for c in bites:
		if not labels.has(c):
			var mark:=Label3D.new()
			g.world.add_child(mark)
			mark.position=World.cell_to_world(c)+Vector3.UP*1.6
			mark.billboard=BaseMaterial3D.BILLBOARD_ENABLED
			mark.outline_size=9
			mark.pixel_size=.013
			mark.visibility_range_end=85
			labels[c]=mark
		var remaining:=ceili(bites[c])
		labels[c].text=Lang.t("Акула · до разрушения %d с")%remaining
		labels[c].modulate=Color.CORAL if remaining<=3 else Color.GOLD

func rebuild_one(g,elapsed:float):
	if lost.is_empty():return
	for c in lost:lost[c]=maxf(0,lost[c]-elapsed)
	if not rebuild or g.factory.hq==null:return
	var stock=g.factory.hq.inv
	for c in lost.keys():
		if lost[c]>0 or g.island.parcel(c).is_empty():continue
		var price:Dictionary=g.island.parcel_price(c,1)
		var enough:=true
		for k in price:
			if stock.count(k)<int(price[k]):enough=false
		if not enough:continue
		for k in price:stock.remove(k,int(price[k]))
		g.island.change_land([c],[])
		g.island.sync([c],[])
		break

func stats()->Array:
	var result:=[]
	for c in bites:result.append([c.x,c.y,bites[c]])
	return result

func save(g)->Dictionary:
	var rows:=[]
	for id in slots:
		var s=slots[id]
		var e=s.mob
		if e==null or not e.alive:
			rows.append([id,s.until if e==null else g.brood.now()+.5])
		else:
			rows.append([id,0,1,e.pos.x,e.pos.z,e.hp,e.maxhp,s.mode,s.cell.x,s.cell.y,s.dir,s.timer,s.gate.x,s.gate.z])
	var missing:=[]
	for c in lost:missing.append([c.x,c.y,lost[c]])
	for id in loaded:
		if not slots.has(id):rows.append(loaded[id])
	return {"bite_version":1,"shark_mode":shark_mode,"lost":missing,"rebuild":rebuild,"slots":rows,"day":day,"events":events.duplicate(),"pending":pending}

func restore(g,data):
	bites.clear()
	for r in data.get("bites",[]):bites[Vector2i(r[0],r[1])]=float(r[2])
	remote_targets=data.get("targets",[])
	refresh_marks(g)
	if Net.is_client() or not data.has("sea"):return
	shark_mode=int(data.sea.get("shark_mode",-1))
	rebuild=data.sea.get("rebuild",false)
	lost.clear()
	for r in data.sea.get("lost",[]):lost[Vector2i(r[0],r[1])]=float(r[2])
	day=int(data.sea.day)
	events=data.sea.events.duplicate()
	pending=int(data.sea.pending)
	for row in data.sea.slots:
		var id:=int(row[0])
		if id<0 or id>=LIMIT:continue
		if row.size()==2 or data.sea.get("bite_version",0)==1:loaded[id]=row
		# Old saves had up to 50 patrolling sharks. Keep only actual attacks.
		elif row.size()>=14 and int(row[7]) in [1,2]:
			row[2]=0
			row[7]=1
			row[11]=BITE_TIME
			loaded[id]=row

func gate(g,c:Vector2i,d:Vector2i)->Vector3:
	var water:=c+d*(World.WATER_MARGIN+1)
	while g.world.visible_ocean(water):water+=d
	return World.cell_to_world(water+d*2)

func choose(g)->bool:
	var idle=null
	var reserved:={}
	for id in slots:
		var s=slots[id]
		if s.mob!=null:
			if s.mode!=3:reserved[s.cell]=true
		elif s.until<=g.brood.now() and idle==null:idle=s
	if idle==null:return false
	var edges:={}
	for c in g.island.shore:
		for i in 4:
			var d:Vector2i=Factory.DIRS[i]
			var key:=Vector2i(i,c.x if d.x==0 else c.y)
			if not edges.has(key) or (c.x-edges[key].x)*d.x+(c.y-edges[key].y)*d.y>0:edges[key]=c
	var towers:Array[Vector3]=[]
	var ranges:PackedFloat32Array=[]
	for b in g.factory.turrets:
		if b.dead or b.hp<=0 or g.factory.sat_c(b)<.3:continue
		var ammo:String=b.p("ammo","")
		if ammo!="":
			var mag=b.inv if b.inv!=null else (g.factory.hq.inv if g.factory.hq!=null else null)
			if mag==null or mag.count(ammo)<=0:continue
		var reach:float=float(b.p("range",30))*(1.0+.1*(b.lvl-1))
		towers.append(b.center()+Vector3.UP*1.45)
		ranges.append(reach*reach)
	var score:=INF
	var target:=Vector2i.ZERO
	var side:=-1
	for key in edges:
		var c:Vector2i=edges[key]
		if reserved.has(c) or not valid_target(g,c):continue
		var point:=World.cell_to_world(c+Factory.DIRS[key.x])
		var risk:=randf()
		for i in towers.size():
			if point.distance_squared_to(towers[i])<ranges[i]:risk+=1.0
			if risk>=score:break
		if risk<score:
			score=risk
			target=c
			side=key.x
	if side<0:return false
	idle.cell=target
	idle.dir=side
	idle.timer=BITE_TIME
	idle.mode=1
	if not spawn_one(g,idle,[]):return false
	g.notify(Lang.t("Акула атакует берег")+"  "+str(target),Color.CORAL)
	return true

func valid_target(g,c:Vector2i)->bool:
	return g.world.island_cells.has(c) and not g.world.nest_cells.has(c) and (g.factory.hq==null or g.factory.grid.get(c)!=g.factory.hq)

func spawn_one(g,s,row:Array)->bool:
	if row.size()>=14:
		s.cell=Vector2i(row[8],row[9])
		s.dir=int(row[10])
		s.mode=int(row[7])
		s.timer=clampf(float(row[11]),0,BITE_TIME)
	var d:Vector2i=Factory.DIRS[s.dir]
	s.gate=gate(g,s.cell,d)
	var pos:Vector3=s.gate
	if row.size()>=14 and (s.mode!=1 or int(row[2])==1):pos=Vector3(row[3],0,row[4])
	var e=g.enemies.spawn("reef_shark",pos)
	if e==null:return false
	s.mob=e
	e.brood=false
	e.yaw=atan2(float(d.y),float(-d.x))
	e.maxhp=250 if g.day_n<50 else (500 if g.day_n<100 else (1000 if g.day_n<150 else 1500))
	e.hp=e.maxhp if row.size()<14 else minf(e.maxhp,float(row[5]))
	e.hunting=s.mode!=3
	return true

func update(g,dt:float):
	if g.island.shore.is_empty() or Net.is_client():return
	repair_tick+=dt
	if repair_tick>=1.0:
		rebuild_one(g,repair_tick)
		refresh_marks(g)
		repair_tick=0
	var total:=clampi(floori((g.world.island_cells.size()-10)/20.0),0,LIMIT) if sharks_on(g) else 0
	var now:float=g.brood.now()
	if total==0:
		for id in slots:
			var s=slots[id]
			if s.mob!=null and s.mob.alive:g.enemies.remove_silent(s.mob)
		slots.clear()
		loaded.clear()
		bites.clear()
		return
	if day!=g.day_n:
		day=g.day_n
		events.clear()
		pending=0
		for i in 5:events.append(randf_range(g.day_t,1.0))
		events.sort()
	while not events.is_empty() and events[0]<=g.day_t:
		pending+=1
		events.pop_front()
	for id in LIMIT:
		if id>=total and not slots.has(id):continue
		if not slots.has(id):
			var row:Array=loaded.get(id,[])
			var fresh:={"mob":null,"until":float(row[1]) if row.size()==2 else 0.0,"mode":0,"dir":0,"cell":Vector2i.ZERO,"timer":BITE_TIME,"gate":Vector3.ZERO}
			slots[id]=fresh
			if row.size()>=14:spawn_one(g,fresh,row)
			loaded.erase(id)
		var s=slots[id]
		if s.mob!=null and not s.mob.alive:
			bites.erase(s.cell)
			s.mob=null
			s.until=now+.5
			s.mode=0
			refresh_marks(g)
		if id>=total and s.mob==null and s.until<=now:slots.erase(id)
	retry-=dt
	while pending>0 and retry<=0:
		if choose(g):pending-=1
		else:retry=1.0
	for id in slots:
		var s=slots[id]
		if s.mob!=null:swim(g,s,dt)

func swim(g,s,dt:float):
	var e=s.mob
	var d:Vector2i=Factory.DIRS[s.dir]
	var c:Vector2i=s.cell
	var water:=c+d
	if s.mode!=3 and (not valid_target(g,c) or g.world.island_cells.has(water)):
		bites.erase(c)
		s.mode=3
		refresh_marks(g)
	var dest:Vector3=s.gate if s.mode==3 else World.cell_to_world(water)
	var delta:Vector3=dest-e.pos
	if delta.length_squared()>.00001:e.yaw=lerp_angle(e.yaw,atan2(-delta.z,delta.x),minf(1,dt*6))
	e.pos=e.pos.move_toward(dest,SPEED*dt)
	e.moving=e.pos!=dest
	if s.mode==3:
		e.hunting=false
		if e.pos==dest:
			if g.world.visible_ocean(World.world_to_cell(e.pos)):
				s.gate=gate(g,c,d)
				return
			g.enemies.remove_silent(e)
			s.mob=null
			s.mode=0
		return
	if e.moving:return
	if s.mode==1:
		s.mode=2
		dt=maxf(0,dt-delta.length()/SPEED)
	var before:=ceili(s.timer)
	s.timer=maxf(0,s.timer-dt)
	var changed:=not bites.has(c) or before!=ceili(s.timer)
	bites[c]=s.timer
	if changed:
		g.fx.dirt(World.cell_to_world(c),.5)
		refresh_marks(g)
	if s.timer<=.00001:
		bites.erase(c)
		s.mode=3
		e.hunting=false
		g.island.change_land([],[c])
		lost[c]=60.0
		g.fx.dirt(World.cell_to_world(c),1.6)
		g.island.sync([],[c])
		g.notify(Lang.t("Акула разрушила берег")+" "+str(c),Color.CORAL)
		refresh_marks(g)

# One streamlined, countershaded mesh shared by all sharks. Local +X is the nose.
static func skin()->PartRenderer:
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tri:=func(a:Vector3,b:Vector3,c:Vector3,color:Color):
		var n:=(b-a).cross(c-a).normalized()
		for p in [a,b,c]:
			st.set_color(color)
			st.set_normal(n)
			st.add_vertex(p)
	var back:=Color("#305875")
	var flank:=Color("#779aa9")
	var belly:=Color("#e2f0ed")
	var rows:=[]
	for v in [[-2.0,.07,.095],[-1.62,.105,.14],[-1.02,.24,.25],[-.38,.36,.38],[.22,.45,.43],[.78,.41,.37],[1.16,.33,.23],[1.48,.18,.115],[1.61,.01,.015]]:
		var ring_pts:=[]
		for j in 18:ring_pts.append(Vector3(v[0],v[2]*cos(TAU*j/18.0),v[1]*sin(TAU*j/18.0)))
		rows.append(ring_pts)
	for i in rows.size()-1:
		for j in 18:
			var k:=(j+1)%18
			var h:=cos(TAU*(j+.5)/18)
			var col:=belly if h<-.22 else back.lerp(flank,clampf(1-h,0,1))
			tri.call(rows[i][j],rows[i][k],rows[i+1][j],col)
			tri.call(rows[i][k],rows[i+1][k],rows[i+1][j],col)
	var fin:=func(a:Vector3,b:Vector3,c:Vector3,offset:Vector3):
		var m:=a.lerp(b,.55).lerp(c,.16)
		for s in [-1,1]:
			tri.call(a,b,m+offset*s,back)
			tri.call(b,c,m+offset*s,flank)
			tri.call(c,a,m+offset*s,back)
	fin.call(Vector3(.15,.32,0),Vector3(-.57,.31,0),Vector3(-.59,1.14,0),Vector3(0,0,.082))
	fin.call(Vector3(-1.72,.04,0),Vector3(-2,-.07,0),Vector3(-2.51,.85,0),Vector3(0,0,.06))
	fin.call(Vector3(-1.78,-.03,0),Vector3(-2,.06,0),Vector3(-2.3,-.55,0),Vector3(0,0,.05))
	for s in [-1,1]:
		fin.call(Vector3(.62,-.06,.37*s),Vector3(.04,-.15,.35*s),Vector3(-.57,-.27,1.24*s),Vector3(0,.05,0))
		fin.call(Vector3(-.82,-.1,.2*s),Vector3(-1.09,-.1,.17*s),Vector3(-1.25,-.11,.53*s),Vector3(0,.03,0))
		for j in 4:
			var x:=.56+.07*j
			tri.call(Vector3(x,.13,.42*s),Vector3(x-.04,-.17,.399*s),Vector3(x+.034,.1,.423*s),Color("#142d42"))
		fin.call(Vector3(1,.08,.352*s),Vector3(1.15,.08,.322*s),Vector3(1.07,-.04,.375*s),Vector3(0,.03,0))
		tri.call(Vector3(1.02,.1,.358*s),Vector3(1.15,.06,.345*s),Vector3(1.07,-.025,.39*s),Color("#09121e"))
	var sha:=Shader.new()
	sha.code="""shader_type spatial;
render_mode cull_disabled;
void vertex(){
 float wave=TIME*5.2+float(INSTANCE_ID)*1.77;
 float bend=clamp((0.55-VERTEX.x)/3.,0.,1.);
 VERTEX.z+=.48*bend*bend*sin(wave+VERTEX.x*1.7);
 VERTEX.y+=.045*sin(wave*.45)+.11;
}
void fragment(){
 ALBEDO=COLOR.rgb;
 ROUGHNESS=.29;
 if(!FRONT_FACING) NORMAL=-NORMAL;
}"""
	var mat:=ShaderMaterial.new()
	mat.shader=sha
	var r:=PartRenderer.new()
	r.add_part(st.commit(),mat,Transform3D.IDENTITY,Color.WHITE,false,false)
	return r
