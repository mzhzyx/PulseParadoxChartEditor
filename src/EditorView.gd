class_name EditorView
extends Control
## 制谱工具可视化：时间轴 + 音符网格 + 波形 + 轨道曲线

signal note_selected(index: int)
signal seek_requested(t: float)
signal note_move_requested(index: int, t: float, lane: int)
signal keyframe_selected(track: int, kf: int)

const LANE_COUNT := 4
const RULER_H := 46.0
const WAVE_H := 72.0
const LANE_H := 110.0

var core: EditorCore

var _hover_lane := -1
var _hover_time := 0.0
var _dragging_note := -1
var _drag_start_pos := Vector2.ZERO
var _lane_rects: Array[Rect2] = []
var _selected_kf := Vector2i(-1, -1)

## 工具模式
enum Tool { SELECT, ADD, DELETE }
var tool := Tool.SELECT
var add_type := 0

## 轨道编辑模式：显示轨道关键帧曲线
var show_tracks := true
var selected_track := 0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true


func _gui_input(event: InputEvent) -> void:
	if core == null:
		return

	if event is InputEventMouseMotion:
		_mouse_motion(event)
	elif event is InputEventMouseButton:
		_mouse_button(event)
	elif event is InputEventKey and event.pressed and not event.echo:
		_key(event)


func _mouse_motion(event: InputEventMouseMotion) -> void:
	_hover_lane = _lane_at(event.position)
	_hover_time = _time_at(event.position)
	if _dragging_note >= 0:
		var t := _time_at(event.position)
		var lane := _lane_at(event.position)
		if lane >= 0:
			note_move_requested.emit(_dragging_note, t, lane)
	queue_redraw()


func _mouse_button(event: InputEventMouseButton) -> void:
	if event.button_index != MOUSE_BUTTON_LEFT:
		return
	if event.pressed:
		var lane := _lane_at(event.position)
		var t := _time_at(event.position)
		if lane < 0:
			return
		match tool:
			Tool.ADD:
				core.add_note(t, lane, add_type, 0.5 if add_type == 1 else 0.0)
				note_selected.emit(core.chart.get("notes", []).size() - 1)
			Tool.DELETE:
				var idx: int = core.note_at(t, lane)
				if idx >= 0:
					core.remove_note(idx)
			Tool.SELECT:
				var idx2: int = core.note_at(t, lane)
				if idx2 >= 0:
					_dragging_note = idx2
					_drag_start_pos = event.position
					note_selected.emit(idx2)
				else:
					note_selected.emit(-1)
	else:
		_dragging_note = -1


func _key(event: InputEventKey) -> void:
	match event.keycode:
		KEY_SPACE:
			if core.playing:
				core.stop()
			else:
				core.play()
		KEY_LEFT:
			core.cursor_time = maxf(0.0, core.cursor_time - _snap())
			core.seek(core.cursor_time)
			seek_requested.emit(core.cursor_time)
		KEY_RIGHT:
			core.cursor_time += _snap()
			core.seek(core.cursor_time)
			seek_requested.emit(core.cursor_time)
		KEY_1:
			core.add_note(core.cursor_time, 0, add_type)
		KEY_2:
			core.add_note(core.cursor_time, 1, add_type)
		KEY_3:
			core.add_note(core.cursor_time, 2, add_type)
		KEY_4:
			core.add_note(core.cursor_time, 3, add_type)
		KEY_DELETE:
			if core.selected_note >= 0:
				core.remove_note(core.selected_note)
		KEY_1 | KEY_SHIFT:
			pass


func _snap() -> float:
	var bpm := 120.0
	if core:
		bpm = float(core.chart.get("bpm", 120.0))
	return 60.0 / bpm / 4.0


# ---------------------------------------------------------------- 坐标转换

func _time_at(pos: Vector2) -> float:
	var t := core.scroll_x + (pos.x - 0.0) / maxf(core.zoom, 0.0001)
	return maxf(0.0, t)


func _lane_at(pos: Vector2) -> int:
	for i in _lane_rects.size():
		if _lane_rects[i].has_point(pos):
			return i
	return -1


func _time_to_x(t: float) -> float:
	return (t - core.scroll_x) * core.zoom


func _lane_to_y(lane: int) -> float:
	return WAVE_H + RULER_H + lane * LANE_H


