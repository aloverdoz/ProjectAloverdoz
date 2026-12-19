extends Node
## One authoritative ocean. All transfers settle on the host's simulation tick.
var n
var g
var homes:Dictionary={}
var grants:Dictionary={}
var proposals:Dictionary={}
var timers:Dictionary={}
var shield:Dictionary={}
var raids:Array=[]
var score:Dictionary={}
var serial:=0
var watch:=""
var _birds:={}
var selected:=""
var screen
var strip
var panel
var content
var previous:=""
var notices:=[]
var interval:=0.
var _ui_version:=""
var _altars:=[]
var _layout:=-1
var last:Dictionary={}
var refresh:=0.
var origin:=Vector3.ZERO
var tab:=0
const SIDE:=160
const RAID_COST:=[6000,9000,12000]
const RAIDS:=["Нашествие","Кислотный дождь","Землетрясение"]

func islands()->bool:
	return n!=null and n.mode!="" and n.room.get("start","") in ["islands","rivals"]
func versus()->bool:
	return islands() and n.room.start=="rivals"
func stop():
	if screen!=null:screen.queue_free()
	screen=null
	g=null
	strip=null
	panel=null
	previous=""
	grants.clear()
	proposals.clear()
	timers.clear()
	shield.clear()
	score.clear()
	raids.clear()
	homes.clear()
	notices.clear()
	last.clear()
	_birds.clear()
	_ui_version=""
	_layout=-1
	_altars.clear()
	watch=""
	selected=""
func start(game):
	g=game
	if n.mode=="" or g.island==null:return
	if islands():
		if not n.room.get("dedicated",false):homes[n.room.host]=g.world.center
		if n.mode=="client":
			for b in g.factory.all:
				if b.type=="outpost" and b.bstate.get("capital",false):
					homes[b.bstate.owner]=b.cell
					if b.bstate.owner==n.nick:
						g.factory.personal=b.inv
						g.factory.personal_b=b
			if not n.room.get("dedicated",false):homes[n.room.host]=g.world.center
		for b in g.factory.all:
			if b.type=="shore_cache" and owner(b.cell)==n.nick:g.island.cache_site=b
	if not n.dedicated:build_ui()
func state()->Dictionary:
	return {"shields":shield,"score":score,"timers":timers,"raids":raids}
func restore(d):
	for b in g.factory.all:
		if b.type=="outpost" and b.bstate.get("capital",false):
			homes[b.bstate.owner]=b.cell
			b.inv.per_item_cap=500
	if n.mode!="host":return
	shield=d.get("shields",{})
	score=d.get("score",{})
	timers=d.get("timers",{})
	raids=d.get("raids",[])
func owner(c:Vector2i)->String:
	var best:=""
	var dist:=INF
	for who in homes:
		var d:=c.distance_squared_to(homes[who])
		if d<dist:
			dist=d
			best=who
	return best
func base(who:String):
	if not islands() or (who==n.room.host and not n.room.get("dedicated",false)):return g.factory.hq
	if not homes.has(who):return null
	return g.factory.grid.get(homes[who])
func disconnected(who:String):
	if n.mode!="host":return
	for key in proposals.keys():
		if who in [proposals[key].a,proposals[key].b]:proposals.erase(key)
	grants.erase(who)
	for table in grants.values():table.erase(who)
func create(who:String):
	var i:=1
	var center:Vector2i=g.world.center
	var c:=center
	while true:
		c=center+Vector2i(i%8,i/8)*SIDE
		i+=1
		var ok:=true
		for tile in g.world.island_cells:
			if c.distance_squared_to(tile)<6400:ok=false;break
		if ok:break
	var land:=[]
	for x in range(-5,5):
		for z in range(-5,5):land.append(c+Vector2i(x,z))
	g.island.change_land(land,[])
	g.island.sync(land,[])
	g.cmd("coop_base",{"owner":who,"cell":c,"rc":Vector2i.ZERO})
