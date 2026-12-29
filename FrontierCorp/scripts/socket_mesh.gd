extends RefCounted
## Местная ось X направлена наружу. Нулевая плоскость совпадает с краем ленты.
const STEEL := Color(.32,.43,.54,0)
const EDGE := Color(.72,.83,.88,0)
const BODY := Color(.055,.085,.125,0)
const RUBBER := Color(.012,.019,.032,0)
const DARK := Color(.002,.004,.009,0)
const AMBER := Color(.98,.54,.035,0)
const LIGHTS := [Color(.012,.205,.94,1),Color(.014,.83,.115,1),Color(1,.135,.002,1)]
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
		var rear:=rim(-.365,.66,.54,.14)
		var casing:=rim(-.30,.72,.56,.15)
		var lip:=rim(-.056,.72,.56,.15)
		var front:=rim(0,.67,.51,.125)
		var inner:=rim(0,.565,.398,.095)
		var seal:=rim(-.052,.515,.35,.08)
		var back:=rim(-.125,.505,.34,.08)
		band(rear,casing,STEEL)
		band(casing,lip,BODY)
		band(lip,front,EDGE)
		band(front,inner,Color(lamp.r*.7,lamp.g*.7,lamp.b*.7,.21))
		band(inner,seal,RUBBER)
		band(seal,back,BODY)
		face(-.124,.625,0,.342,.506,DARK)
		face(.003,1.079,0,.046,.452,RUBBER)
		for i in 9:
			face(.006,1.079,-.4+.093*i,.043,.023,AMBER,.052)
		for s in [-1,1]:
			face(.004,.625,s*.616,.21,.048,RUBBER)
			for i in 3:
				face(.009,.50+i*.125,s*.616,.045,.026,lamp)
			for y in [.31,.94]:
				face(.006,y,s*.593,.023,.023,EDGE)
			quad(Vector3(-.29,1.19,.51*s),Vector3(-.29,1.19,.245*s),Vector3(-.064,1.19,.245*s),Vector3(-.064,1.19,.51*s),lamp)
		# Стрелка на козырьке читается и сверху.
		var sign_x:=1 if kind==1 else -1
		for s in [-1,1]:
			quad(Vector3(-.18+sign_x*.105,1.192,0),Vector3(-.18-sign_x*.035,1.192,s*.21),
				Vector3(-.18-sign_x*.105,1.192,s*.21),Vector3(-.18+sign_x*.035,1.192,0),lamp)
		for i in 3:
			var x:float=-.119+i*.041
			quad(Vector3(x,.29,-.39),Vector3(x,.29,.39),Vector3(x+.029,.29,.39),Vector3(x+.029,.29,-.39),STEEL)
		face(.006,.17,0,.024,.31,lamp)
	st.index()
	return st.commit()
