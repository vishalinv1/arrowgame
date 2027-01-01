extends Control

const GRID := 6
const SAVE_PATH := "user://save.cfg"

const ARROW_COLORS := ["#000000"]

var LEVELS: Array = []
var NAMES: Array = []
var level := 0
var coins := 112
var hints := 3
var dark := false
var show_grid := true
var vibration := true
var sound := true
var sounds := {}
var played := false

var arrows: Array[Dictionary] = []
var removed: Array[Dictionary] = []
var hinted: Dictionary = {}
var buttons: Array = []
var lives := 3
var moves := 0
var seconds := 0.0
var flying: Array[Dictionary] = []  # escaped, still on screen
var popup := ""  # "", "pause", "win" or "lose"
var message := ""
var origin := Vector2.ZERO
var cell := 1.0
var clock := 0.0
var intro := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)
	_make_sounds()
	_read_levels()
	_load()
	_start()
	popup = "menu"


func _process(delta: float) -> void:
	clock += delta
	intro = minf(intro + delta * 1.8, 1.0)
	if popup == "":
		seconds += delta
	queue_redraw()


func _start() -> void:
	for old in arrows + flying:
		if old.has("tween"):
			old["tween"].kill()
	arrows.clear()
	flying.clear()
	removed.clear()
	hinted = {}
	for i in LEVELS[level].size():
		arrows.append({"points": LEVELS[level][i], "move": 0.0, "bad": false,
			"color": Color(ARROW_COLORS[i % ARROW_COLORS.size()])})
	lives = 3
	moves = 0
	seconds = 0.0
	popup = ""
	intro = 0.0
	message = "Tap an arrow to set it free"
	queue_redraw()


# ---------- SOUND ----------

func _make_sounds() -> void:
	# Each sound is a list of notes (Hz) and the length of one note.
	_add_sound("tap", [660.0], 0.05)
	_add_sound("escape", [523.0, 784.0, 1047.0], 0.06)
	_add_sound("crash", [160.0, 110.0], 0.12)
	_add_sound("win", [523.0, 659.0, 784.0, 1047.0], 0.14)
	_add_sound("lose", [392.0, 311.0, 233.0], 0.2)


func _add_sound(key: String, notes: Array, length: float) -> void:
	var rate := 22050
	var count := int(rate * length)
	var data := PackedByteArray()
	data.resize(count * notes.size() * 2)
	for n in notes.size():
		for i in count:
			var t := float(i) / rate
			# Short fade in, then fade out, to avoid clicks.
			var volume: float = minf(t / 0.005, 1.0) * (1.0 - float(i) / count)
			var value := int(sin(TAU * notes[n] * t) * volume * 12000.0)
			data.encode_s16((n * count + i) * 2, value)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = data
	var player := AudioStreamPlayer.new()
	player.stream = stream
	add_child(player)
	sounds[key] = player


func _play(key: String) -> void:
	if sound:
		sounds[key].play()


# ---------- LEVELS ----------

func _read_levels() -> void:
	var text := FileAccess.get_file_as_string("res://data/levels.json")
	var data = JSON.parse_string(text)
	if not data is Array or data.is_empty():
		push_error("levels.json is missing or has a typing mistake")
		return
	for entry in data:
		var level_arrows := []
		for path in entry["arrows"]:
			var points := []
			for p in path:
				points.append(Vector2i(int(p[0]), int(p[1])))
			level_arrows.append(points)
		LEVELS.append(level_arrows)
		NAMES.append(entry["difficulty"])


# ---------- SAVE ----------

func _save() -> void:
	var file := ConfigFile.new()
	for key in ["level", "coins", "hints", "dark", "show_grid", "vibration", "played", "sound"]:
		file.set_value("game", key, get(key))
	file.save(SAVE_PATH)


