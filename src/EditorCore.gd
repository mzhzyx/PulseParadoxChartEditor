class_name EditorCore
extends Node
## 制谱工具核心：谱面数据管理、音频分析、导出

signal chart_changed
signal status(msg: String, is_error: bool)
signal selection_changed

var chart: Dictionary = PPZ.make_default()
var audio_path := ""
var audio_stream: AudioStream
var audio_player: AudioStreamPlayer

## 波形数据（用于绘制）
var _wave: PackedFloat32Array = PackedFloat32Array()
var _wave_len := 0

## 播放状态
var playing := false
var _play_start_msec := 0
var _play_offset := 0.0

## 光标
var cursor_time := 0.0
var selected_note := -1

## 视图
var zoom := 0.06          ## 像素/秒
var scroll_x := 0.0       ## 左侧起始时间
var lane_w := 120.0
var timeline_h := 90.0
const GRID_H := 620.0


func _ready() -> void:
	audio_player = AudioStreamPlayer.new()
	audio_player.bus = "Master"
	add_child(audio_player)


func new_chart() -> void:
	chart = PPZ.make_default()
	audio_path = ""
	audio_stream = null
	_wave = PackedFloat32Array()
	cursor_time = 0.0
	selected_note = -1
	chart_changed.emit()
	status.emit("新建谱面", false)


