extends Control

const MIN_CELL := 42.0  # smaller than this is hard to tap
const SAVE_PATH := "user://save.cfg"

const ARROW_COLORS := ["#000000"]

var LEVELS: Array = []
var NAMES: Array = []
var level := 0
var coins := 112
var cleared := 0  # levels already paid for
var last_daily := ""
var daily_text := ""
var reward := 0
var hints := 3
var dark := false
var show_grid := true
var vibration := true
var sound := true
var music := true
var music_player: AudioStreamPlayer  # home screens
var level_player: AudioStreamPlayer  # while playing
var sounds := {}
var played := false

var arrows: Array[Dictionary] = []
var hinted: Dictionary = {}
var buttons: Array = []
var lives := 3
var moves := 0
var seconds := 0.0
var flying: Array[Dictionary] = []  # escaped, still on screen
var popup := ""  # "", "pause", "win" or "lose"
var message := ""
var cell := 1.0
var grid := 6
var SIZES: Array = []
var board: Control  # clips the arrows to the card
var pan := Vector2.ZERO
const COSTS := {"remove": 60, "shield": 40, "auto": 120}
const UNLOCK := {"shield": 5, "remove": 10, "auto": 20}  # level numbers
var stock := {"remove": 1, "shield": 1, "auto": 1}  # free uses
var used := {}  # each power works once per level
var removing := false
var shielded := false
var auto_left := 0
var auto_wait := 0.0
var zoom := 1.0
var base_cell := 42.0  # cell size at normal zoom
var fingers := {}  # touches on screen, for pinching
var press_at := Vector2.ZERO
var pressing := false
var dragging := false
var clock := 0.0
var intro := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)
	board = Control.new()
	board.clip_contents = true
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.draw.connect(_draw_board)
	add_child(board)
	_make_sounds()
	_make_music()
	_read_levels()
	_load()
	_daily_bonus()
	_start()
	popup = "menu"


func _process(delta: float) -> void:
	clock += delta
	intro = minf(intro + delta * 1.8, 1.0)
	var at_home := popup in ["menu", "settings", "help", "confirm", "confirm_reset"]
	_set_playing(music_player, music and at_home)
	# Silent on win and lose, so their jingles can be heard.
	_set_playing(level_player, music and popup in ["", "pause"])
	if popup == "":
		seconds += delta
		if auto_left > 0:
			_auto_play(delta)
	queue_redraw()


func _start() -> void:
	if popup != "":
		daily_text = ""
	for old in arrows + flying:
		if old.has("tween"):
			old["tween"].kill()
	arrows.clear()
	flying.clear()
	hinted = {}
	grid = SIZES[level]
	pan = Vector2.ZERO
	zoom = 1.0
	used = {}
	removing = false
	shielded = false
	auto_left = 0
	for i in LEVELS[level].size():
		arrows.append({"points": LEVELS[level][i], "move": 0.0, "bad": false,
			"color": Color(ARROW_COLORS[i % ARROW_COLORS.size()])})
	lives = 3
	moves = 0
	seconds = 0.0
	popup = ""
	intro = 0.0
	message = "Tap an arrow to set it free"
	if grid > 7:
		message = "Drag to move, pinch to zoom"
	for kind in UNLOCK:
		if level + 1 == UNLOCK[kind] and cleared <= level:
			message = "New power unlocked: %s!" % kind.capitalize()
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


func _set_playing(player: AudioStreamPlayer, wanted: bool) -> void:
	if player == null or player.playing == wanted:
		return
	if wanted:
		player.play()
	else:
		player.stop()


func _make_music() -> void:
	# Home: bright and lively. Levels: slower, lower and quieter.
	music_player = _make_tune("res://sounds/music.ogg",
		[[262.0, 330.0, 392.0], [220.0, 262.0, 330.0], [175.0, 220.0, 262.0], [196.0, 247.0, 294.0]],
		[0, 1, 2, 1, 0, 1, 2, 1], 0.3, 2.0, 5000.0)
	level_player = _make_tune("res://sounds/level.ogg",
		[[147.0, 175.0, 220.0], [117.0, 147.0, 175.0], [131.0, 165.0, 196.0], [110.0, 139.0, 165.0]],
		[0, 2, 1, 2], 0.75, 2.0, 2800.0)