func _load() -> void:
	var file := ConfigFile.new()
	if file.load(SAVE_PATH) != OK:
		return
	for key in ["level", "coins", "hints", "dark", "show_grid", "vibration", "played", "sound"]:
		set(key, file.get_value("game", key, get(key)))
	level = clampi(level, 0, LEVELS.size() - 1)


# ---------- DRAWING ----------

func _ink() -> Color:
	return Color("#EEF2FF") if dark else Color("#222B45")


func _panel() -> Color:
	return Color("#1D2540") if dark else Color.WHITE


func _draw_background() -> void:
	var top := Color("#0F1230") if dark else Color("#6A4CF5")
	var bottom := Color("#352268") if dark else Color("#2FC4F2")
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]),
		PackedColorArray([top, top, bottom, bottom]))
	# Soft bubbles drifting upward.
	for i in 14:
		var x := fposmod(i * 137.0, size.x) + sin(clock + i) * 14.0
		var y := size.y + 60.0 - fposmod(clock * (14 + i % 5 * 7) + i * 91.0, size.y + 120.0)
		draw_circle(Vector2(x, y), 8.0 + i % 4 * 9.0, Color(1, 1, 1, 0.07))


func _draw_confetti() -> void:
	for i in 70:
		var x := fposmod(i * 97.0, size.x) + sin(clock * 3.0 + i) * 16.0
		var y := fposmod(i * 53.0 + clock * (90 + i % 5 * 35), size.y)
		draw_set_transform(Vector2(x, y), clock * 3.0 + i)
		draw_rect(Rect2(-4, -6, 8, 12), Color.from_hsv(fposmod(i * 0.13, 1.0), 0.8, 1.0))
	draw_set_transform(Vector2.ZERO)


func _box(rect: Rect2, color: Color, radius := 18) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.shadow_color = Color(0, 0, 0, 0.08)
	style.shadow_size = 6
	draw_style_box(style, rect)


func _label(value: String, rect: Rect2, font_size: int, color: Color) -> void:
	var y := rect.get_center().y + font_size * 0.35
	draw_string(ThemeDB.fallback_font, Vector2(rect.position.x, y), value,
		HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, font_size, color)


func _button(rect: Rect2, value: String, action: Callable, primary := false) -> void:
	var face := Color("#FF8A3D") if primary else _panel()
	if primary:
		rect = rect.grow(sin(clock * 4.0) * 1.5)
	# A darker slab underneath gives a raised, 3D look.
	_box(Rect2(rect.position + Vector2(0, 5), rect.size), face.darkened(0.25))
	_box(rect, face)
	_label(value, rect, 18, Color.WHITE if primary else _ink())
	buttons.append([rect, action])


func _draw() -> void:
	buttons.clear()
	_draw_background()
	if popup in ["menu", "settings", "help", "confirm"]:
		_draw_menu()
		return

	_label("Level %d" % (level + 1), Rect2(0, 22, size.x, 34), 34, Color.WHITE)
	_label(NAMES[level], Rect2(0, 56, size.x, 22), 15, Color("#FFE27A"))
	_button(Rect2(size.x - 64, 26, 48, 48), "II", _open_pause)

	var third := (size.x - 48.0) / 3.0
	var stats := ["Coins %d" % coins, "Moves %d" % moves,
		"%02d:%02d" % [int(seconds) / 60, int(seconds) % 60]]
	for i in 3:
		var rect := Rect2(12 + i * (third + 12), 92, third, 40)
		_box(rect, _panel(), 12)
		_label(stats[i], rect, 15, _ink())

	var hearts := ""
	for i in 3:
		hearts += "♥ " if i < lives else "♡ "
	_box(Rect2(size.x / 2.0 - 65, 140, 130, 34), _panel(), 17)
	var beat := int(maxf(sin(clock * 9.0), 0.0) * 5.0) if lives == 1 else 0
	_label(hearts, Rect2(0, 142, size.x, 30), 27 + beat, Color("#F43F55"))

	var side := minf(size.x - 24.0, size.y - 320.0)
	var card := Rect2((size.x - side) / 2.0, 180.0 + (size.y - 320.0 - side) / 2.0, side, side)
	card.position.y += pow(1.0 - intro, 3) * 90.0
	_box(card.grow(5), Color(1, 1, 1, 0.35), 28)
	_box(card, Color.WHITE, 24)
	origin = card.position + Vector2(24, 24)
	cell = (side - 48.0) / GRID

	if show_grid:
		for x in GRID + 1:
			for y in GRID + 1:
				draw_circle(_screen(Vector2i(x, y)), 3.0, Color("#7C88A855"))
	for arrow in arrows + flying:
		_draw_arrow(arrow)

	_label(message, Rect2(0, card.end.y + 8, size.x, 24), 17, Color.WHITE)

	var y := size.y - 88.0
	_button(Rect2(12, y, third, 58), "Undo", _undo)
	_button(Rect2(24 + third, y, third, 58),
		"Hint (%d)" % hints if hints > 0 else "Hint: 20c", _hint, true)
	_button(Rect2(36 + third * 2, y, third, 58), "Restart", _restart)

	if popup != "":
		_draw_popup()


