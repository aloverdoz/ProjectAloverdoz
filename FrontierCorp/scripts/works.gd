extends RefCounted

var g
var win
var chart:ProductionChart
var tracked:=""
var page:=0

class ProductionChart extends Control:
	var resource:=""
	var samples:Array
	var cursor:=-1
	func _ready():
		custom_minimum_size.y=148
		mouse_filter=MOUSE_FILTER_PASS
		mouse_exited.connect(func():cursor=-1;queue_redraw())
	func _gui_input(event):
		if event is InputEventMouseMotion:
			cursor=clampi(int((event.position.x-46)/maxf(1,size.x-66)*60),0,59)
			queue_redraw()
	func _draw():
		if resource=="":return
		var pen:=ThemeDB.fallback_font
		var area:=Rect2(46,37,maxf(1,size.x-66),82)
		draw_rect(Rect2(Vector2.ZERO,size),Color("0c1924"),true)
		draw_string(pen,Vector2(12,23),Lang.t(DB.item_name(resource)),HORIZONTAL_ALIGNMENT_LEFT,size.x*.46,15,UI.TEXT)
		var upper:=1
		for t in samples:
			upper=maxi(upper,maxi(int(t[0].get(resource,0)),int(t[1].get(resource,0))))
		upper=ceili(upper/2.0)*2
		for i in 3:
			var y:=area.end.y-i*area.size.y/2
			draw_line(Vector2(45,y),Vector2(area.end.x,y),Color("304352"))
			draw_string(pen,Vector2(1,y+4),str(upper*i/2),HORIZONTAL_ALIGNMENT_RIGHT,38,12,UI.DIM)
		var dx:=area.size.x/60
		var start:=60-samples.size()
		var ix:=cursor-start if cursor>=start else samples.size()-1
		if ix>=0:
			var x:=46+(start+ix+.5)*dx
			draw_line(Vector2(x,35),Vector2(x,120),Color("8192aa"))
		for k in 2:
			var color:=Color("55e4bc") if k==0 else Color("ffae52")
			var values:=PackedVector2Array()
			for i in samples.size():
				values.append(Vector2(46+(start+i+.5)*dx,area.end.y-float(samples[i][k].get(resource,0))*area.size.y/upper))
			if values.size()>1:draw_polyline(values,color,2.2,true)
			if ix>=0:
				draw_circle(values[ix],3.4,color)
				var caption:=Lang.t("Выпуск" if k==0 else "В рецепты")+"  "+str(samples[ix][k].get(resource,0))
				draw_string(pen,Vector2(size.x*(.51+.245*k),23),caption,HORIZONTAL_ALIGNMENT_LEFT,size.x*.235,14,color)
		for t in [60,45,30,15,0]:
			draw_string(pen,Vector2(46+dx*(60-t)-14,138),str(-t)+" "+Lang.t("с"),HORIZONTAL_ALIGNMENT_CENTER,38,11,UI.DIM)

var radius:=0
var filter_text:=""
var logistics:=false
var offset:=0
var faults_only:=true
var detail
var content
var totals
var last_ms:=-1
var selected_type:=""
var level:=1
var limit:=50
var item:="stone"
var low:=100
var high:=400
var rows:=[]
var draft:={}
var preview
var confirm
var stats:=[]
var footer

func _init(game):
	g=game

func toggle():
	if win==null:
		win=g.hud._win("works","Управление фабрикой",900,refresh)
	if win.visible:
		g.hud.close("works")
	else:
		build()
		g.hud.open("works")

func label(txt:String,w:int=0,col:=UI.TEXT,size:=14) -> Label:
	var l:=UI.label(txt,size,col)
	l.custom_minimum_size.x=w
	l.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	if w==0:l.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	l.tooltip_text=txt
	return l