# Your own .ogg file is used instead of the built-in tune if it exists.
func _make_tune(path: String, chords: Array, pattern: Array, length: float,
		pitch: float, loudness: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	add_child(player)
	if ResourceLoader.exists(path):
		var track: AudioStreamOggVorbis = load(path)
		track.loop = true
		player.stream = track
		return player

	var rate := 22050
	var beat := int(rate * length)
	var data := PackedByteArray()
	data.resize(chords.size() * pattern.size() * beat * 2)
	var at := 0
	for chord in chords:
		for step in pattern:
			for i in beat:
				var t := float(i) / rate
				var fade: float = minf(t / 0.04, 1.0) * (1.0 - float(i) / beat)
				var value: float = sin(TAU * chord[step] * pitch * t) * 0.6 \
					+ sin(TAU * chord[0] * 0.5 * pitch * t) * 0.4
				data.encode_s16(at, int(value * fade * loudness))
				at += 2
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = at / 2
	player.stream = stream
	return player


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
		SIZES.append(int(entry.get("size", 6)))


# ---------- SAVE ----------

func _save() -> void:
	var file := ConfigFile.new()
	for key in ["level", "coins", "hints", "dark", "show_grid", "vibration", "played", "sound", "cleared", "last_daily", "stock", "music"]:
		file.set_value("game", key, get(key))
	file.save(SAVE_PATH)


func _load() -> void:
	var file := ConfigFile.new()
	if file.load(SAVE_PATH) != OK:
		return
	for key in ["level", "coins", "hints", "dark", "show_grid", "vibration", "played", "sound", "cleared", "last_daily", "stock", "music"]:
		set(key, file.get_value("game", key, get(key)))
	level = clampi(level, 0, LEVELS.size() - 1)
	cleared = maxi(cleared, level)


# ---------- REWARDS AND ICONS ----------

func _daily_bonus() -> void:
	var today := Time.get_date_string_from_system()
	if today > last_daily:
		last_daily = today
		coins += 25
		daily_text = "Daily bonus: +25"
		_save()


func _coin(center: Vector2, radius: float) -> void:
	draw_circle(center, radius, Color("#D98E04"))
	draw_circle(center, radius * 0.82, Color("#FFD23F"))
	draw_arc(center, radius * 0.5, 0.0, TAU, 24, Color("#D98E04"), 2.0, true)


func _clock(center: Vector2, radius: float, color: Color) -> void:
	draw_arc(center, radius, 0.0, TAU, 32, color, 2.0, true)
	draw_line(center, center + Vector2(0, -radius * 0.65), color, 2.0, true)
	draw_line(center, center + Vector2(radius * 0.5, 0), color, 2.0, true)


# Centres an icon and a text together. The coin goes after "Hint".
func _icon_label(value: String, rect: Rect2, font_size: int, color: Color,
		icon: String, after := false) -> void:
	var width := ThemeDB.fallback_font.get_string_size(
		value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var left := rect.get_center().x - (width + 26.0) / 2.0
	var icon_x := left + width + 17.0 if after else left + 9.0
	var text_x := left if after else left + 26.0
	var center := Vector2(icon_x, rect.get_center().y)
	if icon == "coin":
		_coin(center, 10.0)
	else:
		_clock(center, 9.0, color)
	_label(value, Rect2(text_x, rect.position.y, width, rect.size.y), font_size, color)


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
	board.visible = popup == ""
	_draw_background()
	if popup in ["menu", "settings", "help", "confirm", "confirm_reset"]:
		_draw_menu()
		return

	_label("Level %d" % (level + 1), Rect2(0, 22, size.x, 34), 34, Color.WHITE)
	_label(NAMES[level], Rect2(0, 56, size.x, 22), 15, Color("#FFE27A"))
	_button(Rect2(size.x - 64, 26, 48, 48), "II", _open_pause)

	var third := (size.x - 48.0) / 3.0
	var stats := [str(coins), "Moves %d" % moves,
		"%02d:%02d" % [int(seconds) / 60, int(seconds) % 60]]
	for i in 3:
		var rect := Rect2(12 + i * (third + 12), 92, third, 40)
		_box(rect, _panel(), 12)
		if i == 1:
			_label(stats[i], rect, 15, _ink())
		else:
			_icon_label(stats[i], rect, 16, _ink(), "coin" if i == 0 else "clock")

	var hearts := ""
	for i in 3:
		hearts += "♥ " if i < lives else "♡ "
	_box(Rect2(size.x / 2.0 - 65, 140, 130, 34), _panel(), 17)
	var beat := int(maxf(sin(clock * 9.0), 0.0) * 5.0) if lives == 1 else 0
	_label(hearts, Rect2(0, 142, size.x, 30), 27 + beat, Color("#F43F55"))

	# Edge-to-edge play area between the hearts and the buttons.
	var area := Rect2(0, 182, size.x, size.y - 378.0)
	draw_rect(area, Color.WHITE)
	board.position = area.position
	board.size = area.size
	base_cell = maxf(_fit_cell(), MIN_CELL)
	cell = base_cell * zoom
	_clamp_pan()
	board.queue_redraw()

	_label(message, Rect2(0, area.end.y + 6, size.x, 24), 17, Color.WHITE)

	var names := {"remove": "Remove", "shield": "Shield", "auto": "Auto"}
	var x := 12.0
	for kind in names:
		var rect := Rect2(x, size.y - 158.0, third, 58)
		var text: String = names[kind]
		var paid := false
		if not _unlocked(kind):
			text = "%s  Lv %d" % [names[kind], UNLOCK[kind]]
		elif kind == "remove" and removing:
			text = "Cancel"
		elif kind == "shield" and shielded:
			text = "Shield ON"
		elif used.has(kind):
			text = "Used"
		elif stock[kind] > 0:
			text += "  x%d" % stock[kind]
		else:
			paid = true
		_button(rect, "", _use_power.bind(kind))
		var faded := used.has(kind) or not _unlocked(kind)
		_power_icon(kind, rect.position + Vector2(third / 2.0, 20), faded)
		var bottom := Rect2(rect.position + Vector2(0, 34), Vector2(third, 22))
		if paid:
			_icon_label("%s  %d" % [text, COSTS[kind]], bottom, 13, _ink(), "coin", true)
		else:
			_label(text, bottom, 13, _ink())
		x += third + 12.0

	var y := size.y - 88.0
	var half := (size.x - 36.0) / 2.0
	var hint_rect := Rect2(12, y, half, 58)
	_button(hint_rect, "Hint (%d)" % hints if hints > 0 else "", _hint, true)
	if hints == 0:
		_icon_label("Hint  20", hint_rect, 18, Color.WHITE, "coin", true)
	_button(Rect2(24 + half, y, half, 58), "Restart", _restart)

	if popup != "":
		_draw_popup()


# Positions are measured inside the board view.
func _screen(p: Vector2i) -> Vector2:
	return Vector2(20, 20) + pan + Vector2(p) * cell


# ---------- POWERS ----------

# Drawn in code so the icons look the same on every phone.
func _power_icon(kind: String, c: Vector2, faded: bool) -> void:
	var colors := {"remove": Color("#F43F55"), "shield": Color("#3B9BFF"), "auto": Color("#FFB020")}
	var color: Color = Color("#8A90A8") if faded else colors[kind]
	if kind == "shield":
		draw_colored_polygon(PackedVector2Array([
			c + Vector2(0, -13), c + Vector2(12, -8), c + Vector2(9, 6),
			c + Vector2(0, 13), c + Vector2(-9, 6), c + Vector2(-12, -8)]), color)
		draw_polyline(PackedVector2Array([
			c + Vector2(-5, 0), c + Vector2(-1, 4), c + Vector2(6, -4)]), Color.WHITE, 2.5, true)
	elif kind == "remove":  # a bomb
		draw_circle(c + Vector2(-2, 3), 10.0, color)
		draw_line(c + Vector2(4, -4), c + Vector2(9, -10), color, 4.0, true)
		draw_circle(c + Vector2(11, -12), 3.5, Color("#FFD23F"))
	else:  # a lightning bolt
		draw_colored_polygon(PackedVector2Array([
			c + Vector2(3, -14), c + Vector2(-9, 3), c + Vector2(-1, 3),
			c + Vector2(-3, 14), c + Vector2(9, -3), c + Vector2(1, -3)]), color)


# Stays unlocked once the player has reached that level.
func _unlocked(kind: String) -> bool:
	return maxi(level, cleared) + 1 >= UNLOCK[kind]


func _can_pay(kind: String) -> bool:
	if not _unlocked(kind):
		message = "Unlocks at level %d" % UNLOCK[kind]
		return false
	if used.has(kind):
		message = "Only once per level"
		return false
	if stock[kind] <= 0 and coins < COSTS[kind]:
		message = "Not enough coins"
		return false
	return true


func _pay(kind: String) -> void:
	if stock[kind] > 0:
		stock[kind] -= 1
	else:
		coins -= COSTS[kind]
	used[kind] = true
	_save()


func _use_power(kind: String) -> void:
	if kind == "remove" and removing:
		removing = false
		message = "Remove cancelled"
		return
	if lives <= 0 or not _can_pay(kind):
		return
	if kind == "remove":
		removing = true
		message = "Tap any arrow to remove it"
		return
	_pay(kind)
	removing = false
	if kind == "shield":
		shielded = true
		message = "Your next mistake is free"
	else:
		# At most 10 moves, and never more than half of what is left.
		auto_left = mini(10, ceili(arrows.size() / 2.0))
		message = "Auto play!"


func _auto_play(delta: float) -> void:
	auto_wait -= delta
	if auto_wait > 0.0:
		return
	for arrow in arrows:
		if not arrow.get("moving", false) and _blocked_at(arrow) == 0:
			var head: Vector2i = arrow["points"][-1]
			pan = board.size / 2.0 - Vector2(20, 20) - Vector2(head) * cell
			_clamp_pan()
			_try_escape(arrow)
			auto_left -= 1
			auto_wait = 0.6
			return


# ---------- ZOOM ----------

# Cell size that shows the whole board.
func _fit_cell() -> float:
	return (minf(board.size.x, board.size.y) - 40.0) / grid


# Zooms while keeping the point under the fingers in place.
func _set_zoom(value: float, focus: Vector2) -> void:
	var smallest := minf(0.7, _fit_cell() / base_cell)
	var old := cell
	zoom = clampf(value, smallest, 2.2)
	cell = base_cell * zoom
	var local := focus - board.position - Vector2(20, 20)
	pan = local - (local - pan) * (cell / old)
	_clamp_pan()


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			fingers[event.index] = event.position
		else:
			fingers.erase(event.index)
		if fingers.size() >= 2:
			dragging = true  # a pinch is never a tap
	elif event is InputEventScreenDrag and fingers.has(event.index):
		if fingers.size() == 2 and popup == "":
			var before: Array = fingers.values()
			fingers[event.index] = event.position
			var after: Array = fingers.values()
			var old_gap: float = before[0].distance_to(before[1])
			if old_gap > 10.0:
				_set_zoom(zoom * after[0].distance_to(after[1]) / old_gap,
					(after[0] + after[1]) / 2.0)
		else:
			fingers[event.index] = event.position


# Centres a small board; lets a big one be dragged to its edges.
func _clamp_pan() -> void:
	var slack := board.size - Vector2(40, 40) - Vector2(grid, grid) * cell
	pan.x = slack.x / 2.0 if slack.x > 0.0 else clampf(pan.x, slack.x, 0.0)
	pan.y = slack.y / 2.0 if slack.y > 0.0 else clampf(pan.y, slack.y, 0.0)


func _draw_board() -> void:
	if show_grid:
		for x in grid + 1:
			for y in grid + 1:
				board.draw_circle(_screen(Vector2i(x, y)), 3.0, Color("#7C88A855"))
	for arrow in arrows + flying:
		_draw_arrow(arrow)


func _draw_arrow(arrow: Dictionary) -> void:
	var points: Array = arrow["points"]
	var head: Vector2 = _screen(points[-1])
	var dir: Vector2 = Vector2(points[-1] - points[-2]).normalized()
	var move: float = arrow["move"]
	var k := clampf(cell / 48.0, 0.45, 1.4)  # thickness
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
		board.draw_circle(line[0], 22.0 + sin(clock * 7.0) * 6.0, Color(color, 0.3))

	var shadow := PackedVector2Array()
	for p in line:
		shadow.append(p + Vector2(0, 6))
	board.draw_polyline(shadow, Color(0, 0, 0, 0.14), 9.0 * k, true)
	board.draw_polyline(line, color, 9.0 * k, true)
	for p in line:
		board.draw_circle(p, 4.5 * k, color)
	var side_dir := dir.orthogonal() * 12.0 * k
	board.draw_colored_polygon(PackedVector2Array([
		line[0] + dir * 12.0 * k, line[0] - dir * 8.0 * k + side_dir,
		line[0] - dir * 8.0 * k - side_dir]), color)


func _draw_popup() -> void:
	buttons.clear()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.5))
	var box := Rect2(size.x / 2.0 - 150, size.y / 2.0 - 280, 300, 560)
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
		_button(r, "Music: " + ("On" if music else "Off"), _toggle.bind("music"))
		r.position += step
		_button(r, "Home", _go.bind("menu"))
	elif popup == "win":
		var stars := ""
		for i in 3:
			stars += "★ " if i < lives else "☆ "
		_label(stars, r, 40, Color("#F59E0B"))
		var below := Rect2(r.position.x, r.position.y + 48, r.size.x, 30)
		if reward > 0:
			_icon_label("+%d" % reward, below, 20, _ink(), "coin")
		else:
			_label("Coins already collected", below, 15, _ink())
		r.position += step * 2
		var last_level := level == LEVELS.size() - 1
		if last_level:
			_label("You cleared all levels!", Rect2(box.position.x, r.position.y - 32, 300, 28), 17, _ink())
		_button(r, "Play from Level 1" if last_level else "Next Level", _next, true)
		r.position += step
		_button(r, "Replay", _restart)
		_draw_confetti()
	else:
		_button(r, "Try Again", _restart, true)


