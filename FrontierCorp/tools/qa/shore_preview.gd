extends Node

func _ready() -> void:
	capture.call_deferred()

func capture() -> void:
	DB.set_meta("new_game",{"seed":7319,"size":128,"map_mode":"ocean"})
	var game=load("res://scenes/main.tscn").instantiate()
	add_child(game)
	await get_tree().process_frame
	game.tutorial.active=false
	game.tutorial.card.hide()
	var c:Vector2i=game.world.center
	game.strategy=true
	game.player.position=World.cell_to_world(c)
	game.cam_dist=24.
	game.cam_dist_target=24.
	game.cam_focus=game.player.position
	for spot in [["furnace",Vector2i(-2,1)],["chest",Vector2i(2,2)]]:
		if game.factory.can_place(spot[0],c+spot[1])=="":
			game.factory.place(spot[0],c+spot[1],0)
	game.hud.root.hide()
	for i in 30: await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg(ProjectSettings.globalize_path("res://previews/shore-yard.jpg"),.93)
	get_tree().quit()