func load_chart_json(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		status.emit("无法打开文件: " + path, true)
		return false
	var text := f.get_as_text()
	f.close()
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		status.emit("JSON 解析失败", true)
		return false
	chart = data
	# 补全缺失字段
	var defaults := PPZ.make_default()
	for k in defaults.keys():
		if not chart.has(k):
			chart[k] = defaults[k]
	chart_changed.emit()
	status.emit("已加载: " + path, false)
	return true


func save_chart_json(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		status.emit("无法写入: " + path, true)
		return false
	f.store_string(JSON.stringify(chart, "  "))
	f.close()
	status.emit("已保存: " + path, false)
	return true


## 载入音频并提取波形
func load_audio(path: String) -> bool:
	if not FileAccess.file_exists(path):
		status.emit("音频不存在: " + path, true)
		return false
	var s := ResourceLoader.load(path)
	if s == null:
		# 非 Godot 资源格式，用 AudioStreamOggVorbis/AudioStreamWAV 直接加载
		var ext := path.get_extension().to_lower()
		if ext == "wav":
			s = AudioStreamWAV.new()
			(s as AudioStreamWAV).load_from_file(path)
		elif ext == "ogg":
			s = AudioStreamOggVorbis.new()
			(s as AudioStreamOggVorbis).load_from_file(path)
		elif ext == "mp3":
			s = AudioStreamMP3.new()
			(s as AudioStreamMP3).load_from_file(path)
	if s == null or not (s is AudioStream):
		status.emit("不支持的音频格式: " + path, true)
		return false
	audio_stream = s
	audio_path = path
	audio_player.stream = s
	_extract_wave(s)
	status.emit("音频已载入: " + path.get_file() + " (%.1fs)" % _wave_len, false)
	chart_changed.emit()
	return true


## 提取波形包络用于绘制
func _extract_wave(s: AudioStream) -> void:
	_wave = PackedFloat32Array()
	_wave_len = s.get_length()
	if _wave_len <= 0.0:
		return

	# 直接按流长度读取 PCM 数据，取绝对值包络
	var raw: PackedByteArray = s.get_data(0, int(s.get_length() * 44100) * 2)
	if raw.size() < 2:
		return

	# 降采样到 4000 点用于显示
	const DISPLAY_POINTS := 4000
	var total_samples := raw.size() / 2
	var step := maxi(1, total_samples / DISPLAY_POINTS)
	for i in range(0, total_samples, step):
		var mx := 0.0
		var j := 0
		while j < step and (i + j) * 2 + 1 < raw.size():
			var idx := (i + j) * 2
			var lo := raw[idx]
			if lo > 127:
				lo -= 256
			var hi := raw[idx + 1]
			if hi > 127:
				hi -= 256
			var v := float((hi << 8) | lo) / 32768.0
			mx = maxf(mx, absf(v))
			j += 1
		_wave.append(mx)


## 播放控制
func play(from_time: float = -1.0) -> void:
	if audio_stream == null:
		return
	var t := cursor_time if from_time < 0 else from_time
	t = clampf(t, 0.0, audio_stream.get_length() - 0.05)
	audio_player.play(t)
	_play_start_msec = Time.get_ticks_msec()
	_play_offset = t
	playing = true


func stop() -> void:
	audio_player.stop()
	playing = false


func current_time() -> float:
	if not playing:
		return cursor_time
	var elapsed := (Time.get_ticks_msec() - _play_start_msec) / 1000.0
	return _play_offset + elapsed


func seek(t: float) -> void:
	cursor_time = clampf(t, 0.0, maxf(0.0, _wave_len - 0.01))
	if playing:
		play(cursor_time)


## 音符操作
func add_note(t: float, lane: int, type := 0, hold := 0.0) -> void:
	var notes: Array = chart.get("notes", [])
	notes.append({
		"t": snappedf(t, 0.0001),
		"lane": lane,
		"type": type,
		"hold": snappedf(hold, 0.0001),
	})
	_sort_notes()
	chart["notes"] = notes
	chart_changed.emit()


func remove_note(index: int) -> void:
	var notes: Array = chart.get("notes", [])
	if index < 0 or index >= notes.size():
		return
	notes.remove_at(index)
	chart["notes"] = notes
	selected_note = -1
	chart_changed.emit()


func move_note(index: int, t: float, lane: int) -> void:
	var notes: Array = chart.get("notes", [])
	if index < 0 or index >= notes.size():
		return
	notes[index]["t"] = snappedf(t, 0.0001)
	notes[index]["lane"] = clampi(lane, 0, 3)
	_sort_notes()
	chart["notes"] = notes
	chart_changed.emit()


func set_note_type(index: int, type: int) -> void:
	var notes: Array = chart.get("notes", [])
	if index < 0 or index >= notes.size():
		return
	notes[index]["type"] = type
	if type == PPZ.NoteType.HOLD and float(notes[index].get("hold", 0.0)) <= 0.0:
		notes[index]["hold"] = 0.5
	chart["notes"] = notes
	chart_changed.emit()


func _sort_notes() -> void:
	var notes: Array = chart.get("notes", [])
	notes.sort_custom(func(a, b): return float(a["t"]) < float(b["t"]))
	chart["notes"] = notes


func note_at(t: float, lane: int, tol := 0.12) -> int:
	var notes: Array = chart.get("notes", [])
	for i in range(notes.size()):
		var n: Dictionary = notes[i]
		if int(n["lane"]) == lane and absf(float(n["t"]) - t) <= tol:
			return i
	return -1


## 轨道关键帧
func add_keyframe(track_index: int, t: float, shape: int) -> void:
	var tracks: Array = chart.get("tracks", [])
	while tracks.size() <= track_index:
		tracks.append({"keyframes": []})
	var tr: Dictionary = tracks[track_index]
	var kfs: Array = tr.get("keyframes", [])
	kfs.append({"t": snappedf(t, 0.0001), "shape": shape, "shift": 0.0, "spread": 1.0, "wave_amp": 0.0, "wave_freq": 1.0, "phase": 0.0, "flip": false, "split_amount": 0.0})
	kfs.sort_custom(func(a, b): return float(a["t"]) < float(b["t"]))
	tr["keyframes"] = kfs
	tracks[track_index] = tr
	chart["tracks"] = tracks
	chart_changed.emit()


func update_keyframe(track_index: int, kf_index: int, props: Dictionary) -> void:
	var tracks: Array = chart.get("tracks", [])
	if track_index >= tracks.size():
		return
	var tr: Dictionary = tracks[track_index]
	var kfs: Array = tr.get("keyframes", [])
	if kf_index < 0 or kf_index >= kfs.size():
		return
	for k in props.keys():
		kfs[kf_index][k] = props[k]
	tr["keyframes"] = kfs
	chart["tracks"] = tracks
	chart_changed.emit()


func remove_keyframe(track_index: int, kf_index: int) -> void:
	var tracks: Array = chart.get("tracks", [])
	if track_index >= tracks.size():
		return
	var tr: Dictionary = tracks[track_index]
	var kfs: Array = tr.get("keyframes", [])
	if kf_index < 0 or kf_index >= kfs.size():
		return
	kfs.remove_at(kf_index)
	tr["keyframes"] = kfs
	chart["tracks"] = tracks
	chart_changed.emit()


## 事件
func add_event(t: float, type: int, duration := 2.0, value := 1.0, lane := -1) -> void:
	var events: Array = chart.get("events", [])
	events.append({
		"t": snappedf(t, 0.0001),
		"type": type,
		"duration": snappedf(duration, 0.0001),
		"value": snappedf(value, 0.0001),
		"lane": lane,
	})
	events.sort_custom(func(a, b): return float(a["t"]) < float(b["t"]))
	chart["events"] = events
	chart_changed.emit()


func remove_event(index: int) -> void:
	var events: Array = chart.get("events", [])
	if index < 0 or index >= events.size():
		return
	events.remove_at(index)
	chart["events"] = events
	chart_changed.emit()


## 自动生成谱面（按段落结构）
func auto_generate(sections: Array) -> void:
	var builder = load("res://src/ChartBuilder.gd").new()
	var notes_raw: Array = builder.build(sections, float(chart.get("bpm", 128.0)))
	var bpm := float(chart.get("bpm", 128.0))
	var sec_per_beat := 60.0 / bpm
	var notes: Array = []
	for n in notes_raw:
		notes.append({
			"t": snappedf(float(n["b"]) * sec_per_beat, 0.0001),
			"lane": int(n["lane"]),
			"type": int(n["type"]),
			"hold": snappedf(float(n.get("hold", 0.0)) * sec_per_beat, 0.0001),
		})
	chart["notes"] = notes
	chart_changed.emit()
	status.emit("已自动生成 %d 个音符" % notes.size(), false)


## 导出 .ppz
func export_ppz(path: String, include_audio: bool = true) -> bool:
	var errs := PPZ.validate(chart)
	if errs.size() > 0:
		status.emit("校验失败：" + errs[0], true)
		return false

	var files := {}

	# chart.json
	files["chart.json"] = JSON.stringify(chart, "  ").to_utf8_buffer()

	# meta.json
	var meta := {
		"title": chart.get("title", ""),
		"artist": chart.get("artist", ""),
		"composer": chart.get("composer", ""),
		"license": chart.get("license", ""),
		"tool": "Pulse Paradox Chart Editor",
		"tool_version": "0.1.0",
		"exported": Time.get_datetime_string_from_system(),
	}
	files["meta.json"] = JSON.stringify(meta, "  ").to_utf8_buffer()

	# audio
	if include_audio and audio_path != "" and FileAccess.file_exists(audio_path):
		var ext := audio_path.get_extension().to_lower()
		var data := FileAccess.get_file_as_bytes(audio_path)
		if data.size() > 0:
			files["audio." + ext] = data

	if not ZipUtil.write_zip(path, files):
		status.emit("导出失败: " + path, true)
		return false
	status.emit("已导出: " + path, false)
	return true


## 导入 .ppz
func import_ppz(path: String) -> bool:
	var files := ZipUtil.read_zip(path)
	if files.is_empty():
		status.emit("无法读取 ppz: " + path, true)
		return false
	if not files.has("chart.json"):
		status.emit("ppz 缺少 chart.json", true)
		return false
	var text: String = files["chart.json"].get_string_from_utf8()
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		status.emit("chart.json 解析失败", true)
		return false
	chart = data
	var defaults := PPZ.make_default()
	for k in defaults.keys():
		if not chart.has(k):
			chart[k] = defaults[k]

	# 提取音频
	for name in files.keys():
		if String(name).begins_with("audio."):
			var out_path := "user://" + String(name)
			var out := FileAccess.open(out_path, FileAccess.WRITE)
			if out != null:
				out.store_buffer(files[name])
				out.close()
				load_audio(out_path)
			break
	chart_changed.emit()
	status.emit("已导入: " + path.get_file(), false)
	return true
