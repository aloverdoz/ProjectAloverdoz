extends Node
## Один музыкальный пульт на меню и мир. Оба голоса работают через шину Music.
var voices: Array[AudioStreamPlayer] = []
var current := 0
var playlist := []
var queue := []
var track := ""
var duration := 4.0
var gain := 1.0
var fade_length := 0.0
var fade_start := 0
var outgoing_gain := 0.0
var changing := false
var disabled_tracks := {}
var external_tracks: Array = []
var external_library := false

static func shared():
	var deck = DB.get_node_or_null("BackgroundMusic")
	if deck == null:
		deck = new()
		deck.name = "BackgroundMusic"
		DB.add_child(deck)
	return deck

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var folder := OS.get_executable_path().get_base_dir().path_join("sound")
	var dir := DirAccess.open(folder)
	if dir != null:
		external_library = true
		for file in dir.get_files():
			if file.get_extension().to_lower() in ["mp3","ogg","wav"]:
				external_tracks.append(folder.path_join(file))
	for i in 2:
		var voice := AudioStreamPlayer.new()
		voice.bus = "Music"
		add_child(voice)
		voices.append(voice)

func configure(tracks: Array, seconds: float, db: float) -> void:
	if Net.dedicated or get_tree().has_meta("audio_shutdown"): return
	duration = clampf(seconds,.1,30.)
	gain = db_to_linear(clampf(db,-80.,6.))
	if external_library: tracks = external_tracks
	if tracks == playlist: return
	playlist = tracks.duplicate()
	queue.clear()
	disabled_tracks.clear()
	if playlist.is_empty():
		for v in voices: v.stop()
		changing = false
	elif not track in playlist or not voices[current].playing:
		advance(duration)

func load_song(path: String) -> AudioStream:
	var full := ModelLib.resolve_path(path)
	var song: AudioStream
	if full.begins_with("res://") and ResourceLoader.exists(full):
		song = load(full) as AudioStream
	elif FileAccess.file_exists(full):
		match full.get_extension().to_lower():
			"mp3": song = AudioStreamMP3.load_from_file(full)
			"ogg": song = AudioStreamOggVorbis.load_from_file(full)
			"wav": song = AudioStreamWAV.load_from_file(full)
	return song

func advance(seconds: float) -> void:
	if queue.is_empty():
		queue = playlist.filter(func(p): return not disabled_tracks.has(p))
		queue.shuffle()
		if queue.size()>1 and queue.back()==track: queue.push_front(queue.pop_back())
	while not queue.is_empty():
		var path: String = queue.pop_back()
		var song := load_song(path)
		if song == null or song.get_length() <= 0.:
			disabled_tracks[path] = true
			continue
		var old := voices[current]
		var has_tail := old.playing
		current = 1-current
		var voice := voices[current]
		voice.stop()
		voice.stream = song
		voice.volume_linear = 0.
		voice.play()
		track = path
		outgoing_gain = old.volume_linear if has_tail else 0.
		fade_length = maxf(.025,minf(seconds,song.get_length()*.45)) if has_tail else .35
		fade_start = Time.get_ticks_usec()
		changing = true
		return

func _process(_delta: float) -> void:
	if playlist.is_empty() or voices.is_empty(): return
	var voice := voices[current]
	if changing:
		var progress := clampf((Time.get_ticks_usec()-fade_start)*.000001/fade_length,0.,1.)
		voice.volume_linear = gain*sin(progress*PI*.5)
		var tail := voices[1-current]
		tail.volume_linear = outgoing_gain*cos(progress*PI*.5)
		if progress < 1.: return
		tail.stop()
		changing = false
	voice.volume_linear = gain
	if not voice.playing or voice.stream == null:
		if disabled_tracks.size() < playlist.size(): advance(duration)
		return
	var left := voice.stream.get_length()-voice.get_playback_position()-AudioServer.get_time_since_last_mix()
	if left <= minf(duration,voice.stream.get_length()*.45):
		advance(maxf(.025,left))


# Stop UI, ambient, 3D and music voices before the audio server shuts down.
# A long loading frame can consume an entire SceneTree timer immediately.
static func quit_cleanly(tree: SceneTree) -> void:
	if tree.has_meta("audio_shutdown"): return
	tree.set_meta("audio_shutdown", true)
	var deck = DB.get_node_or_null("BackgroundMusic")
	if deck != null: deck.set_process(false)
	for kind in ["AudioStreamPlayer", "AudioStreamPlayer3D", "AudioStreamPlayer2D"]:
		for voice in tree.root.find_children("*", kind, true, false):
			voice.stop()
			voice.stream = null
	var end := Time.get_ticks_msec() + 180
	while Time.get_ticks_msec() < end:
		await tree.process_frame
	tree.quit()
