extends RefCounted

# Ring around the industrial area. Each approach follows a clear row/column from open sea.
var slots:Dictionary={}
var damage:Dictionary={}
var events:Array=[]
var day:=-1
var pending:=0
var health_level:=-1
var rect:=Rect2()
var count:=-1
var defenses:=-1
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
		if not damage.has(c):
			labels[c].queue_free()
			labels.erase(c)
	for c in damage:
		if not labels.has(c):
			var mark:=Label3D.new()
			g.world.add_child(mark)
			mark.position=World.cell_to_world(c)+Vector3.UP*1.6
			mark.billboard=BaseMaterial3D.BILLBOARD_ENABLED
			mark.outline_size=9
			mark.pixel_size=.013
			mark.visibility_range_end=85
			labels[c]=mark
		var hp:=ceili(damage[c][0])
		labels[c].text="%d / 1000"%hp
		labels[c].modulate=Color.CORAL if hp<=500 else Color.GOLD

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
	for c in damage:result.append([c.x,c.y,damage[c][0],damage[c][1]])
	return result

func save(g)->Dictionary:
	var rows:=[]
	for id in slots:
		var s=slots[id]
		var e=s.mob
		if e==null or not e.alive:
			rows.append([id,s.until if e==null else g.brood.now()+.5])
		else:
			rows.append([id,0,s.phase,e.pos.x,e.pos.z,e.hp,e.maxhp,s.mode,s.cell.x,s.cell.y,s.dir,s.timer,s.gate.x,s.gate.z])
	var missing:=[]
	for c in lost:missing.append([c.x,c.y,lost[c]])
	for id in loaded:
		if not slots.has(id):rows.append(loaded[id])
	return {"shark_mode":shark_mode,"lost":missing,"rebuild":rebuild,"slots":rows,"day":day,"events":events.duplicate(),"pending":pending}

func restore(g,data):
	damage.clear()
	for r in data.get("coast_hp",[]):damage[Vector2i(r[0],r[1])]=[r[2],r[3]]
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
	for row in data.sea.slots:loaded[int(row[0])]=row

func bounds(g):
	var coast=g.island.shore
	var a:=World.cell_to_world(coast[0])
	var b:=a
	for c in coast:
		var p:=World.cell_to_world(c)
		a=a.min(p)
		b=b.max(p)
	rect=Rect2(a.x,a.z,b.x-a.x,b.z-a.z).grow(13.0)
	for turret in g.factory.turrets:
		var p:Vector3=turret.center()
		var r:float=float(turret.p("range",30))*(1.0+.1*(turret.lvl-1))+4.0
		rect=rect.merge(Rect2(p.x-r,p.z-r,2*r,2*r))
	count=g.world.island_cells.size()
	defenses=g.factory.rev

func ring(k:float)->Vector3:
	var t:=fposmod(k,4.0)
	var i:=floori(t)
	var corners:=[rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)]
	var p:Vector2=corners[i].lerp(corners[(i+1)%4],t-i)
	return Vector3(p.x,0,p.y)

func gate_phase(s)->float:
	var p:=World.cell_to_world(s.cell)
	var x:=clampf((p.x-rect.position.x)/rect.size.x,0,1)
	var z:=clampf((p.z-rect.position.y)/rect.size.y,0,1)
	return [1.0+z,3.0-x,4.0-z,x][s.dir]

func choose(g)->bool:
	var idle:=[]
	for s in slots.values():
		if s.mob!=null and s.mob.alive and s.mode==0:idle.append(s)
	if idle.is_empty():return false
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
		var reach:float=float(b.p("range",30))*(1.0+.1*(b.lvl-1))
		towers.append(b.center())
		ranges.append(reach*reach)
	var score:=INF
	var target:=Vector2i.ZERO
	var side:=-1
	for key in edges:
		var c:Vector2i=edges[key]
		if g.world.nest_cells.has(c) or g.factory.grid.get(c)==g.factory.hq:continue
		var point:=World.cell_to_world(c+Factory.DIRS[key.x])
		var risk:=float(damage.get(c,[1000])[0])+randf()*12
		for i in towers.size():
			if point.distance_squared_to(towers[i])<ranges[i]:risk+=1500.0
			if risk>=score:break
		if risk<score:
			score=risk
			target=c
			side=key.x
	if side<0:return false
	var chosen=idle[0]
	var best:=INF
	for s in idle:
		s.cell=target
		s.dir=side
		var dist:=absf(wrapf(gate_phase(s)-s.phase,-2,2))
		if dist<best:
			best=dist
			chosen=s
	chosen.mode=1
	chosen.timer=0.0
	g.notify(Lang.t("Акула атакует берег")+"  "+str(target),Color.CORAL)
	return true

func tier(g)->int:
	return 0 if g.day_n<50 else (1 if g.day_n<100 else (2 if g.day_n<150 else 3))

func spawn_one(g,s,row):
	var e=g.enemies.spawn("reef_shark",ring(s.phase))
	if e==null:return
	s.mob=e
	e.brood=false
	e.maxhp=[250,500,1000,1500][tier(g)]
	e.hp=e.maxhp
	if row.size()>2:
		s.phase=float(row[2])
		e.pos=Vector3(row[3],0,row[4])
		e.hp=row[5]
		e.maxhp=row[6]
		s.mode=int(row[7])
		s.cell=Vector2i(row[8],row[9])
		s.dir=int(row[10])
		s.timer=row[11]
		s.gate=Vector3(row[12],0,row[13])
	e.hunting=s.mode==2