func build():
	UI.clear(win.body)
	stats.clear()
	rows.clear()
	draft.clear()
	last_ms=-1
	offset=0
	if page<2:filter_text=""
	var bar:=UI.hbox(8)
	win.body.add_child(bar)
	for name in ["В работе","Требуют внимания","Энергия","Груз в пути"]:
		var panel:=UI.panel(.8)
		panel.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		bar.add_child(panel)
		var col:=UI.vbox(2)
		panel.add_child(col)
		col.add_child(label(name,0,UI.DIM,13))
		var l:=label("—",0,UI.GOOD,20)
		stats.append(l)
		col.add_child(l)
	var tabs:=UI.hbox(4)
	win.body.add_child(tabs)
	var titles:=["Выпуск","Диагностика","Усиление лент","Автоматика"]
	for i in titles.size():
		var tab:=UI.button(titles[i],func():
			page=i
			selected_type=""
			win.scroll.scroll_vertical=0
			build())
		tab.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		tab.toggle_mode=true
		tab.button_pressed=i==page
		tabs.add_child(tab)
	var tools:=HFlowContainer.new()
	win.body.add_child(tools)
	if page==0:
		chart=ProductionChart.new()
		win.body.add_child(chart)
	content=UI.vbox(6)
	win.body.add_child(content)
	footer=UI.small("")
	footer.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	win.body.add_child(footer)
	if page<2:
		var query:=LineEdit.new()
		query.placeholder_text="Поиск"
		query.custom_minimum_size.x=238
		query.text=filter_text
		tools.add_child(query)
		query.text_changed.connect(func(q):filter_text=q;offset=0;report())
		if page==1:
			var only:=CheckBox.new()
			only.text="Только проблемы"
			only.button_pressed=faults_only
			only.toggled.connect(func(on):faults_only=on;offset=0;report())
			tools.add_child(only)
			var transport:=CheckBox.new()
			transport.text="Логистика"
			transport.button_pressed=logistics
			transport.toggled.connect(func(on):logistics=on;offset=0;report())
			tools.add_child(transport)
			tools.add_child(UI.button("F4 · "+Lang.t("Заторы"),func():
				g.hud.close("works")
				if not is_instance_valid(g.hud.flow_view):g.hud.toggle_flows()
				g.hud.flow_view.faults=true))
		tools.add_child(UI.button("Обновить",report))
		if page==1:report()
	else:
		var scope:=OptionButton.new()
		for r in [0,10,25,50]:
			scope.add_item(Lang.t("Вся фабрика") if r==0 else "≤ %d "%r+Lang.t("клеток"),r)
		scope.select(scope.get_item_index(radius))
		scope.item_selected.connect(func(i):radius=scope.get_item_id(i);quote())
		tools.add_child(scope)
		setup_batch(tools)
	refresh()
	win.reset_size()

func issue(b)->String:
	if b.beh in ["belt","splitter","merger","junction"]:
		if b.item!="" and g.factory.sim_time-b.t_in>=3.0:return Lang.t("Груз стоит ≥ 3 с")+" · "+DB.item_name(b.item)
		return ""
	var why:String=g.factory.bottleneck(b)
	if why!="":return why
	if b.hp<b.maxhp*.75:return Lang.t("Нужен ремонт")
	if b.beh=="generator" and b.fuel!=null and b.fuel_t<=0 and b.fuel.first_item()=="":return Lang.t("Нет топлива")
	return ""

func refresh():
	var now:=Time.get_ticks_msec()
	if last_ms>=0 and now-last_ms<1000:return
	last_ms=now
	var f=g.factory
	var active:=0
	var count:=0
	var alerts:=0
	for b in f.machines:
		if b.beh not in ["miner","crafter","generator"]:continue
		count+=1
		if b.active or b.generated_power>0:active+=1
		if issue(b)!="" and not b.bstate.get("stock_stop",false):alerts+=1
	var power:=0.0
	for net in f.nets:power+=float(net.get("supply",0))-float(net.get("demand",0))
	stats[0].text="%d / %d"%[active,count]
	stats[1].text=str(alerts)
	stats[1].add_theme_color_override("font_color",UI.ACCENT if alerts else UI.GOOD)
	stats[2].text="%+.1f"%power
	stats[2].add_theme_color_override("font_color",UI.BAD if power<0 else UI.GOOD)
	stats[3].text=str(f.items_on_belts)
	for l in stats:l.tooltip_text=l.text
	if page==0:report()
	elif page==1:
		for entry in rows:
			var b=entry[0]
			if b.dead:report();return
			status(entry[1],b)
	elif not draft.is_empty():update_cost()

