extends RefCounted

static func run(g):
	var p:Player=g.player
	var ok:=true
	print("MOTION ",p.model_id," rig=",p.motion_rig," joints=",p.motion_ids)
	if p.motion_rig==null:
		g.get_tree().quit(1)
		return
	var sk:=p.motion_rig
	var idx:=p.motion_ids[11]
	var leg:=p.motion_ids[3]
	var start:=sk.get_bone_pose_rotation(leg)
	var excursion:=0.0
	for i in 120:
		p.move_dir=Vector3.RIGHT*7.0 if i<60 else Vector3.LEFT*7.0
		var face:=p.hips.rotation.y-p._pel
		p._animate(1./60.,true)
		p._glb_update(1./60.)
		if absf(angle_difference(face,p.hips.rotation.y-p._pel))>.19:ok=false
		excursion=maxf(excursion,start.angle_to(sk.get_bone_pose_rotation(leg)))
		for joint in p.motion_ids:
			if not sk.get_bone_pose_rotation(joint).is_finite():ok=false
	print("RUN ",excursion," face ",p.hips.rotation.y-p._pel)
	if excursion<.2:ok=false
	p.move_dir=Vector3.ZERO
	p.start_swing(World.world_to_cell(p.position)+Vector2i.RIGHT)
	var high:Quaternion
	for i in 43:
		p.swing_t=i*.01
		p._animate(.01,false)
		p._glb_update(.01)
		if i==15:high=sk.get_bone_pose_rotation(idx)
		if i==24:
			var arc:=high.angle_to(sk.get_bone_pose_rotation(idx))
			print("STRIKE arc ",arc," angle ",p.hips.rotation.y-p._pel)
			if arc<.65:ok=false
	for id in ["iron_axe","stone_axe","steel_axe"]:
		var tex:=ModelLib.item_icon(id)
		print("ICON ",id," ",tex.get_size())
		if tex.get_width()!=256:ok=false
	print("MOTION ",ok)
	g.get_tree().quit(0 if ok else 1)