# ---------------------------------------------------------------- 绘制

func _draw() -> void:
	if core == null:
		return
	var w := size.x
	var h := size.y

	# 背景
	draw_rect(Rect2(0, 0, w, h), Color(0.04, 0.05, 0.09))

	# 时间标尺
	_draw_ruler(w)

	# 波形
	_draw_wave(w)

	# 车道
	_draw_lanes(w, h)

	# 轨道曲线
	if show_tracks:
		_draw_tracks(w)

	# 音符
	_draw_notes(w)

	# 光标
	_draw_cursor(h)

	# 悬停提示
	if _hover_lane >= 0:
		var r := _lane_rects[_hover_lane]
		draw_rect(r, Color(1, 1, 1, 0.05))
		var tx := _time_to_x(_hover_time)
		draw_line(Vector2(tx, WAVE_H), Vector2(tx, h), Color(1, 1, 1, 0.15), 1.0)


func _draw_ruler(w: float) -> void:
	draw_rect(Rect2(0, 0, w, RULER_H), Color(0.08, 0.10, 0.16))
	draw_line(Vector2(0, RULER_H), Vector2(w, RULER_H), Color(0.3, 0.4, 0.6, 0.6), 1.0)

	var bpm := float(core.chart.get("bpm", 120.0))
	var beat_sec := 60.0 / bpm
	# 选择合适的刻度间隔
	var step := beat_sec
	while step * core.zoom < 50.0:
		step *= 2.0

	var t := floorf(core.scroll_x / step) * step
	while t < core.scroll_x + w / core.zoom:
		var x := _time_to_x(t)
		if x >= 0:
			draw_line(Vector2(x, 0), Vector2(x, RULER_H), Color(0.4, 0.6, 0.9, 0.8), 1.0)
			draw_string(ThemeDB.fallback_font, Vector2(x + 4, 20),
				"%d:%02d" % [int(t / 60.0), int(fmod(t, 60.0))], HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
				Color(0.7, 0.85, 1.0))
		t += step


func _draw_wave(w: float) -> void:
	draw_rect(Rect2(0, RULER_H, w, WAVE_H), Color(0.05, 0.07, 0.12))
	var wave = core._wave
	if wave.size() < 2:
		draw_string(ThemeDB.fallback_font, Vector2(12, RULER_H + 26), "未载入音频", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.5, 0.55, 0.65))
		return
	var dur := core._wave_len
	if dur <= 0:
		return
	var mid := RULER_H + WAVE_H * 0.5
	for i in range(wave.size() - 1):
		var t0 := float(i) / float(wave.size()) * dur
		var t1 := float(i + 1) / float(wave.size()) * dur
		var x0 := _time_to_x(t0)
		var x1 := _time_to_x(t1)
		if x1 < 0 or x0 > w:
			continue
		var amp: float = float(wave[i]) * WAVE_H * 0.46
		draw_line(Vector2(x0, mid - amp), Vector2(x1, mid - amp), Color(0.3, 0.85, 1.0, 0.85), 1.0)
		draw_line(Vector2(x0, mid + amp), Vector2(x1, mid + amp), Color(0.3, 0.85, 1.0, 0.85), 1.0)
	draw_line(Vector2(0, mid), Vector2(w, mid), Color(0.3, 0.5, 0.7, 0.4), 1.0)


func _draw_lanes(w: float, h: float) -> void:
	_lane_rects.clear()
	for i in range(LANE_COUNT):
		var y := _lane_to_y(i)
		var r := Rect2(0, y, w, LANE_H)
		_lane_rects.append(r)
		draw_rect(r, Color(0.06, 0.08, 0.13) if i % 2 == 0 else Color(0.05, 0.07, 0.11))
		draw_line(Vector2(0, y), Vector2(w, y), Color(0.25, 0.35, 0.55, 0.4), 1.0)

	# 轨道分隔竖线（节拍）
	var bpm := float(core.chart.get("bpm", 120.0))
	var beat := 60.0 / bpm
	var t := floorf(core.scroll_x / beat) * beat
	while t < core.scroll_x + w / core.zoom:
		var x := _time_to_x(t)
		var is_bar := absf(fmod(t, beat * 4.0)) < 0.001
		draw_line(Vector2(x, WAVE_H + RULER_H), Vector2(x, h),
			Color(0.3, 0.5, 0.8, 0.18 if not is_bar else 0.32), 1.0)
		t += beat


