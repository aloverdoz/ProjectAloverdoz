extends RefCounted

static func run(g):
	if g.island==null:
		push_error("Use the Ocean map for this benchmark")
		g.get_tree().quit(1)
		return
	var f:Factory=g.factory
	var center:Vector2i=g.world.center
	var cells=[]
	for z in range(-43,44):
		for x in range(-43,44):
			var c=center+Vector2i(x,z)
			if not g.world.island_cells.has(c):cells.append(c)
	g.island.change_land(cells,[])
	var rings=[]
	f.loading=true
	for radius in range(42,23,-1):
		var ring=[]
		var c=center-Vector2i(radius,radius)
		for d in 4:
			for j in radius*2:
				var b=f.place("main_bus" if radius==42 else "belt_mk5",c,d)
				if b.type!="main_bus": f.reinforce(b,10)
				ring.append(b)
				c+=Factory.DIRS[d]
		rings.append(ring)
	f.loading=false
	g.camera.position=World.cell_to_world(center+Vector2i(0,37))+Vector3(0,30,22)
	g.camera.look_at(World.cell_to_world(center+Vector2i(0,37)))
	g.prof_on=true
	var view:bool="--bus-view" in OS.get_cmdline_user_args()
	var graphics:bool=view or "--cargo" in OS.get_cmdline_user_args()
	f.headless_transport=not graphics
	var stride=2
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--stride="):stride=clampi(int(arg.substr(9)),2,100)
	for ring in rings:
		for i in ring.size():
			var b=ring[i]
			if b.next!=ring[(i+1)%ring.size()] or not f._belt_starts_at(b.next,b):print("BAD LINK ",b.cell)
			if i%stride!=0:f.set_item(b,"iron_ore" if i%3 else "copper_ore")
	print("SETUP ",f.all.size()," items ",f.items_on_belts," periods ",rings[0][0].period," ",rings[1][0].period)
	if view:
		g.flags["no_waves"]=true
		g.player.position=World.cell_to_world(center+Vector2i(0,37))
		g.cam_focus=g.player.position
		g.hud.root.visible=false
		Callable(load("res://scripts/bus_bench.gd"),"measure").call_deferred(g)
		return
	var times=[]
	var samples=[]
	for i in 35:
		var start=Time.get_ticks_usec()
		f._process(Factory.TICK)
		var elapsed=Time.get_ticks_usec()-start
		if i>=5:times.append(elapsed)
		if i in [4,34]:
			var digest=[]
			for b in f.belts:digest.append([b.item,b.passed,b.t_in,b.t_free,b.scheduled_tick])
			samples.append([hash(digest),rings[0][0].passed,rings[1][0].passed,f.items_on_belts])
	times.sort()
	print("RESULT cargo=",graphics," median_us=",times[15]," p95=",times[28]," mean=",times.reduce(func(a,b):return a+b)/30.," samples=",samples)
	print("PROFILE ",g.prof)
	g.get_tree().quit()


static func measure(g):
	for child in g.get_tree().root.get_children():
		if child is LoadingScreen: child.visible=false
	var t:=0
	var times=[]
	for frame in 20:
		await RenderingServer.frame_post_draw
		var now:=Time.get_ticks_usec()
		if frame>=5: times.append(now-t)
		t=now
	times.sort()
	var total:float=times.reduce(func(a,b):return a+b)
	print("VIEW frames=",times.size()," fps=",times.size()*1000000./total," median_ms=",times[7]/1000.," max_ms=",times.back()/1000.," draws=",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	g.get_tree().quit()
