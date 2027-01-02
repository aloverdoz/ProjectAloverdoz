extends RefCounted

# Measure rendered instances using their model bounds, including the second turn span.
static func ends(r:PartRenderer,b,box:AABB)->int:
	var result:=0
	for key in [b,b.cell]:
		if not r.has(key):continue
		var sub:PartRenderer=r._owner_sub.get(key,r)
		var xf:Transform3D=sub.base_xf[sub.index_of[key]]
		var bounds:AABB=xf*box
		var center:Vector3=b.center()
		for d in 4:
			var step:Vector2i=Factory.DIRS[d]
			var edge:=center+Vector3(step.x,.12,step.y)*World.C*.5
			if bounds.grow(.0001).has_point(edge):result|=1<<d
	return result

static func run(g):
	var f:Factory=g.factory
	var c:Vector2i=g.world.center+Vector2i(3,0)
	var ok:=true
	var count:=0
	for typ in Factory.JOIN_WALLS:
		var b:=f.place(typ,c,0)
		var r:=f.renderer(typ)
		var box:=f._face_box(typ)
		for mask in 16:
			var neighbours:=[]
			for d in 4:
				if mask & (1<<d):
					neighbours.append(f.place(typ,c+Factory.DIRS[d],(d+1)%4))
			for facing in 4:
				f.set_dir(b,facing)
				var corner:=bool(mask&5 and mask&10)
				var actual:=ends(r,b,box)
				if r.has(c)!=corner or (actual&mask)!=mask or (corner and actual!=mask):
					print("FAIL ",typ," ",mask," ",actual)
					ok=false
				count+=1
			for other in neighbours:f.remove(other)
			if r.has(c):ok=false
		f.remove(b)
		if r.has(b) or r.has(c):ok=false
	var a:=f.place("wall",c,0)
	var side:=f.place("steel_wall",c+Vector2i.RIGHT,1)
	var gate:=f.place("gate",c+Vector2i.DOWN,0)
	var walls:=f.renderer("wall")
	if ends(walls,a,f._face_box("wall"))!=3:ok=false
	f.set_dir(gate,1)
	if walls.has(c):ok=false
	for b in [side,gate,a]:f.remove(b)
	print("WALLS ",count," combinations, mixed gate and cleanup ",ok)
	g.get_tree().quit(0 if ok else 1)