func _draw_notes(w: float) -> void:
	var notes: Array = core.chart.get("notes", [])
	var colors := [
		Color(0.35, 0.95, 1.0),   # TAP
		Color(0.55, 0.55, 1.0),   # HOLD
		Color(1.0, 0.55, 0.95),   # SLIDE
		Color(1.0, 0.8, 0.3),     # FLICK
	]
	for i in range(notes.size()):
		var n: Dictionary = notes[i]
		var t := float(n["t"])
		var x := _time_to_x(t)
		if x < -60 or x > w + 60:
			continue
		var lane := int(n["lane"])
		if lane < 0 or lane >= LANE_COUNT:
			continue
		var y := _lane_to_y(lane)
		var ty := int(n.get("type", 0))
		var c: Color = colors[ty]
		var selected := (i == core.selected_note)

		# HOLD 身体
		if ty == 1:
			var hold := float(n.get("hold", 0.0))
			var x2 := _time_to_x(t + hold)
			draw_rect(Rect2(x, y + LANE_H * 0.38, maxf(x2 - x, 3.0), LANE_H * 0.24),
				Color(c.r, c.g, c.b, 0.45))

		var r := Rect2(x - 8, y + LANE_H * 0.22, 16, LANE_H * 0.56)
		if ty == 2:
			# 菱形
			var pts := PackedVector2Array([
				Vector2(x, y + LANE_H * 0.18), Vector2(x + 10, y + LANE_H * 0.5),
				Vector2(x, y + LANE_H * 0.82), Vector2(x - 10, y + LANE_H * 0.5)])
			draw_colored_polygon(pts, c)
			if selected:
				draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(1,1,1), 2.0)
		else:
			draw_rect(r, c)
			if selected:
				draw_rect(r.grow(3.0), Color(1, 1, 1), false, 2.0)


func _draw_tracks(w: float) -> void:
	var tracks: Array = core.chart.get("tracks", [])
	var y_base := WAVE_H + RULER_H
	var colors := [Color(1.0, 0.5, 0.2), Color(0.5, 1.0, 0.4), Color(1.0, 0.9, 0.3)]
	for ti in range(tracks.size()):
		var tr: Dictionary = tracks[ti]
		var kfs: Array = tr.get("keyframes", [])
		if kfs.is_empty():
			continue
		var c: Color = colors[ti % colors.size()]
		var line_y := 20.0 + ti * 16.0
		# 曲线
		if kfs.size() >= 1:
			var pts := PackedVector2Array()
			for kf in kfs:
				var x := _time_to_x(float(kf["t"]))
				var shift := float(kf.get("shift", 0.0))
				pts.append(Vector2(x, line_y - shift * 30.0))
			if pts.size() >= 2:
				draw_polyline(pts, Color(c.r, c.g, c.b, 0.9), 2.0)
			# 关键帧点
			for ki in range(kfs.size()):
				var x2 := _time_to_x(float(kfs[ki]["t"]))
				if x2 < -20 or x2 > w + 20:
					continue
				var y2 := line_y - float(kfs[ki].get("shift", 0.0)) * 30.0
				var is_sel := (_selected_kf.x == ti and _selected_kf.y == ki)
				draw_circle(Vector2(x2, y2), 6.0 if is_sel else 4.0, c)
				if is_sel:
					draw_arc(Vector2(x2, y2), 9.0, 0, TAU, 16, Color(1, 1, 1), 1.5, true)
		# 轨道标签
		draw_string(ThemeDB.fallback_font, Vector2(4, line_y + 12), "TRK%d" % ti, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, c)


func _draw_cursor(h: float) -> void:
	var t := core.current_time()
	var x := _time_to_x(t)
	if x < 0 or x > size.x:
		return
	draw_line(Vector2(x, 0), Vector2(x, h), Color(1.0, 0.35, 0.85, 0.85), 2.0)
	# 顶部三角
	var pts := PackedVector2Array([Vector2(x - 7, 0), Vector2(x + 7, 0), Vector2(x, 12)])
	draw_colored_polygon(pts, Color(1.0, 0.35, 0.85))


func _process(_delta: float) -> void:
	if core and core.playing:
		queue_redraw()
