class_name EditorUI
extends Control
## 制谱工具主界面

var core: EditorCore
var view: EditorView

var _title_edit: LineEdit
var _artist_edit: LineEdit
var _composer_edit: LineEdit
var _license_edit: LineEdit
var _bpm_edit: SpinBox
var _offset_edit: SpinBox
var _diff_edit: SpinBox
var _char_opt: OptionButton
var _status_label: Label
var _stats_label: Label
var _tool_buttons: Array[Button] = []
var _note_type_opt: OptionButton
var _track_list: ItemList
var _kf_panel: VBoxContainer
var _kf_shape_opt: OptionButton
var _kf_shift: HSlider
var _kf_spread: HSlider
var _kf_wave_amp: HSlider
var _kf_split: HSlider
var _kf_flip: CheckBox
var _selected_kf := Vector2i(-1, -1)
var selected_track := 0

const LANE_NAMES := ["车道 1", "车道 2", "车道 3", "车道 4"]
const CHARACTERS := [
	["linche", "林澈 Lin Che"],
	["zero", "零 Zero"],
	["suwei", "苏薇 Su Wei"],
	["verity", "维里蒂 Verity"],
	["echo", "回声 Echo"],
]
const SHAPES := [
	"STATIC 固定", "SHIFT 平移", "WAVE 波动", "CONVERGE 收拢",
	"DIVERGE 散开", "SPIRAL 螺旋", "ZIGZAG 折线", "SPLIT 分裂",
	"MERGE 合并", "MIRROR 镜像",
]


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	core = EditorCore.new()
	core.name = "Core"
	add_child(core)
	core.chart_changed.connect(_on_chart_changed)
	core.status.connect(_on_status)

	_build_ui()
	_on_chart_changed()


func _build_ui() -> void:
	# 根：垂直布局
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)

	# 顶部工具栏
	root.add_child(_build_toolbar())

	# 中部：左属性面板 + 右编辑区
	var mid := HSplitContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.split_offset = 300
	root.add_child(mid)

	mid.add_child(_build_left_panel())

	# 右：视图 + 底部状态
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_child(right)

	view = EditorView.new()
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.core = core
	view.note_selected.connect(_on_note_selected)
	view.note_move_requested.connect(_on_note_move)
	right.add_child(view)

	# 底部状态栏
	var bar := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.10, 0.16)
	bar.add_theme_stylebox_override("panel", sb)
	right.add_child(bar)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	bar.add_child(hb)

	_status_label = Label.new()
	_status_label.text = "就绪"
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(_status_label)

	_stats_label = Label.new()
	_stats_label.add_theme_font_size_override("font_size", 12)
	hb.add_child(_stats_label)


func _build_toolbar() -> Control:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.09, 0.15)
	sb.border_color = Color(0.2, 0.35, 0.6)
	sb.border_width_bottom = 1
	panel.add_theme_stylebox_override("panel", sb)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	panel.add_child(hb)

	_add_btn(hb, "新建", func(): core.new_chart())
	_add_btn(hb, "打开 JSON", func(): _open_json())
	_add_btn(hb, "导入 .ppz", func(): _open_ppz())
	_add_btn(hb, "载入音频", func(): _open_audio())
	_add_btn(hb, "导出 .ppz", func(): _export_ppz())

	hb.add_child(_sep())

	# 工具模式
	_add_label(hb, "工具:")
	var tb_group: Array[Button] = []
	var tool_defs := [
		["选择", EditorView.Tool.SELECT],
		["添加", EditorView.Tool.ADD],
		["删除", EditorView.Tool.DELETE],
	]
	for i in range(tool_defs.size()):
		var b := Button.new()
		b.text = tool_defs[i][0]
		b.toggle_mode = true
		b.button_pressed = (tool_defs[i][1] == EditorView.Tool.SELECT)
		b.custom_minimum_size = Vector2(60, 0)
		var tool_id: int = tool_defs[i][1]
		b.pressed.connect(func(): _set_tool(tool_id))
		hb.add_child(b)
		tb_group.append(b)
	_tool_buttons = tb_group

	_add_label(hb, "音符类型:")
	_note_type_opt = OptionButton.new()
	for n in [["TAP", 0], ["HOLD", 1], ["SLIDE", 2], ["FLICK", 3]]:
		_note_type_opt.add_item(n[0], n[1])
	_note_type_opt.item_selected.connect(func(i): _set_add_type(i))
	hb.add_child(_note_type_opt)

	hb.add_child(_sep())
	_add_btn(hb, "▶ 播放", func(): core.play())
	_add_btn(hb, "■ 停止", func(): core.stop())

	return panel


