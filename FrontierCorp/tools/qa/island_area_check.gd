extends SceneTree
## Run with godot --headless --script res://tools/qa/island_area_check.gd in an isolated data directory.

var failed := false

func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, label: String) -> void:
	if not ok:
		failed = true
		push_error(label)
	else:
		print("PASS ", label)


func run() -> void:
	root.size = Vector2i(1280,720)
	root.get_node("DB").set_meta("new_game", {"map_mode":"ocean","size":128,"seed":7319})
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var f = game.factory
	var hud = game.hud
	var world = game.world
	hud.close_all()
	var center: Vector2i = world.center
	var corner := center + Vector2i(-3,2)
	var site := center + Vector2i(3,1)
	world.remove_node(site)
	world.set_deposit(site,0)
	var deposits: Dictionary = world.deposit.duplicate(true)
	var land: Dictionary = world.island_cells.duplicate(true)
	var monument = f.hq
	var cache = game.island.cache_site
	var inside = f.place("belt",corner,0)
	var outside = f.place("belt",corner+Vector2i.LEFT,0)
	game.flags.free_build = false
	game.hover_cell = corner
	game.build_type = "belt"
	hud._update_shortage()
	check(hud.shortage_panel.visible and "×30" in hud.shortage_label.text, "reinforcement deficit")
	game.ui_action("demolish")
	game.toggle_demolition_target()
	check(game.demolish_land, "single land tile")
	game.toggle_demolition_target()
	check(game.demolish_area, "area mode")
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	for confirm in [false,true]:
		game.hover_cell = center + Vector2i(4,-4)
		game.lmb = true
		game._click_world()
		game.hover_cell = corner
		game._drag_world()
		check(game.area_rect().size == Vector2i(8,7), "reverse drag, inclusive corners")
		game._input_impl(release)
		check(not inside.dead and is_instance_valid(hud.field_dialog), "wait for confirmation")
		if not is_instance_valid(hud.field_dialog): break
		if confirm:
			hud.field_dialog.confirmed.emit()
		else:
			hud.field_dialog.canceled.emit()
		await process_frame
		check(inside.dead == confirm and not outside.dead, "selection boundary and cancel")
		check(not monument.dead and not cache.dead, "protected structures")
		check(world.deposit.has(site) and world.deposit == deposits and world.island_cells == land, "deposits and land")
	if failed:
		quit(1)
	else:
		game.quit_game()
