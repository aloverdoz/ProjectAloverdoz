extends Node

# Differential test: each loop is advanced twice, once by the original
# single-hop path and once by the accelerated scheduler.
func _ready():
	var rng:=RandomNumberGenerator.new()
	rng.seed=20261229
	var native:=ClassDB.class_exists(&"FrontierRings") and not "--no-native-rings" in OS.get_cmdline_user_args()
	for scenario in 12:
		var ref:=Factory.new()
		var fast:=Factory.new()
		var left:Array[Factory.B]=[]
		var right:Array[Factory.B]=[]
		for i in 64:
			var period:float=[.0006,.00625,.0013,.0125][scenario%4]
			if scenario>8: period=rng.randf_range(.0006,.015)
			for path in [left,right]:
				var b:=Factory.B.new()
				b.period=period
				b.beh="belt"
				b.type="belt_mk5"
				b.cell=Vector2i(i+20,50)
				path.append(b)
		for i in 64:
			left[i].next=left[(i+1)%64]
			right[i].next=right[(i+1)%64]
			ref.grid[World.wc(left[i].next.cell+Vector2i.LEFT)]=left[i]
			fast.grid[World.wc(right[i].next.cell+Vector2i.LEFT)]=right[i]
			var loaded:bool=i%2==1 if scenario<4 else rng.randf()<.77
			if loaded:
				ref.set_item(left[i],str(i))
				fast.set_item(right[i],str(i))
		for step in 24:
			if step==9 or step==18:
				# Exercise external removal/injection after a cached tick.
				for i in 64:
					if left[i].item!="":
						ref.clear_item(left[i])
						fast.clear_item(right[i])
						ref.set_item(left[i],"coal")
						fast.set_item(right[i],"coal")
						break
			var times:=PackedFloat64Array()
			var clock:=fast.sim_time
			for j in 40:
				clock+=.001
				times.append(clock)
			if native:
				if not fast._native_ring(right,false):
					push_error("Unexpected fallback %s %s"%[scenario,step])
					get_tree().quit(1)
					return
			else:
				fast._advance_loop(right,times,false)
			for f in [ref,fast]:
				for j in 40:
					f.tick_i+=1
					f.sim_time+=.001
					f._transport_step()
			for i in 64:
				var a:=left[i]
				var b:=right[i]
				if a.item!=b.item or a.passed!=b.passed or a.t_in!=b.t_in or a.t_free!=b.t_free or a.scheduled_tick!=b.scheduled_tick or a.waiters.size()!=b.waiters.size():
					push_error("Mismatch %s tick %s index %s"%[scenario,step,i])
					get_tree().quit(1)
					return
		for b in left+right:
			b.next=null
			b.waiters.clear()
		ref.free()
		fast.free()
	print("TEST rings OK native=",native)
	get_tree().quit()