func status(l:Label,b):
	var why:=issue(b)
	l.text=why if why!="" else (Lang.t("В работе") if b.active or b.generated_power>0 else Lang.t("Ожидание"))
	l.tooltip_text=l.text
	var rule=b.cfg.get("stock_rule",[])
	if rule.size()==3:l.tooltip_text+="\n%s · ≤ %d / ≥ %d"%[DB.item_name(rule[0]),rule[1],rule[2]]
	l.add_theme_color_override("font_color",UI.ACCENT if why!="" else UI.GOOD)

func report():
	var f=g.factory
	var q:=filter_text.to_lower().strip_edges()
	var store=f.hq.inv if f.hq else null
	var ids:Dictionary=f.output60.duplicate()
	ids.merge(f.input60)
	var keys:=ids.keys()
	keys.sort_custom(func(a,b):return DB.item_name(a)<DB.item_name(b))
	if page==0:
		keys=keys.filter(func(id):return q=="" or q in Lang.t(DB.item_name(id)).to_lower())
		chart.visible=not keys.is_empty()
		if not keys.is_empty() and tracked not in keys:tracked=keys[0]
		chart.resource=tracked
		chart.samples=f.history
		chart.queue_redraw()
		if not content.has_meta("ids") or content.get_meta("ids")!=keys:
			content.set_meta("ids",keys)
			rows.clear()
			UI.clear(content)
			var header:=UI.hbox(6)
			content.add_child(header)
			header.add_child(label("Ресурс"))
			for t in ["Выпуск","В рецепты","Разница","В штабе"]:header.add_child(label(t,120,UI.DIM))
			var select:=ButtonGroup.new()
			for id in keys:
				var row:=UI.hbox(6)
				content.add_child(row)
				var btn:=UI.button(DB.item_name(id),func():
					tracked=id
					chart.resource=id
					chart.queue_redraw())
				btn.icon=UI.item_texture(id)
				btn.add_theme_constant_override("icon_max_width",26)
				btn.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
				btn.alignment=HORIZONTAL_ALIGNMENT_LEFT
				btn.size_flags_horizontal=Control.SIZE_EXPAND_FILL
				btn.toggle_mode=true
				btn.button_group=select
				btn.button_pressed=id==tracked
				row.add_child(btn)
				var entry:=[id]
				for i in 4:
					var num:=label("",120)
					row.add_child(num)
					entry.append(num)
				rows.append(entry)
		var seconds:int=f.remote_seconds if Net.is_client() else f.history.size()
		for entry in rows:
			var id=entry[0]
			var a:=int(f.output60.get(id,0))
			var b:=int(f.input60.get(id,0))
			entry[1].text=str(a)
			entry[2].text=str(b)
			entry[3].text="%+d"%(a-b)
			entry[3].add_theme_color_override("font_color",UI.BAD if b>a else UI.GOOD)
			entry[4].text=str(store.count(id) if store else 0)
		footer.text=Lang.t("За последние %d с · добыча и производство, без топлива и ручного крафта.")%seconds
		if keys.is_empty():footer.text=Lang.t("Пока нет данных по выбранным ресурсам.")
		return
	rows.clear()
	UI.clear(content)
	var matches:=[]
	for b in (f.all if logistics else f.machines):
		if logistics:
			if b.beh not in ["belt","splitter","merger","junction"]:continue
		elif b.beh not in ["miner","crafter","generator"]:continue
		var why:=issue(b)
		if faults_only and (why=="" or b.bstate.get("stock_stop",false)):continue
		var name:=Lang.t(DB.building(b.type).name)
		if q!="" and not q in (name+" "+why).to_lower():continue
		matches.append(b)
	if offset>=matches.size():offset=0
	if matches.size()>40:
		var nav:=UI.hbox(6)
		content.add_child(nav)
		var prev:=UI.button("◀",func():offset-=40;win.scroll.scroll_vertical=0;report())
		prev.disabled=offset==0
		nav.add_child(prev)
		nav.add_child(label("%d–%d / %d"%[offset+1,mini(offset+40,matches.size()),matches.size()]))
		var more:=UI.button("▶",func():offset+=40;win.scroll.scroll_vertical=0;report())
		more.disabled=offset+40>=matches.size()
		nav.add_child(more)
	for b in matches.slice(offset,offset+40):
		var name:=Lang.t(DB.building(b.type).name)
		var row:=UI.hbox(7)
		content.add_child(row)
		row.add_child(UI.building_icon(b.type,30))
		row.add_child(label(name,175))
		row.add_child(label("%d, %d"%[b.cell.x,b.cell.y],98,UI.DIM))
		var st:=label("")
		row.add_child(st)
		status(st,b)
		rows.append([b,st])
		if g.strategy:
			row.add_child(UI.button("Показать",func():
				if b.dead:return
				g.player.position=b.center()
				g.cam_focus=b.center()
				g.hud.close("works")
				g.hud.open_building(b)))
		else:
			row.add_child(label(Lang.t("%.0f м")%World.dist(g.player.position,b.center()),84,UI.DIM))
	footer.text=Lang.t("Найдено: %d · обновите список после устранения проблем.")%matches.size()

