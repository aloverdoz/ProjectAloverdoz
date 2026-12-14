extends RefCounted

const Rules=preload("res://scripts/server_settings.gd")
const DIFFS=preload("res://scripts/menu.gd").DIFFS
const MODULES=["survival","durability","finite_ammo","melee","boosters","events","pollution","npcs","orders","climate","fusion","hazards","tuning","ufo"]
const GROUPS=[
	["Монстры и волны",["waves/interval","waves/interval_min","waves/interval_step","waves/base_count","waves/growth","waves/night_mult","waves/hp_growth","settings/monster_chase_time","settings/monster_calm_time","settings/monster_attack_buildings","settings/pollution_k","settings/pollution_cap","waves/rush/enabled"]],
	["Экономика",["settings/world_bonus/sell","settings/market_recover","settings/market_sell_drop","settings/order_check","settings/order_spread","settings/order_life","settings/rep_trade","settings/rep_gift_per","settings/npc_max","settings/npc_return_chance"]],
	["Производство",["settings/world_bonus/gather","settings/world_bonus/craft_speed","settings/world_bonus/machine_speed","settings/world_bonus/build_cost","settings/world_bonus/build_hp","settings/auto_wire","settings/wire_length","settings/hq_station_radius","settings/craft_queue_max","settings/blueprint_max","settings/need_flat","settings/nodes_block_build","settings/tech_ui/free"]],
	["Выживание",["settings/world_bonus/damage","settings/world_bonus/regen","settings/world_bonus/xp","settings/world_bonus/move","settings/world_bonus/hunger","settings/hunger_rate","settings/thirst_rate","settings/starve_damage","settings/death/*","settings/drop_lifetime","settings/pickup_radius","settings/wade","settings/wade_speed"]],
	["Мир и погода",["world/day_length","settings/season_look","settings/fog_reveal_radius","events/*/chance"]]
]
var g
var revision:=0
var sent:={}
func _init(game):
	g=game

func install(ov:Dictionary,mods:Dictionary):
	g.rules_ov=ov.duplicate(true)
	g.ng_modules=mods.duplicate()
	if Net.active():
		Net._self().room["ov"]=ov.duplicate(true)
		Net._self().room["modules"]=mods.duplicate()
	Rules.apply(ov)
	g.difficulty=float(ov.get("settings/difficulty",g.difficulty))
	g.day_length=maxf(1,float(DB.data.world.get("day_length",g.day_length)))
	revision+=1

func commit(changes:Dictionary,mods:Dictionary,raid:bool):
	if Net.is_client():return
	var ov:Dictionary=(Net._self().room.get("ov",{}) if Net.active() else g.rules_ov).duplicate(true)
	var modules:Dictionary=g.ng_modules.duplicate()
	if Net.active():modules.merge(Net._self().room.get("modules",{}),true)
	modules.merge(mods,true)
	ov.merge(changes,true)
	var before:bool=g.brood.active()
	var enabled:bool=modules.monsters and (raid if g.island!=null else float(ov["settings/difficulty"])>0.3)
	if before and not enabled:g.brood.set_enabled(false)
	install(ov,modules)
	if modules.monsters:
		if enabled!=before or g.brood.override_mode<0:g.brood.set_enabled(enabled)
	g.notify("Правила мира применены",Color.AQUAMARINE)

func check(box,text:String,value:bool,cb:Callable)->CheckBox:
	var c:=CheckBox.new()
	c.text=text
	c.button_pressed=value
	c.toggled.connect(cb)
	box.add_child(c)
	return c

