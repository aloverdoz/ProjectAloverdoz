extends RefCounted

# Regression checks for the last release before the transport rebalance (141c213).
static func run(g):
	var rates=[]
	var drills=[]
	var ore=[]
	var seals=[]
	var market=[]
	for i in 5:
		var suffix:="" if i==0 else "_mk%d"%(i+1)
		rates.append(int(DB.bparam("belt"+suffix,"per_min",0)))
		drills.append(int(DB.bparam("miner"+suffix,"rate_mult",0)))
	rates.append(int(DB.bparam("main_bus","per_min",0)))
	for row in DB.setting("purity",[]):ore.append(int(row.per_min))
	var day:int=g.day_n
	var earned:int=g.trade_earned
	for d in [49,50,150,151]:
		g.day_n=d
		seals.append(g.brood.price())
	g.day_n=day
	for credits in [0,1000000,5000000]:
		g.trade_earned=credits
		market.append(roundi(Blocks.bm_value(g,"sink_coupon")))
	g.trade_earned=earned
	var price:Dictionary=g.island.cost(1)
	print("BALANCE rates=",rates," drills=",drills," purity=",ore," seals=",seals," coupon=",market," land=",price)
	var ok:bool=rates==[60,120,240,480,960,20000] and drills==[1,2,4,6,8] and ore==[30,60,120,240]
	ok=ok and seals==[250,1000,1000,10000] and market==[100,25,10] and price=={"stone":25}
	for pair in [["workbench","log",4],["workshop","plank",10],["furnace","stone",20],["miner","gear",4],["miner_mk2","steel",24],["belt","iron_ingot",1],["belt_mk2","gear",1],["belt_mk3","motor",1],["belt_mk4","plastic",1],["belt_mk5","titanium_ingot",1],["main_bus","credits",2500000]]:
		var actual=int(g.factory.cost_of(pair[0]).get(pair[1],0))
		print("COST ",pair[0]," ",pair[1]," ",actual)
		if actual!=pair[2]:ok=false
	for ring in [12,24,36]:
		if g.island.cost(ring)!=g.island.cost(ring-11) or g.island.cost(ring)==g.island.cost(ring+1):ok=false
	for quota in [50,200,300,400,2000]:
		var restored:int=g.brood.saved_quota({"seal_tariff":2},quota)
		ok=ok and restored==quota*5 and g.brood.saved_quota({},restored)==restored
	print("TEST economy ","OK" if ok else "FAIL")
	g.get_tree().quit(0 if ok else 1)