func _screen(p: Vector2i) -> Vector2:
	return origin + Vector2(p) * cell


func _draw_arrow(arrow: Dictionary) -> void:
	var points: Array = arrow["points"]
	var head: Vector2 = _screen(points[-1])
	var dir: Vector2 = Vector2(points[-1] - points[-2]).normalized()
	var move: float = arrow["move"]
	var line := PackedVector2Array()

	# The body follows the head along its own path, like a snake.
	line.append(head + dir * move)
	if move > 0.0:
		line.append(head)
	var total := 0.0
	for i in points.size() - 1:
		total += _screen(points[i]).distance_to(_screen(points[i + 1]))
	var remaining := maxf(total - move, 0.0)
	var from := head
	for i in range(points.size() - 2, -1, -1):
		var to: Vector2 = _screen(points[i])
		var length := from.distance_to(to)
		if remaining <= length:
			line.append(from.move_toward(to, remaining))
			break
		line.append(to)
		remaining -= length
		from = to
	if move > total:
		line = PackedVector2Array([head + dir * move, head + dir * (move - total)])

	var color: Color = arrow["color"]
	if arrow["bad"] or (arrow.get("hit", false) and not is_same(arrow, hinted)):
		color = Color("#F43F55")
	elif is_same(arrow, hinted):
		color = Color("#16C784")
		draw_circle(line[0], 22.0 + sin(clock * 7.0) * 6.0, Color(color, 0.3))

	var shadow := PackedVector2Array()
	for p in line:
		shadow.append(p + Vector2(0, 6))
	draw_polyline(shadow, Color(0, 0, 0, 0.14), 9.0, true)
	draw_polyline(line, color, 9.0, true)
	for p in line:
		draw_circle(p, 4.5, color)
	var side_dir := dir.orthogonal() * 12.0
	draw_colored_polygon(PackedVector2Array([
		line[0] + dir * 12.0, line[0] - dir * 8.0 + side_dir,
		line[0] - dir * 8.0 - side_dir]), color)