func _build_left_panel() -> Control:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(300, 0)
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(290, 0)
	vb.add_theme_constant_override("separation", 6)
	scroll.add_child(vb)

	# ---- 基本信息
	vb.add_child(_section_label("基本信息"))
	_title_edit = _add_line(vb, "标题", "Untitled")
	_artist_edit = _add_line(vb, "艺人", "")
	_composer_edit = _add_line(vb, "原曲作者", "")
	_license_edit = _add_line(vb, "许可协议", "")
	_bpm_edit = _add_spin(vb, "BPM", 128.0, 20.0, 400.0, 0.5)
	_offset_edit = _add_spin(vb, "音频偏移(s)", 0.0, -5.0, 5.0, 0.005)
	_diff_edit = _add_spin(vb, "难度", 7.0, 1.0, 16.0, 1.0)

	_add_label(vb, "角色:")
	_char_opt = OptionButton.new()
	for c in CHARACTERS:
		_char_opt.add_item(c[1])
	_char_opt.item_selected.connect(func(i): _set_chart_field("character", CHARACTERS[i][0]))
	vb.add_child(_char_opt)

	vb.add_child(_sep())

	# ---- 轨道
	vb.add_child(_section_label("判定线轨道"))
	_add_label(vb, "轨道（点击选择，双击添加关键帧）")
	_track_list = ItemList.new()
	_track_list.custom_minimum_size = Vector2(280, 120)
	_track_list.item_selected.connect(_on_track_selected)
	_track_list.item_activated.connect(_on_track_activated)
	vb.add_child(_track_list)

	_add_btn(vb, "+ 新建轨道", func(): _add_track())

	vb.add_child(_sep())

	# ---- 关键帧属性
	vb.add_child(_section_label("关键帧属性"))
	_kf_shape_opt = OptionButton.new()
	for s in SHAPES:
		_kf_shape_opt.add_item(s)
	_kf_shape_opt.item_selected.connect(func(i): _update_kf({"shape": i}))
	vb.add_child(_kf_shape_opt)

	_kf_shift = _add_slider(vb, "平移", -1.0, 1.0, func(v): _update_kf({"shift": v}))
	_kf_spread = _add_slider(vb, "间距", 0.2, 2.0, func(v): _update_kf({"spread": v}))
	_kf_wave_amp = _add_slider(vb, "波动幅度", 0.0, 1.0, func(v): _update_kf({"wave_amp": v}))
	_kf_split = _add_slider(vb, "分裂程度", 0.0, 1.0, func(v): _update_kf({"split_amount": v}))
	_kf_flip = CheckBox.new()
	_kf_flip.text = "镜像翻转"
	_kf_flip.toggled.connect(func(on): _update_kf({"flip": on}))
	vb.add_child(_kf_flip)

	_add_btn(vb, "删除关键帧", func():
		if _selected_kf.x >= 0:
			core.remove_keyframe(_selected_kf.x, _selected_kf.y)
			_selected_kf = Vector2i(-1, -1))

	vb.add_child(_sep())

	# ---- 事件
	vb.add_child(_section_label("演出事件"))
	_add_label(vb, "在光标处添加：")
	var ev_grid := GridContainer.new()
	ev_grid.columns = 2
	vb.add_child(ev_grid)
	var evs := [["渐隐", 0], ["分裂", 1], ["隐藏线", 2], ["反向", 3],
		["重力", 4], ["冻结", 5], ["脉冲", 6], ["缩放", 7]]
	for e in evs:
		var b := Button.new()
		b.text = e[0]
		b.custom_minimum_size = Vector2(78, 0)
		var ev_type: int = e[1]
		b.pressed.connect(func(): core.add_event(core.cursor_time, ev_type, 2.0, 1.0))
		ev_grid.add_child(b)

	vb.add_child(_sep())

	# ---- 自动生成
	vb.add_child(_section_label("自动生成（按段落结构）"))
	_add_btn(vb, "生成标准结构", func(): _auto_gen("standard"))
	_add_btn(vb, "生成密集结构", func(): _auto_gen("dense"))
	_add_btn(vb, "生成留白结构", func(): _auto_gen("sparse"))

	vb.add_child(_sep())

	# ---- 校验
	vb.add_child(_section_label("校验"))
	_add_btn(vb, "检查谱面", func(): _validate())

	return scroll


# ---------------------------------------------------------------- 控件工厂

