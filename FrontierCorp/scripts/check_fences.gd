extends RefCounted

static func run(g):
	var f:Factory=g.factory
	var c:Vector2i=g.world.center+Vector2i(3,0)
	var ok:=true
	var count:=0
	var b:=f.place("fence",c,0)
	var r:=f.renderer("fence")
	for mask in 16:
		var neighbours:=[]
		for d in 4:
			if mask & (1<<d):
				neighbours.append(f.place("fence",c+Factory.DIRS[d],(d+1)%4))
		for facing in 4:
			f.set_dir(b,facing)
			if r.has(c)!=bool(mask&5 and mask&10):ok=false
			var ends:=0
			for key in [b,c]:
				if not r.has(key):continue
				var sub:PartRenderer=r._owner_sub.get(key,r)
				var xf:Transform3D=sub.base_xf[sub.index_of[key]]
				for sign_k in [-1,1]:
					var tip:Vector3=xf*Vector3(0,0,.96*sign_k)-b.center()
					for d in 4:
						var axis:Vector2i=Factory.DIRS[d]
						if tip.dot(Vector3(axis.x,0,axis.y))>=1.:ends|=1<<d
			if (ends & mask)!=mask:ok=false
			if mask&5 and mask&10 and ends!=mask:ok=false
			count+=1
		for other in neighbours:f.remove(other)
		if r.has(c):ok=false
	f.remove(b)
	if r.has(b) or r.has(c):ok=false
	print("FENCES ",count," combinations, cleanup ",ok)
	g.get_tree().quit(0 if ok else 1)