func spin(parent:Control,n:int,minimum:int,maximum:int,cb:Callable):
	var control:=SpinBox.new()
	control.min_value=minimum
	control.max_value=maximum
	control.value=n
	control.custom_minimum_size.x=105
	parent.add_child(control)
	control.value_changed.connect(cb)

func eligible(b)->bool:
	return b.beh=="belt" and b.type!="main_bus" if page==2 else (b.beh in ["miner","crafter"] and b.subs.is_empty())

func setup_batch(tools):
	var types:=[]
	for b in g.factory.all:
		if eligible(b) and not b.type in types:types.append(b.type)
	types.sort()
	if types.is_empty():
		footer.text=Lang.t("Нет подходящих построек.")
		return
	if selected_type not in types:selected_type=types[0]
	var pick:=OptionButton.new()
	for t in types:pick.add_item(DB.building(t).name)
	pick.select(types.find(selected_type))
	pick.item_selected.connect(func(i):selected_type=types[i];quote())
	tools.add_child(pick)
	if page==2:
		var multiplier:=OptionButton.new()
		for i in range(1,10):multiplier.add_item("×%d  →  ×%d"%[i,i+1])
		multiplier.select(level-1)
		multiplier.item_selected.connect(func(i):level=i+1;quote())
		tools.add_child(multiplier)
	else:
		var items:Array=DB.data.items.keys()
		items.sort_custom(func(a,b):return DB.item_name(a)<DB.item_name(b))
		var watch:=OptionButton.new()
		for k in items:UI.item_option(watch,k)
		watch.select(items.find(item))
		watch.item_selected.connect(func(i):item=items[i];quote())
		tools.add_child(watch)
		var gates:=HFlowContainer.new()
		content.add_child(gates)
		gates.add_child(UI.label("Пуск при ≤",14))
		spin(gates,low,0,999999,func(n):low=int(n);quote())
		gates.add_child(UI.label("Пауза при ≥",14))
		spin(gates,high,1,1000000,func(n):high=int(n);quote())
		gates.add_child(UI.button("Снять правило",func():quote(true)))
	tools.add_child(UI.label("Лимит",14))
	spin(tools,limit,1,500,func(n):limit=int(n);quote())
	preview=UI.vbox(6)
	content.add_child(preview)
	quote()