# ---------- HOME SCREENS ----------

func _draw_menu() -> void:
	if popup == "menu":
		_draw_scenery()
		_draw_flying_arrows()
		_draw_logo(Vector2(size.x / 2.0, size.y * 0.11 + sin(clock * 2.0) * 5.0))
		_label("ARROW", Rect2(0, size.y * 0.18, size.x, 50), 50, Color.WHITE)
		_label("PUZZLE", Rect2(0, size.y * 0.18 + 52, size.x, 50), 44, Color("#FFD23F"))
	else:
		_label("Arrow Puzzle", Rect2(0, size.y * 0.12, size.x, 60), 46, Color.WHITE)
	var r := Rect2(size.x / 2.0 - 130, size.y * 0.34, 260, 56)
	var step := Vector2(0, 70)

	if popup == "menu":
		r.position.y = size.y * 0.37
		r.size.y = 52
		step = Vector2(0, 62)  # five buttons need to sit closer
		if played:
			_menu_button(r, "Continue  •  Level %d" % (level + 1), "➤", _restart, true)
			r.position += step
		_menu_button(r, "New Game", "+", _ask_new_game, not played)
		r.position += step
		_menu_button(r, "Reset", "×", _go.bind("confirm_reset"))
		r.position += step
		_menu_button(r, "Settings", "⚙", _go.bind("settings"))
		r.position += step
		_menu_button(r, "How to Play", "?", _go.bind("help"))
		_draw_progress()
		return

	if popup == "settings":
		_button(r, "Theme: " + ("Dark" if dark else "Light"), _toggle.bind("dark"))
		r.position += step
		_button(r, "Grid: " + ("On" if show_grid else "Off"), _toggle.bind("show_grid"))
		r.position += step
		_button(r, "Vibration: " + ("On" if vibration else "Off"), _toggle.bind("vibration"))
		r.position += step
		_button(r, "Sound: " + ("On" if sound else "Off"), _toggle.bind("sound"))
		r.position += step
		_button(r, "Music: " + ("On" if music else "Off"), _toggle.bind("music"))
	elif popup == "help":
		var lines := ["Tap an arrow to move it forward.", "It escapes if its path is clear.",
			"Hitting another arrow costs a life.", "Clear every arrow to win."]
		for line in lines:
			_label(line, Rect2(0, r.position.y, size.x, 30), 17, Color.WHITE)
			r.position.y += 36
		var version: String = ProjectSettings.get_setting("application/config/version", "")
		if version == "":
			version = "1.0.0"
		_label("Version " + version, Rect2(0, size.y - 145, size.x, 24), 14, Color(1, 1, 1, 0.75))
	elif popup == "confirm_reset":
		_label("Erase all progress and coins?", Rect2(0, r.position.y, size.x, 30), 18, Color.WHITE)
		r.position += step
		_button(r, "Yes, reset everything", _reset_all, true)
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
	played = true
	_save()
	_start()


