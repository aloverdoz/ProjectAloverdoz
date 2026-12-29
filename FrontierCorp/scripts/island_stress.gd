extends RefCounted

# A separate Ocean test, never invoked during regular play.
static func run(g):
	var f:Factory=g.factory
	var center:Vector2i=g.world.center
	var quick:bool="--quick" in OS.get_cmdline_user_args()
	var cells=[]
	for z in range(-34,35) if quick else range(-122,123):
		for x in range(-34,35) if quick else range(-79,80):
			var c=center+Vector2i(x,z)
			if not g.world.island_cells.has(c):cells.append(c)
	g.island.change_land(cells,[])
	f.loading=true
	var start=f.all.size()
	var ids=["assembler","smelter","chest","solar","generator","workshop","battery_block","furnace"]
	var n:=0
	var groups=[]
	var bus=[]
	var loads=[]
	for band in (2 if quick else 10):
		var z=(-29 if quick else -118)+band*24
		for row in (0 if quick else 7):
			for col in 72:
				var p=center+Vector2i(col*2-72,z+8+2*row)
				if n>=5000 or (p-center).length()<6:continue
				f.place(ids[(col+row+band)%ids.size()],p,1)
				n+=1
		for j in (4 if quick else 10):
			var origin=center+Vector2i((-30 if quick else -75)+j*15,z+2)
			if not quick and (origin.y-center.y)<6 and origin.y>=center.y-7 and j in [4,5]:continue
			# Two paths from x=3 to x=9 with a shared return.
			var path=[]
			for x in 12:
				path.append(f.place("splitter" if x==3 else ("merger" if x==9 else "belt_mk5"),origin+Vector2i(x,0),0))
			var c=origin+Vector2i(12,0)
			for d in [1,2,3]:
				for i in (12 if d==2 else 4):
					path.append(f.place("belt_mk5",c,d))
					c+=Factory.DIRS[d]
			path.append(f.place("belt_mk5",origin+Vector2i(3,-1),3))
			for x in range(3,10):
				path.append(f.place("belt_mk5",origin+Vector2i(x,-2),0 if x<9 else 1))
			path.append(f.place("belt_mk5",origin+Vector2i(9,-1),1))
			groups.append([path[3],path[9],path[5],path[-1]])
			for i in path.size():
				var b=path[i]
				if b.beh=="belt":
					f.reinforce(b,10)
					if i%2==0:loads.append(b)
	var corner=center-(Vector2i(32,32) if quick else Vector2i(78,121))
	for d in 4:
		for i in (64 if quick else (156 if d%2==0 else 242)):
			var b=f.place("main_bus",corner,d)
			f.reinforce(b,10)
			if bus.size()%2==0:loads.append(b)
			bus.append(b)
			corner+=Factory.DIRS[d]
	f.loading=false
	for i in loads.size():f.set_item(loads[i],"copper_ore" if i%3==0 else "iron_ore")
	print("STRESS buildings=",n," routes=",groups.size()," bus=",bus.size()," mk5=",f.belts.size()-bus.size()," total=",f.all.size()," initial=",start," cargo=",f.items_on_belts," periods=",bus[0].period," ",loads[0].period)
	g.flags["no_waves"]=true
	g.player.position=World.cell_to_world(center+Vector2i(0,105))
	g.cam_focus=g.player.position
	g.hud.root.visible=false
	if "--island-stress-check" in OS.get_cmdline_user_args():
		g.prof_on=true
		for i in (40 if quick else 12):
			f._process(Factory.TICK)
			if quick:
				var state=[]
				for b in f.all:
					if b.beh in ["belt","splitter","merger"]:state.append([b.item,b.t_in,b.t_free,b.passed,b.rr,b.last_route,b.scheduled_tick,b.waiters.size()])
				print("HASH ",i," ",hash(state))
		print("JOBS ",f.last_parallel_jobs," PROFILE ",g.prof)
		var good=flow(groups,bus,[]) and (quick or n==5000)
		g.get_tree().quit(0 if good else 1)
	else:
		Callable(load("res://scripts/island_stress.gd"),"measure").call_deferred(g,groups,bus)

static func counts(groups,bus):
	var values=[bus[0].passed]
	for group in groups:
		for b in group:values.append(b.passed)
	return values

static func flow(groups,bus,prior):
	var end=counts(groups,bus)
	var active=[0,0,0,0]
	for i in end.size():
		if not prior.is_empty():end[i]-=prior[i]
		if i>0 and end[i]>0:active[(i-1)%4]+=1
	print("FLOW active split/merge/direct/side=",active," bus_passed=",end[0]," sample=",end.slice(1,5))
	return end[0]>0 and active.min()==groups.size()

static func measure(g,groups,bus):
	for child in g.get_tree().root.get_children():
		if child is LoadingScreen:child.visible=false
	var live:bool="--live-fps" in OS.get_cmdline_user_args()
	var frames:=180 if live else 20
	for i in (30 if live else 5):await RenderingServer.frame_post_draw
	var prior=counts(groups,bus)
	var t=Time.get_ticks_usec()
	var times=[]
	var begin=g.factory.sim_time
	var cpu_start=g.factory.prof_tick
	var tick_start=g.factory.prof_ticks
	for frame in frames:
		await RenderingServer.frame_post_draw
		var now=Time.get_ticks_usec()
		if (frame+1)%(30 if live else 5)==0:print("FRAME ",frame+1," last_us=",now-t)
		times.append(now-t)
		t=now
	times.sort()
	var total:float=times.reduce(func(a,b):return a+b)
	print("JOBS ",g.factory.last_parallel_jobs," tick_ms=",(g.factory.prof_tick-cpu_start)/1000.0/maxi(1,g.factory.prof_ticks-tick_start)," triangles=",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	print("VIEW fps=",frames*1e6/total," median_ms=",times[frames/2]/1e3," p95_ms=",times[ceili(.95*frames)-1]/1e3," max_ms=",times.back()/1e3," elapsed=",total/1e6," simulated=",g.factory.sim_time-begin," draws=",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	var good=flow(groups,bus,prior)
	g.get_viewport().get_texture().get_image().save_png("user://island-stress.png")
	g.get_tree().quit(0 if good else 1)
