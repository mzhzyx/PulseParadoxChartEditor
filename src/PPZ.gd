class_name PPZ
extends RefCounted
## .ppz 谱面包格式定义（制谱工具与游戏共用）
##
## .ppz 是一个 ZIP 包，内含：
##   chart.json      谱面数据（必需）
##   meta.json       元信息（可选，覆盖 chart.json 中的字段）
##   audio.ogg       音频（可选，宿主游戏可自带音频）
##
## chart.json 结构：
## {
##   "format": "ppz/1",
##   "id": "...",
##   "title": "...",
##   "artist": "...",
##   "composer": "...",
##   "license": "...",
##   "bpm": 128.0,
##   "offset": 0.0,
##   "difficulty": 7,
##   "character": "linche",
##   "audio": "audio.ogg",
##   "preview_start": 0.0,
##   "chapter": "ch0",
##   "notes": [ {"t":1.5,"lane":0,"type":0,"hold":0.0,"track":0} ],
##   "tracks": [ { "keyframes": [ {"t":0,"shape":1,"shift":0.0,...} ] } ],
##   "events": [ {"t":0,"type":0,"duration":2.0,"value":1.0,"lane":-1} ]
## }

const FORMAT_ID := "ppz/1"

enum NoteType { TAP, HOLD, SLIDE, FLICK }
enum Shape { STATIC, SHIFT, WAVE, CONVERGE, DIVERGE, SPIRAL, ZIGZAG, SPLIT, MERGE, MIRROR }
enum EventType { FADE, BURST, VANISH, REVERSE, GRAVITY, FREEZE, PULSE, SCALE }


static func make_default() -> Dictionary:
	return {
		"format": FORMAT_ID,
		"id": "new_chart",
		"title": "Untitled",
		"artist": "",
		"composer": "",
		"license": "",
		"bpm": 128.0,
		"offset": 0.0,
		"difficulty": 7,
		"character": "linche",
		"audio": "",
		"preview_start": 0.0,
		"chapter": "",
		"notes": [],
		"tracks": [],
		"events": [],
	}


## 校验谱面合法性，返回错误列表（空 = 通过）
static func validate(chart: Dictionary) -> Array:
	var errs: Array = []
	if not chart.has("notes"):
		errs.append("缺少 notes 字段")
		return errs
	if chart.get("format", "") != FORMAT_ID:
		errs.append("格式标识应为 '%s'，实际为 '%s'" % [FORMAT_ID, chart.get("format", "")])

	var bpm := float(chart.get("bpm", 0.0))
	if bpm <= 0.0:
		errs.append("BPM 必须大于 0")

	var notes: Array = chart.get("notes", [])
	if notes.is_empty():
		errs.append("谱面没有任何音符")

	var lane_count := 4
	var track_count: int = maxi(1, chart.get("tracks", []).size())

	for i in range(notes.size()):
		var n: Dictionary = notes[i]
		if not n.has("t"):
			errs.append("音符 #%d 缺少时间 t" % i)
			continue
		if not n.has("lane"):
			errs.append("音符 #%d 缺少车道 lane" % i)
			continue
		var lane := int(n["lane"])
		if lane < 0 or lane >= lane_count:
			errs.append("音符 #%d 车道越界: %d（有效 0-%d）" % [i, lane, lane_count - 1])
		var ty := int(n.get("type", 0))
		if ty < 0 or ty > 3:
			errs.append("音符 #%d 类型非法: %d" % [i, ty])
		var t := float(n["t"])
		if t < 0.0:
			errs.append("音符 #%d 时间为负: %.3f" % [i, t])
		if int(n.get("track", 0)) < 0 or int(n.get("track", 0)) >= track_count:
			errs.append("音符 #%d 轨道索引越界: %d" % [i, int(n.get("track", 0))])
		if ty == 1 and float(n.get("hold", 0.0)) <= 0.0:
			errs.append("音符 #%d 是 HOLD 但 hold 时长 <= 0" % i)

	# 同一轨道同时间重叠检测
	var seen := {}
	for i in range(notes.size()):
		var n2: Dictionary = notes[i]
		var key := "%d_%d_%d" % [int(n2.get("track", 0)), int(n2.get("lane", 0)), int(round(float(n2["t"]) * 1000.0))]
		if seen.has(key):
			errs.append("轨道%d 车道%d 在 %.3fs 有重复音符 (#%d 与 #%d)" % [
				int(n2.get("track", 0)), int(n2.get("lane", 0)), float(n2["t"]), seen[key], i])
		seen[key] = i

	# 轨道关键帧时间递增
	var tracks: Array = chart.get("tracks", [])
	for ti in range(tracks.size()):
		var tr: Dictionary = tracks[ti]
		var kfs: Array = tr.get("keyframes", [])
		var last_t := -1.0
		for ki in range(kfs.size()):
			var kf: Dictionary = kfs[ki]
			var kt := float(kf.get("t", 0.0))
			if kt < last_t:
				errs.append("轨道 %d 关键帧时间未递增 (第 %d 个: %.3f < %.3f)" % [ti, ki, kt, last_t])
			last_t = kt

	return errs


## 统计信息
static func stats(chart: Dictionary) -> Dictionary:
	var notes: Array = chart.get("notes", [])
	var counts := {0: 0, 1: 0, 2: 0, 3: 0}
	var max_t := 0.0
	for n in notes:
		var ty := int(n.get("type", 0))
		counts[ty] = counts.get(ty, 0) + 1
		max_t = maxf(max_t, float(n.get("t", 0.0)) + float(n.get("hold", 0.0)))
	var bpm := float(chart.get("bpm", 120.0))
	var duration := max_t
	var density := (notes.size() / maxf(duration, 0.001)) if duration > 0 else 0.0
	return {
		"total": notes.size(),
		"tap": counts[0], "hold": counts[1], "slide": counts[2], "flick": counts[3],
		"duration": duration,
		"density": density,
		"bpm": bpm,
		"tracks": chart.get("tracks", []).size(),
		"events": chart.get("events", []).size(),
	}
