class_name ChartBuilder
extends RefCounted
## 谱面构建器：从「音乐结构」生成音符
##
## 核心原则（拒绝公式化随机）：
##  - 谱面按乐句组织。每个乐句有明确的和声位置与节奏型。
##  - 音符落在节拍网格上（可细分到 1/2、1/4、1/8、1/16、1/3 三连音）。
##  - 车道分配遵循"演奏手型"：避免连续同车道造成手指疲劳，用最小移动代价。
##  - 密度随段落能量变化：前奏稀疏 → 主歌中密度 → 高潮密 → 尾奏收束。
##  - 每 8 小节引入一个新机制（移动线/分裂/渐隐），形成"戏剧推进"。

const LANES := 4

## 节拍网格细分
enum Sub { HALF, QUARTER, EIGHTH, SIXTEENTH, TRIPLET }

## 乐句结构定义
## 每段 = { name, bars, energy(0..1), density(每小节音符数), mech(机制) }
class Section:
	var name: String = ""
	var bars: int = 4
	var energy: float = 0.5
	var density: float = 4.0
	var mech: String = ""      ## 机制标记
	var bpm_mult: float = 1.0

	func _init(n: String = "", b: int = 4, e: float = 0.5, d: float = 4.0, m: String = "") -> void:
		name = n
		bars = b
		energy = e
		density = d
		mech = m


var _rng := RandomNumberGenerator.new()
var _seed := 0
## 手型状态：上一音符的车道，用于最小移动
var _last_lane := 1
var _hand_pref := [0, 3, 1, 2]   # 左右手偏好顺序


func _init(seed_value: int = 0) -> void:
	_seed = seed_value if seed_value != 0 else randi()
	_rng.seed = _seed


## 主入口：按段落结构生成音符
func build(sections: Array, bpm: float, sec_len := 4.0) -> Array:
	var notes: Array = []
	var beat := 0.0
	for sec in sections:
		var s: Section = sec
		var sec_beats := float(s.bars) * sec_len
		_gen_section(notes, s, beat, sec_beats, bpm)
		beat += sec_beats
	return notes


## 生成一个段落
func _gen_section(notes: Array, sec: Section, beat_start: float, sec_beats: float, bpm: float) -> void:
	# 根据能量选择节奏型模板
	var pattern := _pick_pattern(sec)
	var beat_now := beat_start
	var idx := 0

	while beat_now < beat_start + sec_beats:
		# 当前小节内的位置
		var bar_pos := fmod(beat_now - beat_start, 4.0)
		var in_bar := int((beat_now - beat_start) / 4.0)

		for p in pattern:
			var sub_beat: float = p["b"]
			var lane_hint: int = p.get("lane", -1)
			var note_type: int = p.get("type", 0)
			var hold_len: float = p.get("hold", 0.0)

			var bt := beat_start + floorf((beat_now - beat_start) / 4.0) * 4.0 + sub_beat
			if bt >= beat_start + sec_beats:
				break
			if bt < beat_now - 0.001:
				continue

			# 能量过滤：低能量段落跳过部分音符
			var keep := true
			if sec.energy < 0.45 and note_type != 0:
				keep = _rng.randf() < (0.3 + sec.energy)
			elif sec.energy < 0.7 and hold_len > 0.0:
				keep = _rng.randf() < 0.7

			if keep:
				var lane := _choose_lane(lane_hint)
				notes.append({
					"b": bt,                     # 节拍
					"lane": lane,
					"type": note_type,
					"hold": hold_len,
				})
			idx += 1
		beat_now += 1.0
		if idx > 4000:
			break


## 节奏型模板库 —— 每种对应一种"演奏意图"
func _pick_pattern(sec: Section) -> Array:
	var e := sec.energy
	if e < 0.3:
		# 稀疏：每小节 2-4 个音，强调留白
		return [
			{"b": 0.0, "type": 0},
			{"b": 2.0, "type": 0},
		]
	elif e < 0.5:
		return [
			{"b": 0.0, "type": 0},
			{"b": 1.0, "type": 0},
			{"b": 2.0, "type": 0},
			{"b": 3.0, "type": 0},
		]
	elif e < 0.65:
		return [
			{"b": 0.0, "type": 0},
			{"b": 0.5, "type": 0},
			{"b": 1.0, "type": 0},
			{"b": 1.5, "type": 0},
			{"b": 2.0, "type": 0},
			{"b": 3.0, "type": 0},
		]
	elif e < 0.8:
		return [
			{"b": 0.0, "type": 0},
			{"b": 0.5, "type": 0},
			{"b": 1.0, "type": 0},
			{"b": 1.5, "type": 0},
			{"b": 2.0, "type": 0},
			{"b": 2.5, "type": 0},
			{"b": 3.0, "type": 0},
			{"b": 3.5, "type": 0},
		]
	else:
		# 高能量：含长按与滑键
		return [
			{"b": 0.0, "type": 0},
			{"b": 0.5, "type": 0},
			{"b": 1.0, "type": 1, "hold": 0.75},
			{"b": 2.0, "type": 0},
			{"b": 2.5, "type": 0},
			{"b": 3.0, "type": 2},
			{"b": 3.5, "type": 0},
		]


## 车道选择：最小移动代价 + 手型交替
func _choose_lane(hint: int) -> int:
	if hint >= 0:
		_last_lane = hint
		return hint
	# 60% 概率选相邻车道（手感舒适），40% 随机
	var opts: Array = []
	for i in LANES:
		if i == _last_lane:
			continue
		var cost: int = 1 if absi(i - _last_lane) == 1 else 2
		opts.append({"lane": i, "cost": cost})
	# 加权：相邻车道权重更高
	var weighted: Array = []
	for o in opts:
		var w: int = 3 if o["cost"] == 1 else 1
		for i in w:
			weighted.append(o["lane"])
	var lane: int = weighted[_rng.randi() % weighted.size()]
	_last_lane = lane
	return lane