func provision(b,who):
	b.inv.resize(0)
	homes[who]=b.cell
	b.bstate.capital=true
	b.inv.per_item_cap=500
	var cell:Vector2i=b.cell+Vector2i(-2,0)
	if not g.factory.grid.has(cell):
		var site=g.factory.place("shore_cache",cell,0)
		if who==n.nick:g.island.cache_site=site
func permit(action:String,a:Dictionary,who:String)->String:
	if not islands() or g==null or homes.is_empty():return ""
	if action=="coop_base":return "" if who==n.nick and n.mode=="host" else "Только сервер"
	if action in ["depot_upgrade","shore_move","sort_hq"] and base(who)!=g.factory.hq:return "Используйте свой аванпост"
	if action=="place" and a.get("type","")=="outpost":return "Аванпост уже есть"
	if action=="works_batch":
		for c in a.get("cells",[]):
			if not c is Vector2i or owner(c)!=who:return "Чужой остров"
	var cells:=[]
	for k in a:
		var val=a[k]
		if val is Vector2i:cells.append(val)
		elif val is Object and "cell" in val:
			cells.append(val.cell)
	for c in cells:
		var target:=owner(c)
		if target=="" or target==who:continue
		if action in ["mbuy","msell","pay","gift","coop_base"]:continue
		if action=="place" and not versus() and grants.get(target,{}).get(who,false) and not g.factory.grid.has(c) and a.get("type","") not in ["outpost","sacrifice"]:continue
		return "Чужой остров · запросите помощь в строительстве"
	if a.get("cell") is Vector2i:
		var c:Vector2i=a.cell
		if action in ["shore_expand","place"] and homes.has(who) and owner(c)==who:
			var diff:Vector2i=(c-homes[who]).abs()
			if maxi(diff.x,diff.y)>SIDE/2-9:return "Граница острова"
		if action in ["demolish","shore_excavate"] and (c in homes.values() or g.factory.grid.get(c)==base(who)):return "Центр острова"
	return ""

func report(who:String,msg:String):
	var pid:int=g.coop.peer_of(who) if who!=n.nick else 1
	if pid==1:message(msg)
	elif pid>1:message.rpc_id(pid,msg)
@rpc("authority","call_remote","reliable")
func message(msg:String):
	if g==null:return
	notices.push_front(msg)
	if notices.size()>5:notices.pop_back()
	g.notify(msg,UI.ACCENT)
	if panel and panel.visible and selected=="":render()
func send(op:String,p:Dictionary={}):
	if n.mode=="host":handle(n.nick,op,p)
	else:request.rpc_id(1,op,p)
@rpc("any_peer","call_remote","reliable")
func request(op:String,p:Dictionary):
	var pid:=multiplayer.get_remote_sender_id()
	if n.mode!="host" or not n.peers.has(pid) or g==null or not islands():return
	handle(n.peers[pid].nick,op,p)
func online(who:String)->bool:
	for x in n.peers.values():
		if x.nick==who:return true
	return false
func valid(id:String)->bool:
	return id=="credits" or (DB.data.items.has(id) and DB.stack_of(id)>1 and not DB.personal_item(id))
func funds(who:String,id:String)->int:
	if id=="credits":return n.wallet_get(who)
	var b=base(who)
	return b.inv.count(id) if b else 0
func fits(who,id,count)->bool:
	return id=="credits" or base(who).inv.can_add(id,count)
func transfer(a,b,id,count):
	if count<=0:return
	if id=="credits":
		n.wallet_add(a,-count)
		n.wallet_add(b,count)
	else:
		base(a).inv.remove(id,count)
		base(b).inv.add(id,count)
func settle(d)->bool:
	if not online(d.a) or not online(d.b) or not base(d.a) or not base(d.b):return false
	if funds(d.a,d.give)<d.qty or funds(d.b,d.want)<d.price:return false
	if not fits(d.b,d.give,d.qty) or (d.price>0 and not fits(d.a,d.want,d.price)):return false
	transfer(d.a,d.b,d.give,d.qty)
	transfer(d.b,d.a,d.want,d.price)
	for who in [d.a,d.b]:report(who,"✓ "+summary(d))
	return true