func quote(remove:=false):
	if not is_instance_valid(preview):return
	UI.clear(preview)
	var group:=[]
	for b in g.factory.all:
		if not eligible(b) or b.type!=selected_type or b.dead:continue
		if page==2 and int(b.bstate.get("belt_level",1))!=level:continue
		if radius and World.dist(g.player.position,b.center())>radius*World.C:continue
		if remove and not b.cfg.has("stock_rule"):continue
		if not allowed(b):continue
		group.append(b)
	group.sort_custom(func(a,b):return World.dist(g.player.position,a.center())<World.dist(g.player.position,b.center()))
	var cells:=[]
	for b in group.slice(0,limit):cells.append(b.cell)
	draft={"cells":cells,"type":selected_type,"level":level if page==2 else 0,"rule":[] if remove or page==2 else [item,low,high]}
	preview.add_child(UI.section(Lang.t("Выбрано %d из %d · ближайшие к камере или герою")%[cells.size(),group.size()]))
	if cells.is_empty() or (page==3 and not remove and low>=high):
		footer.text=Lang.t("Измените выбор или пороги.")
		draft={}
		return
	if page==2:
		draft["price"]=price(group[0],cells.size())
		detail=HFlowContainer.new()
		preview.add_child(detail)
		footer.text=Lang.t("Усиление на одну ступень. Содержимое и направление лент сохраняются.")
	else:
		footer.text=Lang.t("Правило следит за запасом выбранного ресурса в штабе. Проверка раз в секунду. Текущий цикл сохраняется.")
		var summary:=UI.label(Lang.t("Снять правило") if remove else "%s · ≤ %d / ≥ %d"%[DB.item_name(item),low,high])
		var line:=UI.hbox()
		if not remove:line.add_child(UI.item_icon(item,30))
		line.add_child(summary)
		preview.add_child(line)
	var list:=UI.small(",  ".join(cells.slice(0,8).map(func(c):return str(c)))+(" …" if cells.size()>8 else ""))
	list.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	preview.add_child(list)
	confirm=UI.button("Подтвердить",submit)
	preview.add_child(confirm)
	update_cost()

func update_cost():
	if page!=2 or draft.is_empty():return
	var available:=[]
	for id in draft.price:available.append(g.factory.build_available(id))
	if detail.get_meta("available",[-1])==available:return
	detail.set_meta("available",available)
	UI.fill_cost(detail,draft.price,g.factory.build_available)
	confirm.disabled=not affordable(draft.price)

func price(b,count:int)->Dictionary:
	if g.flags.get("free_build",false):return {}
	var total:Dictionary=g.belt_upgrade_cost(b)
	for k in total:total[k]*=count
	return total

func affordable(cost:Dictionary)->bool:
	for k in cost:
		if g.factory.build_available(k)<cost[k]:return false
	return true

func allowed(b)->bool:
	if not Net.active():return true
	var net=Net._self()
	return net.deny("bcfg",{"b":b},net.actor_nick())==""

func submit():
	if draft.is_empty():return
	var result=g.cmd("works_batch",draft)
	draft={}
	UI.clear(preview)
	footer.text=Lang.t("Отправлено хозяину мира" if Net.is_client() else ("Готово" if result else "Состав группы или цена изменились. Обновите выбор."))
	preview.add_child(UI.button("Обновить",func():quote()))

func execute(a:Dictionary)->bool:
	var mirror:=Net.is_client()
	var f=g.factory
	var cells=a.get("cells")
	if not cells is Array or cells.is_empty() or cells.size()>500:return false
	var seen:={}
	var group:=[]
	var tier:=int(a.get("level",-1))
	if tier<0 or tier>9:return false
	for c in cells:
		if not c is Vector2i or seen.has(c):return false
		seen[c]=true
		var b=f.grid.get(c)
		if b==null or b.dead or b.cell!=c or b.type!=a.get("type") or (not mirror and not allowed(b)):return false
		if tier>0:
			if b.beh!="belt" or b.type=="main_bus" or int(b.bstate.get("belt_level",1))!=tier:return false
		elif b.beh not in ["miner","crafter"] or not b.subs.is_empty():return false
		group.append(b)
	if tier>0:
		var cost:=price(group[0],cells.size())
		if not mirror:
			if cost!=a.get("price") or not affordable(cost):return false
			f.pay_build(cost)
		for b in group:
			var paid:Dictionary=b.paid.duplicate() if b.paid is Dictionary else g._scaled_cost(b.type)
			for k in cost:paid[k]=int(paid.get(k,0))+int(cost[k])/cells.size()
			b.paid=paid
			f.reinforce(b,tier+1)
	else:
		var rule=a.get("rule")
		if not rule is Array:return false
		if not rule.is_empty() and (rule.size()!=3 or not rule[0] is String or not DB.data.items.has(rule[0]) or not rule[1] is int or not rule[2] is int or rule[1]<0 or rule[2]<=rule[1] or rule[2]>1000000):return false
		for b in group:
			b.bstate.erase("stock_stop")
			if rule.is_empty():b.cfg.erase("stock_rule")
			else:b.cfg.stock_rule=rule.duplicate()
		f._stock_rules()
	return true