func _draw_popup() -> void:
	buttons.clear()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.5))
	var box := Rect2(size.x / 2.0 - 150, size.y / 2.0 - 250, 300, 500)
	_box(box, _panel(), 28)
	var titles := {"pause": "Paused", "win": "Level Complete!", "lose": "Out of Lives"}
	if popup == "win" and level == LEVELS.size() - 1:
		titles["win"] = "You Are a Master!"
	_label(titles[popup], Rect2(box.position.x, box.position.y + 24, 300, 40), 28, _ink())
	var r := Rect2(box.position.x + 30, box.position.y + 88, 240, 48)
	var step := Vector2(0, 56)

	if popup == "pause":
		_button(r, "Resume", _resume, true)
		r.position += step
		_button(r, "Restart", _restart)
		r.position += step
		_button(r, "Theme: " + ("Dark" if dark else "Light"), _toggle.bind("dark"))
		r.position += step
		_button(r, "Grid: " + ("On" if show_grid else "Off"), _toggle.bind("show_grid"))
		r.position += step
		_button(r, "Vibration: " + ("On" if vibration else "Off"), _toggle.bind("vibration"))
		r.position += step
		_button(r, "Sound: " + ("On" if sound else "Off"), _toggle.bind("sound"))
		r.position += step
		_button(r, "Home", _go.bind("menu"))
	elif popup == "win":
		var stars := ""
		for i in 3:
			stars += "★ " if i < lives else "☆ "
		_label(stars, r, 40, Color("#F59E0B"))
		r.position += step * 2
		var last_level := level == LEVELS.size() - 1
		if last_level:
			_label("You cleared all levels!", Rect2(box.position.x, r.position.y - 56, 300, 40), 19, _ink())
		_button(r, "Play from Level 1" if last_level else "Next Level", _next, true)
		r.position += step
		_button(r, "Replay", _restart)
		_draw_confetti()
	else:
		r.position += step
		_button(r, "Try Again", _restart, true)


# ---------- HOME SCREENS ----------

func _draw_menu() -> void:
	_label("Arrow Puzzle", Rect2(0, size.y * 0.12 + sin(clock * 2.0) * 7.0, size.x, 60), 46, Color.WHITE)
	var r := Rect2(size.x / 2.0 - 120, size.y * 0.34, 240, 56)
	var step := Vector2(0, 70)

	if popup == "menu":
		if played:
			_button(r, "Continue (Level %d)" % (level + 1), _restart, true)
			r.position += step
		_button(r, "New Game", _ask_new_game, not played)
		r.position += step
		_button(r, "Settings", _go.bind("settings"))
		r.position += step
		_button(r, "How to Play", _go.bind("help"))
		return

	if popup == "settings":
		_button(r, "Theme: " + ("Dark" if dark else "Light"), _toggle.bind("dark"))
		r.position += step
		_button(r, "Grid: " + ("On" if show_grid else "Off"), _toggle.bind("show_grid"))
		r.position += step
		_button(r, "Vibration: " + ("On" if vibration else "Off"), _toggle.bind("vibration"))
		r.position += step
		_button(r, "Sound: " + ("On" if sound else "Off"), _toggle.bind("sound"))
	elif popup == "help":
		var lines := ["Tap an arrow to move it forward.", "It escapes if its path is clear.",
			"Hitting another arrow costs a life.", "Clear every arrow to win."]
		for line in lines:
			_label(line, Rect2(0, r.position.y, size.x, 30), 17, Color.WHITE)
			r.position.y += 36
	else:
		_label("Start again from Level 1?", Rect2(0, r.position.y, size.x, 30), 18, Color.WHITE)
		r.position += step
		_button(r, "Yes, start again", _new_game, true)

	r.position.y = size.y - 100
	_button(r, "Back", _go.bind("menu"))


func _go(screen: String) -> void:
	popup = screen


func _ask_new_game() -> void:
	if played:
		popup = "confirm"
	else:
		_new_game()


func _new_game() -> void:
	level = 0
	coins = 112
	hints = 3
	played = true
	_save()
	_start()


# ---------- INPUT AND ACTIONS ----------

func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed
			and event.button_index == MOUSE_BUTTON_LEFT):
		return
	for b in buttons:
		if b[0].has_point(event.position):
			b[1].call()
			_play("tap")
			queue_redraw()
			return
	if popup != "" or lives <= 0:
		return

	var best: Dictionary = {}
	var nearest := 24.0
	for arrow in arrows:
		if arrow.get("moving", false):
			continue
		var points: Array = arrow["points"]
		for i in points.size() - 1:
			var d: float = event.position.distance_to(Geometry2D.get_closest_point_to_segment(
				event.position, _screen(points[i]), _screen(points[i + 1])))
			if d < nearest:
				nearest = d
				best = arrow
	if not best.is_empty():
		_try_escape(best)