func handle(who:String,op:String,p:Dictionary):
	if not islands() or not base(who):return
	var dest:=str(p.get("to",""))
	var other:=online(dest) and dest!=who and base(dest)!=null
	if op=="grant" and other and not versus():
		if not grants.has(who):grants[who]={}
		grants[who][dest]=not grants[who].get(dest,false)
		report(dest,who+(" · стройка разрешена" if grants[who][dest] else " · доступ закрыт"))
		broadcast()
	if op in ["offer","answer","power"] and not n.room.get("trade",true):return
	if op=="offer" and other:
		var give:=str(p.get("give",""))
		var want:=str(p.get("want",""))
		var qty:=clampi(int(p.get("qty",1)),1,100000000)
		var price:=clampi(int(p.get("price",0)),0,100000000)
		if not valid(give) or not valid(want) or (price>0 and want==give):return report(who,Lang.t("Выберите разные ресурсы"))
		if funds(who,give)<qty:return report(who,"Не хватает в хранилище")
		var d:={"a":who,"b":dest,"give":give,"want":want,"qty":qty,"price":price,"ttl":120.,"left":5 if price>0 and p.get("series",false) else 1,"live":false}
		if price==0:
			if not settle(d):report(who,"Нет места для груза")
			return
		for k in proposals.keys():
			if proposals[k].a==who and proposals[k].b==dest:
				if proposals[k].live:return report(who,Lang.t("Сначала отмените поставки"))
				proposals.erase(k)
		serial+=1
		proposals[serial]=d
		report(dest,"Обмен · "+summary(d))
		report(who,"Отправлено · "+summary(d))
		broadcast()
	if op=="answer":
		var key:=int(p.get("key",0))
		var d=proposals.get(key)
		if not d or who not in [d.a,d.b]:return
		if p.get("yes",false):
			if who!=d.b or d.live:return
			proposals.erase(key)
			if not settle(d):
				for u in [d.a,d.b]:report(u,"Сделка отменена · проверьте запасы и место")
			elif d.left>1:
				d.left-=1
				d.ttl=60.
				d.live=true
				proposals[key]=d
				_ui_version=""
		else:
			proposals.erase(key)
			report(d.a if who==d.b else d.b,"Сделка отменена")
		broadcast()
	if op=="power":
		var buy=station(who,"buy")
		var sell=station(dest,"sell") if other else null
		if not buy:return report(who,"Постройте опору покупки энергии")
		var cfg:Dictionary=buy.cfg.duplicate()
		if dest=="":
			cfg.erase("from")
		elif sell and float(sell.cfg.get("price",1))==float(p.get("rate",-1)):
			cfg.from=[sell.cell.x,sell.cell.y]
			cfg.kw=clampi(int(p.get("kw",1)),1,5000)
			cfg.limit_price=float(p.rate)
		else:return report(who,"Проверьте цену и опору продавца")
		buy.cfg=cfg
		n._bcast_cmd("bcfg",n._pack({"b":buy,"cfg":cfg}))
		report(who,"✓ Энергия")
	if not versus():return
	if op=="shield" and n.wallet_get(who)<4000:return report(who,"Не хватает кредитов")
	if op=="shield" and float(shield.get(who,0))<=0 and n.wallet_get(who)>=4000:
		n.wallet_add(who,-4000)
		shield[who]=90.
		report(who,"Щит · 90 с")
	if op=="raid" and other:
		var k:=int(p.get("raid",-1))
		if k<0 or k>2:return
		if k==0 and not g.module("monsters"):return report(who,"Монстры отключены")
		if float(timers.get(who,0))>0 or float(shield.get(dest,0))>0:return report(who,"Защита или перезарядка")
		if n.wallet_get(who)<RAID_COST[k]:return report(who,"Не хватает кредитов")
		n.wallet_add(who,-RAID_COST[k])
		timers[who]=120.
		raids.append({"a":who,"b":dest,"k":k,"wait":20.})
		report(dest,who+" · "+RAIDS[k]+" · 20 с")
		report(who,"✓ "+RAIDS[k])
	if op=="altar":
		var c=p.get("cell")
		var b=g.factory.grid.get(c)
		if not b or b.type!="sacrifice" or owner(c)!=who or (dest!="" and dest!="*" and not other):return
		b.bstate.victim=dest
		report(who,"Жертвенник → "+dest)