func _draw_arrow_icon(center: Vector2, dir: Vector2, length: float, color: Color) -> void:
	var tip := center + dir * length * 0.5
	var side := dir.orthogonal() * length * 0.25
	draw_line(center - dir * length * 0.5, tip - dir * length * 0.2, color, length * 0.17, true)
	draw_colored_polygon(PackedVector2Array([
		tip, tip - dir * length * 0.35 + side, tip - dir * length * 0.35 - side]), color)


func _draw_scenery() -> void:
	# Slowly turning light rays behind the logo.
	var center := Vector2(size.x / 2.0, size.y * 0.11)
	for i in 12:
		var angle := clock * 0.15 + i * TAU / 12.0
		draw_colored_polygon(PackedVector2Array([center,
			center + Vector2.from_angle(angle) * size.y,
			center + Vector2.from_angle(angle + 0.22) * size.y]), Color(1, 1, 1, 0.05))

	# Twinkling four-point sparkles.
	for i in 22:
		var p := Vector2(fposmod(i * 149.0, size.x), fposmod(i * 211.0, size.y * 0.8))
		var r := 3.0 + 5.0 * absf(sin(clock * 1.8 + i))
		var color := Color(1, 0.95, 0.7, 0.75)
		draw_line(p - Vector2(r, 0), p + Vector2(r, 0), color, 1.5, true)
		draw_line(p - Vector2(0, r), p + Vector2(0, r), color, 1.5, true)

	# Three layers of rolling waves along the bottom.
	var waves := [Color("#8B5CF6"), Color("#EC4899"), Color("#3B2A8C")]
	for layer in 3:
		var points := PackedVector2Array()
		for i in 25:
			var x := size.x * i / 24.0
			var y := size.y - 130.0 + layer * 38.0 + sin(x * 0.02 + clock * (1.2 + layer * 0.5) + layer * 2.0) * 16.0
			points.append(Vector2(x, y))
		points.append(size)
		points.append(Vector2(0, size.y))
		draw_colored_polygon(points, Color(waves[layer], 0.45 + layer * 0.15))