func _open_pause() -> void:
	popup = "pause"


func _resume() -> void:
	popup = ""


func _restart() -> void:
	_start()


func _toggle(key: String) -> void:
	set(key, not get(key))
	_save()


func _next() -> void:
	level = (level + 1) % LEVELS.size()
	_save()
	_start()


func _undo() -> void:
	if removed.is_empty():
		message = "Nothing to undo"
		return
	var arrow: Dictionary = removed.pop_back()
	arrow["tween"].kill()
	arrow["moving"] = false
	flying.erase(arrow)
	arrow["move"] = 0.0
	arrows.append(arrow)
	hinted = {}
	message = "Arrow restored"


func _hint() -> void:
	if not hinted.is_empty():
		return
	for arrow in arrows:
		if not arrow.get("moving", false) and _blocked_at(arrow) == 0:
			if hints > 0:
				hints -= 1
			elif coins >= 20:
				coins -= 20
			else:
				message = "Not enough coins"
				return
			hinted = arrow
			message = "Try the green arrow"
			_save()
			return


# Grid steps to the first blocking arrow, or 0 if the way is clear.
func _blocked_at(arrow: Dictionary) -> int:
	var points: Array = arrow["points"]
	var dir: Vector2i = (points[-1] - points[-2]).sign()
	for step in range(1, GRID + 1):
		var p: Vector2i = points[-1] + dir * step
		for other in arrows:
			if is_same(other, arrow):
				continue
			var o: Array = other["points"]
			for i in o.size() - 1:
				if p.x >= mini(o[i].x, o[i+1].x) and p.x <= maxi(o[i].x, o[i+1].x) \
						and p.y >= mini(o[i].y, o[i+1].y) and p.y <= maxi(o[i].y, o[i+1].y):
					return step
	return 0


func _move(value: float, arrow: Dictionary) -> void:
	arrow["move"] = value
	queue_redraw()


func _try_escape(arrow: Dictionary) -> void:
	hinted = {}
	moves += 1
	arrow["moving"] = true
	var block := _blocked_at(arrow)
	var tween := create_tween()
	arrow["tween"] = tween
	var motion := _move.bind(arrow)

	if block == 0:
		message = "Nice!"
		_play("escape")
		# Free the path at once, so the next arrow can be tapped.
		arrows.erase(arrow)
		flying.append(arrow)
		removed.append(arrow)
		tween.tween_method(motion, 0.0, size.y + cell * 12, 1.2).set_ease(Tween.EASE_IN)
		tween.tween_callback(_escaped.bind(arrow))
	else:
		message = "Blocked!"
		var distance := maxf(block * cell - 16.0, 6.0)
		tween.tween_method(motion, 0.0, distance, 0.25)
		tween.tween_callback(_crash.bind(arrow))
		tween.tween_interval(0.1)
		tween.tween_method(motion, distance, 0.0, 0.25)
		tween.tween_callback(_returned.bind(arrow))


func _crash(arrow: Dictionary) -> void:
	arrow["bad"] = true
	if not arrow.get("hit", false):
		arrow["hit"] = true
		lives -= 1
	_play("crash")
	if vibration:
		Input.vibrate_handheld(120)


func _returned(arrow: Dictionary) -> void:
	arrow["bad"] = false
	arrow["moving"] = false
	if lives <= 0 and popup in ["", "pause"]:
		popup = "lose"
		_play("lose")


func _escaped(arrow: Dictionary) -> void:
	flying.erase(arrow)
	if arrows.is_empty() and flying.is_empty() and popup in ["", "pause"]:
		popup = "win"
		_play("win")
		coins += 20
		_save()