func station(who:String,kind:String):
	for b in g.factory.power_nodes:
		if not b.dead and g.coop.trade_kind(b)==kind and g.coop.owner_of(b)==who:return b
	return null
func broadcast():
	var list:={}
	for p in n.peers.values():
		var who:String=p.nick
		var b=base(who)
		if not b:continue
		var se=station(who,"sell")
		list[who]={"price":float(se.cfg.get("price",1)) if se else -1.,"kw":float(se.cfg.get("kw",20)) if se else 0.,"shield":ceili(shield.get(who,0.)),"score":score.get(who,0)}
	var sig:=str(list,proposals.keys(),grants,n.peers.keys())
	if sig==_ui_version:return
	_ui_version=sig
	for pid in n.peers:
		var who:String=n.peers[pid].nick
		var mine:={}
		for key in proposals:
			var d=proposals[key]
			if who in [d.a,d.b]:mine[key]=d
		if pid==1:last=list
		else:update_view.rpc_id(pid,list,mine,grants)
@rpc("authority","call_remote","reliable")
func update_view(data:Dictionary,offers:Dictionary,allowed:Dictionary):
	if not islands():return
	var changed:=proposals!=offers or grants!=allowed
	last=data
	proposals=offers
	grants=allowed
	if changed and panel and panel.visible and selected=="":render()
func assault(d):
	var dest:String=d.b
	var b=base(dest)
	if not b or not online(dest) or shield.get(dest,0)>0:
		report(d.a,"Атака отражена")
		return
	var k:=int(d.k)
	if k==0:
		var spots:=[]
		for c in g.island.shore:
			if owner(c)==dest:spots.append(c)
		if spots.is_empty():return
		var at:=World.cell_to_world(spots.pick_random())
		for j in 8:
			var e=g.enemies.spawn("crawler" if j<6 else "spitter",at+Vector3(randf_range(-1,1),0,randf_range(-1,1)))
			if e:e.target=b;e.retarget=8.
	else:
		var candidates:=[]
		for m in g.factory.all:
			if m.dead or m==b or m.beh=="hq" or m.type in ["shore_cache","outpost"] or owner(m.cell)!=dest:continue
			if k==1 and m.beh not in ["generator","crafter","miner","turret"]:continue
			candidates.append(m)
		candidates.shuffle()
		for m in candidates.slice(0,12 if k==1 else 24):
			g.factory.damage(m,minf(maxf(0,m.hp-1),m.hp*(.35 if k==1 else .2)))
	shield[dest]=60.
	score[d.a]=int(score.get(d.a,0))+1
	report(dest,RAIDS[k]+" · "+str(d.a))
func sacrifice(b):
	var who:String=owner(b.cell)
	var dest:String=b.bstate.get("victim","")
	if dest=="" or not online(who):return
	var targets:=[]
	for p in n.peers.values():
		if p.nick!=who and (dest=="*" or p.nick==dest) and base(p.nick) and shield.get(p.nick,0)<=0:targets.append(p.nick)
	var factor:=4 if dest=="*" else 2
	for id in b.inv.totals():
		if not valid(id):continue
		var amount:=mini(50,floori(b.inv.count(id)/float(factor)))
		if amount<=0:continue
		var spent:=0
		for victim in targets:
			var loss:=mini(amount,funds(victim,id))
			if loss<=0:continue
			base(victim).inv.remove(id,loss)
			spent=maxi(spent,loss)
			report(victim,"−%d %s · %s"%[loss,title(id),who])
		if spent>0:
			b.inv.remove(id,spent*factor)
			return