func _draw_flying_arrows() -> void:
	var colors := [Color("#FFD23F"), Color("#FF8A3D"), Color("#FF6FB5"), Color("#5EF2C2")]
	for i in 8:
		var dir := Vector2.RIGHT if i % 2 == 0 else Vector2.LEFT
		var x := fposmod(clock * (25 + i * 6) * dir.x + i * 113.0, size.x + 120.0) - 60.0
		var y := size.y * (0.06 + i * 0.12)
		_draw_arrow_icon(Vector2(x, y), dir, 46.0, Color(colors[i % 4], 0.45))


func _draw_logo(center: Vector2) -> void:
	draw_circle(center, 46.0 + sin(clock * 3.0) * 3.0, Color(1, 1, 1, 0.15))
	draw_circle(center, 38.0, Color.WHITE)
	_draw_arrow_icon(center, Vector2(1, -1).normalized(), 46.0, Color("#FF8A3D"))


func _menu_button(rect: Rect2, value: String, icon: String, action: Callable, primary := false) -> void:
	_button(rect, "", action, primary)
	_label(value, Rect2(rect.position + Vector2(50, 0), rect.size - Vector2(58, 0)), 18,
		Color.WHITE if primary else _ink())
	var center := Vector2(rect.position.x + 30, rect.get_center().y)
	draw_circle(center, 17.0, Color.WHITE if primary else Color("#6A4CF5"))
	_label(icon, Rect2(center - Vector2(17, 17), Vector2(34, 34)), 18,
		Color("#FF8A3D") if primary else Color.WHITE)


