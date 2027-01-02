extends RefCounted

static func run(g):
	var swarm=g.brood
	swarm.w=g.world
	var ok:bool=g.island!=null
	for material in ["stone","concrete"]:
		for quota in [250,1000,10000]:
			var seal:={"closed":false,"strength":1.0,"material":material,"reserve":30,"age":0.0,"quota":quota,"warned":false,"angered":true}
			for frame in 100:swarm.advance(seal,.001,.04,.1)
			var expected:=20 if material=="stone" else 25
			if seal.reserve!=expected or not is_equal_approx(seal.strength,1.0):ok=false
			seal.reserve=0
			swarm.advance(seal,0.0,.2,2.0)
			var lost:float=(1.0-seal.strength)*quota
			if not is_equal_approx(lost,2.0 if material=="stone" else 1.0):ok=false
			print("WEAR ",material," quota=",quota," units/2s=",lost)
	for span in [1,2,3]:
		var ship:Dictionary={"s":span,"c":g.world.center+Vector2i(12,0),"waiting":false,"remaining":12}
		swarm.draw_ship(ship)
		var count:=0
		for child in ship.node.get_children():
			if child is PartRenderer: count+=child.owners.size()
		var n:Dictionary={"pos":World.cell_to_world(g.world.center)}
		var start:int=g.enemies.list.size()
		swarm.hatch(n,swarm.FIRST[span])
		var landing:int=g.enemies.list.size()-start
		swarm.hatch(n,swarm.BURST[span])
		var burst:int=g.enemies.list.size()-start-landing
		print("SWARM ",span," raft=",count," landed=",landing," reinforcement=",burst)
		ok=ok and count==landing and landing==[0,10,30,100][span] and burst==[0,2,8,20][span]
		ship.node.queue_free()
	g.enemies.update(.016)
	print("TEST swarm ","OK" if ok else "FAIL")
	g.get_tree().quit(0 if ok else 1)