func _process(dt):
	if g==null or n.mode=="" or g.island==null:return
	refresh-=dt
	if refresh<=0:
		refresh=.5
		if strip:
			if DisplayServer.get_name()!="headless" and islands() and g.camera:
				var c:=World.world_to_cell(g.cam_focus)
				var near:=owner(c)
				if homes.has(near) and homes[near]!=g.world.center and not _birds.has(near):
					var flock=preload("res://scripts/seabirds.gd").new()
					flock.position=World.cell_to_world(homes[near])
					g.add_child(flock)
					_birds[near]=flock
			if watch!="" and not online(watch):visit(n.nick)
			cards()
	if not islands() or n.mode!="host" or g.get_tree().paused:return
	interval+=dt
	if interval<1.:return
	var elapsed:=interval
	interval=0
	for key in proposals.keys():
		proposals[key].ttl-=elapsed
		if proposals[key].ttl<=0:
			var d=proposals[key]
			proposals.erase(key)
			if d.live and n.room.get("trade",true):
				if not settle(d):
					for who in [d.a,d.b]:report(who,"Сделка отменена · проверьте запасы и место")
				elif d.left>1:
					d.left-=1
					d.ttl=60.
					proposals[key]=d
					_ui_version=""
	if versus():
		for table in [shield,timers]:
			for key in table:table[key]=maxf(0.,table[key]-elapsed)
		for d in raids.duplicate():
			d.wait-=elapsed
			if d.wait<=0:
				raids.erase(d)
				assault(d)
		if _layout!=g.factory.rev:
			_layout=g.factory.rev
			_altars=g.factory.machines.filter(func(m):return m.type=="sacrifice")
		for b in _altars:
			if not b.dead:sacrifice(b)
	broadcast()
func title(id:String)->String:
	return Lang.t("Кредиты" if id=="credits" else DB.item(id).get("name",id))
func summary(d)->String:
	return "%s → %s   %d × %s"%[d.a,d.b,d.qty,title(d.give)]+(" ⇄ %d × %s"%[d.price,title(d.want)] if d.price else "")
func _input(e):
	if panel and panel.visible and e is InputEventKey and e.pressed and e.keycode==KEY_ESCAPE:
		panel.hide()
		get_viewport().set_input_as_handled()
func build_ui():
	screen=CanvasLayer.new()
	screen.layer=7
	g.add_child(screen)
	strip=UI.hbox(5)
	screen.add_child(strip)
	strip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	strip.grow_horizontal=Control.GROW_DIRECTION_BEGIN
	strip.position=Vector2(g.get_viewport().get_visible_rect().size.x-220,8)
	panel=UI.panel(.99)
	screen.add_child(panel)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal=Control.GROW_DIRECTION_BOTH
	panel.grow_vertical=Control.GROW_DIRECTION_BOTH
	var sc:=ScrollContainer.new()
	panel.add_child(sc)
	sc.custom_minimum_size=Vector2(minf(570,g.get_viewport().get_visible_rect().size.x-60),minf(450,g.get_viewport().get_visible_rect().size.y-100))
	content=UI.vbox(9)
	content.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	sc.add_child(content)
	panel.hide()
	cards()