func panel(box):
	UI.clear(box)
	if Net.is_client():
		box.add_child(UI.small("Настройку меняет хозяин мира."))
		return
	var mods:={"monsters":g.module("monsters"),"waves":g.module("waves")}
	var changes:={"settings/difficulty":g.difficulty}
	var head:=UI.hbox(5)
	box.add_child(head)
	head.add_child(UI.label("Сложность",15))
	var difficulty:=OptionButton.new()
	head.add_child(difficulty)
	var found:=false
	for entry in DIFFS:
		difficulty.add_item(Lang.t(entry[0]))
		if is_equal_approx(g.difficulty,float(entry[1])):
			found=true
			difficulty.select(difficulty.item_count-1)
	if not found:
		difficulty.add_item("×%s"%g.difficulty)
		difficulty.select(DIFFS.size())
	var toggles:=HFlowContainer.new()
	box.add_child(toggles)
	var monsters:=check(toggles,"Монстры на карте",mods.monsters,func(v):mods.monsters=v)
	var waves:=check(toggles,"Волны монстров",mods.waves,func(v):mods.waves=v)
	var raid:=check(toggles,"Острова с жуками",g.brood.active(),func(v):
		if v:monsters.button_pressed=true)
	raid.visible=g.island!=null
	monsters.toggled.connect(func(on):
		if not on:raid.button_pressed=false
		waves.disabled=not on or changes["settings/difficulty"]<=0.3)
	waves.disabled=not mods.monsters or g.difficulty<=0.3
	difficulty.item_selected.connect(func(i):
		changes["settings/difficulty"]=DIFFS[i][1] if i<DIFFS.size() else g.difficulty
		waves.disabled=not mods.monsters or changes["settings/difficulty"]<=0.3)
	var info:=UI.small("На мирной сложности волны выключены. Уже появившиеся враги остаются. После применения сохраните мир.")
	info.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	box.add_child(info)
	var apply:=UI.button("Применить",func():
		commit(changes,mods,raid.button_pressed)
		panel.call_deferred(box))
	head.add_child(apply)
	var nav:=HFlowContainer.new()
	box.add_child(nav)
	var body:=UI.vbox(4)
	box.add_child(body)
	var group:=ButtonGroup.new()
	for idx in range(-1,GROUPS.size()):
		var tab:=UI.button("Модули" if idx<0 else GROUPS[idx][0],func():
			UI.clear(body)
			if idx<0:module_page(body,mods)
			else:
				for field in Rules.entries(GROUPS[idx][1]):
					if field.has("header"):body.add_child(UI.section(field.header))
					else:field_row(body,field,changes))
		tab.toggle_mode=true
		tab.button_group=group
		tab.button_pressed=idx<0
		nav.add_child(tab)
	module_page(body,mods)

func module_page(body,mods):
	var list:=HFlowContainer.new()
	body.add_child(list)
	for m in Rules.module_list():
		var id:String=m[0]
		if id not in MODULES:continue
		var c:=check(list,m[1],mods.get(id,g.module(id)),func(on):mods[id]=on)
		c.tooltip_text=m[2]
		c.custom_minimum_size.x=238

func field_row(body,e,changes):
	var path:String=e.path
	var ov:Dictionary=Net._self().room.get("ov",{}) if Net.active() else g.rules_ov
	var cur=changes.get(path,ov.get(path,Rules.base(path)))
	var row:=UI.hbox(6)
	body.add_child(row)
	var title:=UI.label(e.label,14)
	title.tooltip_text=e.hint
	title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	title.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	row.add_child(title)
	if e.kind=="bool":
		check(row,"",bool(cur),func(v):changes[path]=v)
	elif e.kind.begins_with("enum:"):
		var menu:=OptionButton.new()
		var items:=Rules.enum_items(e.kind)
		for opt in items:
			menu.add_item(Lang.t(str(opt[1])))
			if str(cur)==str(opt[0]):menu.select(menu.item_count-1)
		menu.item_selected.connect(func(i):changes[path]=items[i][0])
		row.add_child(menu)
	else:
		var sp:=SpinBox.new()
		sp.custom_minimum_size.x=150
		sp.step=1 if e.kind=="int" else 0.001
		sp.min_value=-0.9 if "/world_bonus/" in path else 0
		if path=="world/day_length":sp.min_value=60
		elif path in ["waves/interval","waves/interval_min","settings/order_check","settings/order_life","settings/craft_queue_max"]:sp.min_value=1
		sp.max_value=maxf(float(cur),1 if path.ends_with("/chance") else (10 if "/world_bonus/" in path else (500 if path.begins_with("waves/") else 100000)))
		sp.value=float(cur)
		sp.value_changed.connect(func(v):changes[path]=Rules.coerce(e.kind,v))
		row.add_child(sp)
