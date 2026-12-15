extends RefCounted

# Models share the game's merged, instanced renderer.
static var cache := {}
static func model(id: String) -> Dictionary:
	if not cache.has(id):
		var designer = load("res://scripts/brood_art.gd").new()
		designer.build(id)
		cache[id] = {"parts":designer.parts}
	return cache[id]

var parts := []
const DARK := "#1a1628"
const JOINT := "#523041"
const BONE := "#f3ca83"
func shell(p: Vector3, size: Vector3, color: String, rot:=0.0, glow:=false):
	parts.append({"shape":"sphere","seg":8,"pos":[p.x,p.y,p.z],"size":[size.x,size.y,size.z],"rot":[0,0,rot],"color":color,"mat":"glow" if glow else "paint","roughness":.36})

func spike(a: Vector3,b: Vector3,r: float,c: String,tip:=0.05):
	var mid := (a+b)*.5
	var rot := Basis(Quaternion(Vector3.UP,(b-a).normalized())).get_euler()*180.0/PI
	parts.append({"shape":"cylinder","top":tip,"seg":6,"pos":[mid.x,mid.y,mid.z],"size":[r,a.distance_to(b),r],"rot":[rot.x,rot.y,rot.z],"color":c,"mat":"paint"})

func build(id: String):
	if id=="brood_nest":
		shell(Vector3.ZERO,Vector3(2,.62,2),DARK)
		for j in 12:
			var u := Vector3.RIGHT.rotated(Vector3.UP,TAU*j/12)
			spike(u*.63,u*.95+Vector3.UP*(.52+.22*(j%3)),.42,JOINT)
			shell(u*.71+Vector3.UP*.23,Vector3(.32,.23,.32),"#c95a31")
			if j%2==0:
				shell(u*.49+Vector3.UP*.36,Vector3(.19,.28,.19),"#ff9b46",0,true)
				parts[-1]["anim"]="pulse"
				spike(u*.6+Vector3.UP*.24,u*1.17+Vector3.UP*.03,.18,DARK)
		return
	if id=="brood_seal":
		spike(Vector3.ZERO,Vector3.UP*.45,2,"#505973",.92)
		spike(Vector3.UP*.45,Vector3.UP*.53,1.88,"#f2ab36",1)
		spike(Vector3.UP*.53,Vector3.UP*.7,1.86,"#303a4c",.75)
		for i in 6:
			var u := Vector3.RIGHT.rotated(Vector3.UP,TAU*i/6)
			spike(u*.83,u*.61+Vector3.UP*.74,.21,"#aeb4b8",.86)
		return
	if id=="brood_queen":
		for i in 7:
			var p := Vector3(-.57+i*.159,.35+.025*i*i,0)
			var r := .91-.042*i
			shell(p,Vector3(.65,r,r),"#ecad79" if i%2 else "#ad605c",-i*9)
			spike(p+Vector3(0,r*.31,0),p+Vector3(-.2,r*.66,0),.125,BONE)
			for s in [-1,1]:
				shell(p+Vector3(0,.1,s*r*.46),Vector3(.14,.14,.12),"#ffca55",0,true)
				parts[-1]["anim"]="pulse"
				spike(p+Vector3(0,0,s*.25),p+Vector3(.12,.34,s*.58),.16,JOINT)
		shell(Vector3(.49,1.36,0),Vector3(.71,.71,.83),DARK)
		for s in [-1,1]:
			spike(Vector3(.6,1.3,s*.26),Vector3(.98,.96,s*.17),.25,BONE)
			spike(Vector3(.47,1.56,s*.21),Vector3(.1,2.01,s*.46),.22,JOINT)
			for j in 3: shell(Vector3(.8-.05*j,1.43+.06*j,s*(.11+.08*j)),Vector3(.12,.11,.11),"#7dfbdd",0,true)
		return
	var tone: String = {"brood_acid":"#368775","brood_heavy":"#694392","brood_scout":"#d99e46"}.get(id,"#b44432")
	var eye := "#99ffd2" if id=="brood_acid" else "#ffb635"
	shell(Vector3(-.23,.57,0),Vector3(1.35,.67,.77),DARK)
	for i in 4:
		var w := .91-i*.09
		shell(Vector3(-.04-.23*i,.69-.022*i,0),Vector3(.58,.58,w),tone,19)
		spike(Vector3(-.15-.23*i,.94-.02*i,0),Vector3(-.45-.24*i,1.06,0),.13,BONE)
	shell(Vector3(.43,.64,0),Vector3(.64,.53,.69),JOINT)
	for s in [-1,1]:
		for i in 3:
			var x := .29-.44*i
			var knee := Vector3(x*1.72,.87+.13*(i%2),s*(.65+.16*(i%2)))
			var foot := Vector3(x*2.08,.015,s*(.97+.19*(i%2)))
			spike(Vector3(x,.48,s*.2),knee,.2,JOINT,.7)
			spike(knee,foot,.19,DARK)
			spike(knee,knee.lerp(foot,.53),.2,tone,.37)
			var gait:="brood_step"+str((i+int(s>0))%2)
			parts[-1]["anim"]=gait
			parts[-2]["anim"]=gait
			spike(knee,knee+Vector3(-.09,.19,s*.1),.115,BONE)
		var tip:=Vector3(1.06,1.08,s*.46)
		spike(Vector3(.61,.79,s*.17),tip,.055,JOINT,.23)
		shell(tip,Vector3(.067,.067,.067),eye,0,true)
		spike(Vector3(.51,.52,s*.22),Vector3(.95,.55,s*.39),.21,DARK,.62)
		spike(Vector3(.95,.55,s*.39),Vector3(1.16,.71,s*.09),.14,BONE)
		for j in 2: shell(Vector3(.68-j*.12,.72+j*.072,s*(.18+j*.048)),Vector3(.146,.11,.116),eye,0,true)
		if id=="brood_heavy":spike(Vector3(.07,.76,s*.27),Vector3(.63,1.32,s*.45),.34,BONE)
		if id=="brood_acid":shell(Vector3(-.52,.83,s*.21),Vector3(.6,.44,.47),"#9ed346")