func cards():
	var sig:=str(n.peers.keys(),watch,proposals.keys(),tab,g.hud.any_window_open(),g.get_viewport().get_visible_rect().size)
	strip.visible=not g.hud.any_window_open()
	if sig==previous:return
	previous=sig
	UI.clear(strip)
	var btn:=UI.button("⚑ %d"%n.peers.size()+("  +%d"%proposals.size() if proposals.size()>0 else ""),func():open(""))
	strip.add_child(btn)
	if watch!="":
		strip.add_child(UI.button("⌂ "+Lang.t("Домой"),func():visit(n.nick)))
		strip.add_child(UI.button("▤",func():g.blueprints.begin_select(),Lang.t("Чертежи")))
	else:
		for p in n.peers.values():
			if p.nick==n.nick or strip.get_child_count()>=(2 if g.get_viewport().get_visible_rect().size.x<1400 else 3):continue
			var who:String=p.nick
			var card:=UI.button(who.left(10),func():visit(who))
			card.custom_minimum_size.x=76
			card.add_theme_color_override("font_color",Color.from_string(p.color,UI.ACCENT))
			strip.add_child(card)
func visit(who:String):
	if not g.strategy and not islands():
		g.coop.toggle_panel()
		panel.hide()
		return
	var home=base(who)
	if not home:return
	var pos:Vector3=home.center()
	if not islands() and who!=n.nick:
		var pl=g.coop.hero_of(who)
		if pl:pos=pl.position
	if who==n.nick:
		pos=origin if watch!="" else pos
		watch=""
	else:
		if watch=="":origin=g.player.position
		watch=who
	if g.strategy:
		g.player.position=pos
		g.player.move_dir=Vector3.ZERO
	g.cam_focus=pos
	panel.hide()
	previous=""
func camera_pos()->Vector3:
	if watch!="" and not g.strategy and base(watch):return base(watch).center()
	return g.player.position
func open(who:String):
	selected=who
	tab=0
	panel.show()
	render()
func line(txt:String):
	var l:=UI.label(Lang.t(txt),14)
	l.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	content.add_child(l)
func button(txt:String,cb:Callable):
	content.add_child(UI.button(Lang.t(txt),cb))
func number(row,value:int,maxval:=100000000):
	var box:=SpinBox.new()
	box.max_value=maxval
	box.value=value
	box.custom_minimum_size.x=125
	row.add_child(box)
	return box
func picker(row,only_stock:bool):
	var col:=UI.vbox(3)
	col.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var search:=LineEdit.new()
	search.placeholder_text=Lang.t("Поиск по ресурсам")
	col.add_child(search)
	var ob:=OptionButton.new()
	ob.clip_text=true
	ob.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var keys:Array=["credits"]
	var store=base(n.nick)
	var ids:Array=store.inv.totals().keys() if only_stock and store else DB.data.items.keys()
	ids.sort_custom(func(a,b):return title(a)<title(b))
	for id in ids:
		if valid(id) and id!="credits":keys.append(id)
	var populate:=func(q:String):
		ob.clear()
		var shown:=[]
		for id in keys:
			if not q.is_empty() and not title(id).to_lower().contains(q.to_lower()):continue
			shown.append(id)
			ob.add_item(title(id)+(" × "+str(funds(n.nick,id)) if only_stock else ""))
		if shown.is_empty():
			shown.append("")
			ob.add_item("—")
		ob.set_meta("ids",shown)
	populate.call("")
	search.text_changed.connect(populate)
	col.add_child(ob)
	return ob