func _draw_progress() -> void:
	var card := Rect2(size.x / 2.0 - 140, size.y - 110, 280, 78)
	_box(card, _panel(), 20)
	var done := level if played else 0
	_label("Level %d of %d" % [level + 1, LEVELS.size()],
		Rect2(card.position.x, card.position.y + 10, 150, 30), 15, _ink())
	_icon_label(str(coins), Rect2(card.position.x + 160, card.position.y + 10, 110, 30),
		16, _ink(), "coin")
	if daily_text != "":
		_icon_label(daily_text, Rect2(0, card.position.y - 36, size.x, 26), 16,
			Color("#FFE27A"), "coin")
	var bar := Rect2(card.position + Vector2(20, 50), Vector2(240, 12))
	draw_rect(bar, Color(0.5, 0.55, 0.7, 0.3))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * done / LEVELS.size(), 12)), Color("#16C784"))


# Back to a fresh install. Settings such as theme and sound are kept.
func _reset_all() -> void:
	level = 0
	coins = 112
	hints = 3
	cleared = 0
	stock = {"remove": 1, "shield": 1, "auto": 1}
	played = false
	daily_text = ""
	_save()
	_start()
	popup = "menu"


# ---------- INPUT AND ACTIONS ----------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and popup == "":
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_set_zoom(zoom * 1.1, event.position)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_set_zoom(zoom / 1.1, event.position)
	if event is InputEventMouseMotion and pressing and fingers.size() < 2:
		if event.position.distance_to(press_at) > 12.0:
			dragging = true
		if dragging and popup == "" and Rect2(board.position, board.size).has_point(press_at):
			pan += event.relative
			_clamp_pan()
		return
	if not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if event.pressed:
		pressing = true
		dragging = false
		press_at = event.position
		return
	pressing = false
	if dragging:
		return
	for b in buttons:
		if b[0].has_point(event.position):
			b[1].call()
			_play("tap")
			queue_redraw()
			return
	if popup != "" or lives <= 0:
		return

	if not Rect2(board.position, board.size).has_point(event.position):
		return
	var tap: Vector2 = event.position - board.position
	var best: Dictionary = {}
	var nearest := minf(cell * 0.45, 24.0)
	for arrow in arrows:
		if arrow.get("moving", false):
			continue
		var points: Array = arrow["points"]
		for i in points.size() - 1:
			var d: float = tap.distance_to(Geometry2D.get_closest_point_to_segment(
				tap, _screen(points[i]), _screen(points[i + 1])))
			if d < nearest:
				nearest = d
				best = arrow
	if not best.is_empty():
		if removing and _can_pay("remove"):
			_pay("remove")
			removing = false
			_try_escape(best, true)
		else:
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
			# Scroll the board so the hinted arrow is in view.
			var head: Vector2i = arrow["points"][-1]
			pan = board.size / 2.0 - Vector2(20, 20) - Vector2(head) * cell
			_clamp_pan()
			message = "Try the green arrow"
			_save()
			return


