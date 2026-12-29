extends RefCounted
## Местная ось X направлена наружу. Нулевая плоскость совпадает с краем ленты.
const STEEL := Color(.48,.50,.52,0)
const EDGE := Color(.74,.749,.746,0)
const BODY := Color(.29,.30,.32,0)
const RUBBER := Color(.115,.12,.128,0)
const DARK := Color(.051,.055,.062,0)
const AMBER := Color(.79,.56,.21,0)
const LIGHTS := [Color(.24,.57,.88,.62),Color(.26,.75,.47,.62),Color(.97,.56,.23,.62)]
var st := SurfaceTool.new()

func quad(a:Vector3,b:Vector3,c:Vector3,d:Vector3,col:Color) -> void:
	st.set_normal((b-a).cross(c-a).normalized())
	st.set_color(col)
	for v in [a,d,c,c,b,a]:
		st.add_vertex(v)

func rim(x:float,w:float,h:float,r:float) -> PackedVector3Array:
	var pts:=PackedVector3Array()
	for p in [Vector2(-w+r,h),Vector2(w-r,h),Vector2(w,h-r),Vector2(w,-h+r),
			Vector2(w-r,-h),Vector2(-w+r,-h),Vector2(-w,-h+r),Vector2(-w,h-r)]:
		pts.append(Vector3(x,.625+p.y,p.x))
	return pts

func band(a:PackedVector3Array,b:PackedVector3Array,col:Color) -> void:
	for i in 8:
		quad(a[i-1],a[i],b[i],b[i-1],col)

func face(x:float,y:float,z:float,h:float,w:float,col:Color,slant:=0.) -> void:
	quad(Vector3(x,y+h,z-w+slant),Vector3(x,y+h,z+w+slant),Vector3(x,y-h,z+w),Vector3(x,y-h,z-w),col)

func build(kind:int, sleeve:=false) -> Mesh:
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if sleeve:
		var root:=rim(0,.565,.45,.12)
		var neck:=rim(.81,.565,.45,.12)
		band(root,neck,BODY)
		band(neck,rim(.84,.59,.47,.12),STEEL)
		band(rim(.84,.59,.47,.12),rim(1,.59,.47,.12),RUBBER)
		face(0,.625,0,.44,.49,BODY)
	else:
		var lamp:Color=LIGHTS[kind]
		var rear:=rim(-.365,.704,.54,.14)
		var casing:=rim(-.30,.7615,.56,.15)
		var lip:=rim(-.056,.7615,.56,.15)
		var front:=rim(0,.734,.51,.125)
		var inner:=rim(0,.663,.398,.070)
		var seal:=rim(-.052,.64,.365,.05)
		var back:=rim(-.125,.64,.365,.05)
		band(rear,casing,STEEL)
		band(casing,lip,BODY)
		band(lip,front,EDGE)
		band(front,inner,STEEL)
		band(inner,seal,RUBBER)
		band(seal,back,BODY)
		face(-.124,.625,0,.365,.64,DARK)
		for j in 5:
			face(-.121,.44+j*.106,0,.012,.59,Color(.11,.12,.13,0))
		face(.003,1.079,0,.046,.452,RUBBER)
		for i in 9:
			face(.006,1.079,-.4+.093*i,.043,.023,AMBER,.052)
		for s in [-1,1]:
			face(.004,.625,s*.698,.21,.032,RUBBER)
			for i in 3:
				face(.009,.50+i*.125,s*.698,.045,.026,lamp)
			for y in [.31,.94]:
				face(.006,y,s*.678,.023,.023,EDGE)
			quad(Vector3(-.29,1.19,.51*s),Vector3(-.29,1.19,.245*s),Vector3(-.064,1.19,.245*s),Vector3(-.064,1.19,.51*s),STEEL)
		# Стрелка на козырьке читается и сверху.
		var sign_x:=1 if kind==1 else -1
		for s in [-1,1]:
			quad(Vector3(-.18+sign_x*.105,1.192,0),Vector3(-.18-sign_x*.035,1.192,s*.21),
				Vector3(-.18-sign_x*.105,1.192,s*.21),Vector3(-.18+sign_x*.035,1.192,0),EDGE)
		for i in 3:
			var x:float=-.119+i*.041
			quad(Vector3(x,.26,-.565),Vector3(x,.26,.565),Vector3(x+.029,.26,.565),Vector3(x+.029,.26,-.565),STEEL)
		face(.006,.17,0,.022,.38,BODY)
		face(.009,.17,0,.016,.105,lamp)
	st.index()
	return st.commit()