func _add_btn(parent: Control, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	parent.add_child(b)


func _add_label(parent: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", Color(0.7, 0.78, 0.9))
	parent.add_child(l)


func _add_line(parent: Control, label: String, val: String) -> LineEdit:
	var hb := HBoxContainer.new()
	parent.add_child(hb)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(90, 0)
	hb.add_child(l)
	var e := LineEdit.new()
	e.text = val
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(e)
	return e


func _add_spin(parent: Control, label: String, val: float, mn: float, mx: float, step: float) -> SpinBox:
	var hb := HBoxContainer.new()
	parent.add_child(hb)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(90, 0)
	hb.add_child(l)
	var s := SpinBox.new()
	s.min_value = mn
	s.max_value = mx
	s.step = step
	s.value = val
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(s)
	return s


func _add_slider(parent: Control, label: String, mn: float, mx: float, cb: Callable) -> HSlider:
	var hb := HBoxContainer.new()
	parent.add_child(hb)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(90, 0)
	hb.add_child(l)
	var s := HSlider.new()
	s.min_value = mn
	s.max_value = mx
	s.step = 0.01
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(cb)
	hb.add_child(s)
	return s


func _section_label(text: String) -> Label:
	var l := Label.new()
	l.text = "── " + text + " ──"
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", Color(0.45, 0.9, 1.0))
	return l


func _sep() -> Control:
	var s := VSeparator.new()
	s.custom_minimum_size = Vector2(12, 0)
	return s


# ---------------------------------------------------------------- 事件

func _set_tool(t: int) -> void:
	view.tool = t
	for i in range(_tool_buttons.size()):
		_tool_buttons[i].button_pressed = (i == t)


func _set_add_type(t: int) -> void:
	view.add_type = t


func _set_chart_field(key: String, value) -> void:
	core.chart[key] = value
	core.chart_changed.emit()


func _on_chart_changed() -> void:
	var c := core.chart
	if not _title_edit.has_focus():
		_title_edit.text = str(c.get("title", ""))
	if not _artist_edit.has_focus():
		_artist_edit.text = str(c.get("artist", ""))
	if not _composer_edit.has_focus():
		_composer_edit.text = str(c.get("composer", ""))
	if not _license_edit.has_focus():
		_license_edit.text = str(c.get("license", ""))
	if not _bpm_edit.has_focus():
		_bpm_edit.value = float(c.get("bpm", 128.0))
	if not _offset_edit.has_focus():
		_offset_edit.value = float(c.get("offset", 0.0))
	if not _diff_edit.has_focus():
		_diff_edit.value = float(c.get("difficulty", 7))

	# 轨道列表
	_track_list.clear()
	var tracks: Array = c.get("tracks", [])
	for i in range(tracks.size()):
		var kfs: Array = tracks[i].get("keyframes", [])
		_track_list.add_item("轨道 %d  (%d 关键帧)" % [i, kfs.size()])

	# 统计
	var st := PPZ.stats(c)
	_stats_label.text = "音符 %d | TAP %d HOLD %d SLIDE %d FLICK %d | 时长 %.1fs | 密度 %.1f/s | 轨道 %d | 事件 %d" % [
		st["total"], st["tap"], st["hold"], st["slide"], st["flick"],
		st["duration"], st["density"], st["tracks"], st["events"]]


func _on_status(msg: String, is_error: bool) -> void:
	if _status_label:
		_status_label.text = msg
		_status_label.add_theme_color_override("font_color",
			Color(1.0, 0.4, 0.45) if is_error else Color(0.6, 0.95, 0.75))


func _on_note_selected(index: int) -> void:
	core.selected_note = index
	view.queue_redraw()


func _on_note_move(index: int, t: float, lane: int) -> void:
	core.move_note(index, t, lane)


func _on_track_selected(index: int) -> void:
	selected_track = index
	_selected_kf = Vector2i(index, -1)


func _on_track_activated(index: int) -> void:
	# 双击：在光标处添加关键帧
	core.add_keyframe(index, core.cursor_time, 1)
	_selected_kf = Vector2i(index, core.chart["tracks"][index]["keyframes"].size() - 1)
	_refresh_kf_panel()


func _add_track() -> void:
	var tracks: Array = core.chart.get("tracks", [])
	tracks.append({"keyframes": []})
	core.chart["tracks"] = tracks
	core.chart_changed.emit()
	selected_track = tracks.size() - 1


func _update_kf(props: Dictionary) -> void:
	if _selected_kf.x < 0 or _selected_kf.y < 0:
		return
	core.update_keyframe(_selected_kf.x, _selected_kf.y, props)


func _refresh_kf_panel() -> void:
	var tracks: Array = core.chart.get("tracks", [])
	if _selected_kf.x < 0 or _selected_kf.x >= tracks.size():
		return
	var kfs: Array = tracks[_selected_kf.x].get("keyframes", [])
	if _selected_kf.y < 0 or _selected_kf.y >= kfs.size():
		return
	var kf: Dictionary = kfs[_selected_kf.y]
	_kf_shape_opt.selected = int(kf.get("shape", 0))
	_kf_shift.value = float(kf.get("shift", 0.0))
	_kf_spread.value = float(kf.get("spread", 1.0))
	_kf_wave_amp.value = float(kf.get("wave_amp", 0.0))
	_kf_split.value = float(kf.get("split_amount", 0.0))
	_kf_flip.button_pressed = kf.get("flip", false)


# ---------------------------------------------------------------- 文件操作

func _open_json() -> void:
	var dlg := FileDialog.new()
	dlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dlg.filters = PackedStringArray(["*.json ; JSON 谱面"])
	dlg.title = "打开谱面 JSON"
	dlg.file_selected.connect(func(p): core.load_chart_json(p))
	add_child(dlg)
	dlg.popup_centered(Vector2i(800, 600))
	dlg.close_requested.connect(dlg.queue_free)


func _open_ppz() -> void:
	var dlg := FileDialog.new()
	dlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dlg.filters = PackedStringArray(["*.ppz ; PPZ 谱面包"])
	dlg.title = "导入 .ppz"
	dlg.file_selected.connect(func(p): core.import_ppz(p))
	add_child(dlg)
	dlg.popup_centered(Vector2i(800, 600))
	dlg.close_requested.connect(dlg.queue_free)


func _open_audio() -> void:
	var dlg := FileDialog.new()
	dlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dlg.filters = PackedStringArray(["*.wav, *.ogg, *.mp3 ; 音频文件"])
	dlg.title = "载入音频"
	dlg.file_selected.connect(func(p): core.load_audio(p))
	add_child(dlg)
	dlg.popup_centered(Vector2i(800, 600))
	dlg.close_requested.connect(dlg.queue_free)


func _export_ppz() -> void:
	# 同步左侧输入
	core.chart["title"] = _title_edit.text
	core.chart["artist"] = _artist_edit.text
	core.chart["composer"] = _composer_edit.text
	core.chart["license"] = _license_edit.text
	core.chart["bpm"] = _bpm_edit.value
	core.chart["offset"] = _offset_edit.value
	core.chart["difficulty"] = int(_diff_edit.value)

	var dlg := FileDialog.new()
	dlg.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dlg.filters = PackedStringArray(["*.ppz ; PPZ 谱面包"])
	dlg.title = "导出 .ppz"
	dlg.current_file = "chart.ppz"
	dlg.file_selected.connect(func(p):
		if not p.ends_with(".ppz"):
			p += ".ppz"
		core.export_ppz(p)
	)
	add_child(dlg)
	dlg.popup_centered(Vector2i(800, 600))
	dlg.close_requested.connect(dlg.queue_free)


func _validate() -> void:
	var errs := PPZ.validate(core.chart)
	if errs.is_empty():
		_on_status("校验通过 ✓", false)
	else:
		var msg := "发现 %d 个问题：" % errs.size()
		for i in range(mini(8, errs.size())):
			msg += "\n· " + errs[i]
		_on_status(msg, true)


func _auto_gen(kind: String) -> void:
	var S = load("res://src/ChartBuilder.gd")
	var sections: Array = []
	match kind:
		"sparse":
			sections = [
				S.Section.new("intro", 8, 0.22, 2.0),
				S.Section.new("verse", 8, 0.4, 3.5),
				S.Section.new("build", 4, 0.55, 5.0),
				S.Section.new("break", 4, 0.3, 2.5),
				S.Section.new("climax", 8, 0.85, 8.0),
				S.Section.new("outro", 4, 0.35, 3.0),
			]
		"dense":
			sections = [
				S.Section.new("drop", 8, 0.9, 9.0),
				S.Section.new("rush", 8, 0.95, 10.0),
				S.Section.new("peak", 8, 1.0, 11.0),
			]
		_:
			sections = [
				S.Section.new("intro", 4, 0.25, 2.5),
				S.Section.new("verse", 8, 0.45, 4.0),
				S.Section.new("pre", 4, 0.6, 6.0),
				S.Section.new("chorus", 8, 0.85, 8.0),
				S.Section.new("break", 4, 0.35, 3.0),
				S.Section.new("chorus2", 8, 0.9, 9.0),
				S.Section.new("outro", 4, 0.4, 4.0),
			]
	core.auto_generate(sections)