func update(g,dt:float):
	if g.island.shore.is_empty() or Net.is_client():return
	repair_tick+=dt
	if repair_tick>=1.0:
		var pct:=Factory.auto_repair_pct(g.team_bonus("repair"))
		for c in damage.keys():
			var state=damage[c]
			state[1]=maxf(0,state[1]-repair_tick)
			if state[1]<=0:state[0]+=1000.0*pct/6000.0*repair_tick
			if state[0]>=1000 or not g.world.island_cells.has(c):damage.erase(c)
		rebuild_one(g,repair_tick)
		refresh_marks(g)
		repair_tick=0
	var total:int=clampi(floori((g.world.island_cells.size()-10)/20.0),0,50) if sharks_on(g) else 0
	if total==0 and slots.is_empty():return
	if count!=g.world.island_cells.size() or defenses!=g.factory.rev:bounds(g)
	var now:float=g.brood.now()
	if day!=g.day_n:
		day=g.day_n
		events.clear()
		pending=0
		for i in 5:events.append(randf_range(g.day_t,1.0))
		events.sort()
	while not events.is_empty() and events[0]<=g.day_t:
		pending+=1
		events.pop_front()
	for id in slots.keys():
		var s=slots[id]
		if s.mob!=null and not s.mob.alive:
			s.mob=null
			s.until=now+.5
			s.mode=0
		if id>=total and (total==0 or s.mode==0):
			if s.mob!=null:g.enemies.remove_silent(s.mob)
			s.mob=null
			if now>=s.until:slots.erase(id)
	for id in total:
		if slots.has(id) and slots[id].mob!=null:continue
		var row:Array=loaded.get(id,[])
		if not slots.has(id):
			slots[id]={"mob":null,"until":float(row[1]) if row.size()==2 else 0.0,"mode":0,"phase":fposmod(id*1.527864+.26,4.0),"dir":0,"cell":Vector2i.ZERO,"timer":0.0,"gate":Vector3.ZERO}
		var s=slots[id]
		if s.mob==null and s.until<=now:spawn_one(g,s,row)
		loaded.erase(id)
	if health_level!=tier(g):
		health_level=tier(g)
		var hp:float=[250,500,1000,1500][health_level]
		for s in slots.values():
			if s.mob!=null:
				s.mob.hp=hp*clampf(s.mob.hp/maxf(s.mob.maxhp,1),0,1)
				s.mob.maxhp=hp
	retry-=dt
	if pending>0 and retry<=0:
		if choose(g):pending-=1
		else:retry=1.0
	for s in slots.values():
		if s.mob!=null:swim(g,s,dt)

func swim(g,s,dt:float):
	var e=s.mob
	var step:=dt*8.0
	var dest:Vector3=e.pos
	if s.mode in [1,2] and not g.world.island_cells.has(s.cell):s.mode=3 if s.mode==2 else 0
	if s.mode<=1:
		var speed:=step/(rect.size.x if floori(s.phase)%2==0 else rect.size.y)
		if s.mode==0:s.phase=fposmod(s.phase+speed*.45,4.0)
		else:
			var gap:=wrapf(gate_phase(s)-s.phase,-2,2)
			s.phase=fposmod(s.phase+clampf(gap,-speed,speed),4.0)
			if absf(gap)<=speed:
				s.mode=2
				s.gate=ring(s.phase)
		dest=ring(s.phase)
		if e.pos.distance_to(dest)>step*3:e.pos=dest
	elif s.mode==2:
		var d:Vector2i=Factory.DIRS[s.dir]
		var c:Vector2i=s.cell
		var water:=c+d
		if g.world.island_cells.has(water):
			while g.world.island_cells.has(water):water+=d
			c=water-d
			if g.world.nest_cells.has(c) or g.factory.grid.get(c)==g.factory.hq:
				s.mode=3
				return
			s.cell=c
		dest=World.cell_to_world(water)
		s.timer-=dt
		if e.pos.distance_to(dest)<.2 and s.timer<=0:
			s.timer=1.5
			var hp:=float(damage.get(c,[1000])[0])-float([25,50,75,100][tier(g)])
			damage[c]=[hp,60.0]
			g.fx.dirt(World.cell_to_world(c),.5)
			if hp<=0:
				damage.erase(c)
				g.island.change_land([],[c])
				lost[c]=60.0
				g.fx.dirt(World.cell_to_world(c),1.6)
				g.island.sync([],[c])
				g.notify(Lang.t("Акула разрушила берег")+" "+str(c),Color.CORAL)
				s.mode=3
	else:
		dest=s.gate
		if e.pos.distance_to(dest)<.2:s.mode=0
	e.hunting=s.mode==2
	var v:Vector3=dest-e.pos
	if v.length_squared()>.00001:e.yaw=lerp_angle(e.yaw,atan2(-v.z,v.x),minf(1,dt*6))
	e.pos=e.pos.move_toward(dest,step)
	e.moving=true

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