# Grid steps to the first blocking arrow, or 0 if the way is clear.
func _blocked_at(arrow: Dictionary) -> int:
	var points: Array = arrow["points"]
	var dir: Vector2i = (points[-1] - points[-2]).sign()
	for step in range(1, grid + 1):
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


func _try_escape(arrow: Dictionary, force := false) -> void:
	hinted = {}
	moves += 1
	arrow["moving"] = true
	var block := 0 if force else _blocked_at(arrow)
	var tween := create_tween()
	arrow["tween"] = tween
	var motion := _move.bind(arrow)

	if block == 0:
		message = "Nice!"
		_play("escape")
		# Free the path at once, so the next arrow can be tapped.
		arrows.erase(arrow)
		flying.append(arrow)
		tween.tween_method(motion, 0.0, size.y + cell * grid, 1.2).set_ease(Tween.EASE_IN)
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
	if shielded and not arrow.get("hit", false):
		shielded = false
		message = "Shield saved your life!"
	elif not arrow.get("hit", false):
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
	if arrows.is_empty() and flying.is_empty() and lives > 0 and popup in ["", "pause"]:
		popup = "win"
		_play("win")
		reward = 0
		if level >= cleared:
			reward = clampi(lives, 0, 3) * 10
			cleared = level + 1
			coins += reward
		_save()