func render():
	UI.clear(content)
	var top:=UI.hbox(6)
	content.add_child(top)
	top.add_child(UI.button("⚑ "+Lang.t("Игроки"),func():open("")))
	if selected!="":top.add_child(UI.button("◉ "+selected.left(18),func():visit(selected)))
	top.add_child(UI.button("×",func():panel.hide()))
	if selected=="":
		line("Обмен через аванпост или Монумент · предложения действуют 120 с" if islands() else "Общий мир · выберите игрока")
		if islands():
			button("Помочь с поставкой для берега",func():g.cmd("shore_offer",{}))
			if versus():line("⚔ %d   ◇ %d с"%[last.get(n.nick,{}).get("score",0),last.get(n.nick,{}).get("shield",0)])
		else:button("Торговля и подарки",func():panel.hide();g.coop.toggle_panel())
		for p in n.peers.values():
			var who:String=p.nick
			if who==n.nick:continue
			var row:=UI.hbox(6)
			content.add_child(row)
			row.add_child(UI.button("◉ "+who.left(18),func():visit(who)))
			if islands():row.add_child(UI.button(Lang.t("Обмен")+" · ⚡"+(" · ⚔" if versus() else ""),func():open(who)))
			if versus():row.add_child(UI.label("⚔ %d   ◇ %d с"%[last.get(who,{}).get("score",0),last.get(who,{}).get("shield",0)]))
	elif islands():
		var tabs:=UI.hbox(6)
		content.add_child(tabs)
		for i in (3 if versus() else 2):
			tabs.add_child(UI.button(Lang.t(["Обмен","Энергия","Атака"][i]),func():tab=i;render()))
		if tab<2 and not n.room.get("trade",true):line("Торговля выключена в правилах комнаты")
		elif tab==0:
			line("Отдаю · со своего склада")
			var row:=UI.hbox(6)
			content.add_child(row)
			var give=picker(row,true)
			var qty=number(row,10)
			line("Получаю · 0 для подарка")
			var row2:=UI.hbox(6)
			content.add_child(row2)
			var want=picker(row2,false)
			var price=number(row2,0)
			var series:=CheckBox.new()
			series.text=Lang.t("Договор · 5 обменов раз в минуту")
			content.add_child(series)
			button("Отправить",func():send("offer",{"to":selected,"give":give.get_meta("ids")[give.selected],"qty":int(qty.value),"series":series.button_pressed,"want":want.get_meta("ids")[want.selected],"price":int(price.value)}))
			if not versus():
				button("Запретить стройку" if grants.get(n.nick,{}).get(selected,false) else "Разрешить стройку на моём острове",func():send("grant",{"to":selected});panel.hide())
			line("◉ Обзор · копируйте участок обычным чертежом и вернитесь домой для установки.")
		elif tab==1:
			var quote=last.get(selected,{})
			var mine=station(n.nick,"sell")
			if mine:
				button("Настроить продажу",func():panel.hide();g.hud.open_building(mine))
			line("Опоры «Продажа энергии» и «Покупка энергии» должны быть подключены каждая к своей сети.")
			if quote.get("price",-1)>=0:
				line("%s · %s кВт · %s ¢/кВт·мин"%[selected,quote.kw,quote.price])
				var row:=UI.hbox(6)
				content.add_child(row)
				var kw=number(row,mini(10,int(quote.kw)),int(quote.kw))
				row.add_child(UI.button("Подключить",func():send("power",{"to":selected,"rate":quote.price,"kw":int(kw.value)})))
			button("Отключить",func():send("power"))
		else:
			for i in 3:button("%s   %d ¢"%[RAIDS[i],RAID_COST[i]],func():send("raid",{"to":selected,"raid":i}))
			line("Предупреждение за 20 с · перезарядка 120 с. После удара цель защищена 60 с.")
			button("Щит · 90 с · 4000 ¢",func():send("shield"))
			line("Жертвенник · подведите ленту. Выберите цель ниже для всех своих жертвенников.")
			for target in [selected,"*",""]:
				button(target if target==selected else ("Все соперники" if target=="*" else "Остановить"),func():
					for b in g.factory.machines:
						if b.type=="sacrifice" and owner(b.cell)==n.nick:send("altar",{"cell":b.cell,"to":target}))
	for key in proposals:
		var d=proposals[key]
		if n.nick not in [d.a,d.b]:continue
		line(summary(d)+("   ·   ×%d / 60 с"%d.left if d.live or d.left>1 else ""))
		var row:=UI.hbox(6)
		content.add_child(row)
		if d.b==n.nick and not d.live:row.add_child(UI.button("Принять",func():send("answer",{"key":key,"yes":true});panel.hide()))
		row.add_child(UI.button("Отменить",func():send("answer",{"key":key});panel.hide()))
	for msg in notices:line(msg)
