extends RefCounted

static func run(g):
	var swarm=g.brood
	swarm.w=g.world
	var ok:bool=g.island!=null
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
