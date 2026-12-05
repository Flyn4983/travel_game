extends Control
## 文旅 XR 生成式数字人平台 —— Godot 试验线客户端（文本模式起步）
##
## 平台化铁律：客户端不硬编码任何景点内容——场景列表由服务端 session.start 下发，
## NPC 应答/任务状态全部来自场景包。协议见 docs/architecture.md。
##
## 运行前置：python server/ws_server.py（mock 模式即可）
## 冒烟自检：Godot --headless --path client-godot -- autoquit

const WS_URL := "ws://127.0.0.1:8765"
const RECONNECT_INTERVAL := 3.0

var peer := WebSocketPeer.new()
var connected := false

var status_label: Label
var quest_label: Label
var chat_log: RichTextLabel
var input_line: LineEdit
var send_btn: Button
var scenario_opt: OptionButton
var title_label: Label          # 场景名大字（display_name 来自服务端，零硬编码）
var menu_panel: PanelContainer  # 演示主菜单（选景点）
var menu_box: VBoxContainer
var root_hbox: HBoxContainer

var stage_viewport: SubViewport
var stage_root: Node3D
var stage_camera: Camera3D

# 数字人（G1：情绪→表情实时驱动）
const AVATAR_GLB := "res://assets/digital_human/facecap_godot.glb"
var avatar_root: Node3D
var face_map := {}      # ARKit 名 -> [{mesh, idx}]
var face_current := {}  # 当前权重（平滑中）
var face_target := {}   # 目标权重（情绪预设）
var avatar_cfg := {}    # 当前场景的数字人摆位（来自 scene_gen.avatar 配方，缺省特写模式）
var _fp_mode := false   # 第一人称模式（大场景：游客视角置身高、拖动环顾四周）
var _fp_dragging := false
var _fp_yaw := 0.0
var _fp_pitch := 0.0
var _fps_sum := 0.0     # 巡游模式帧率采样（lambda 按值捕获局部变量，须用成员变量）
var _fps_n := 0
var _fps_t := 0.0


func _ready() -> void:
	_build_ui()
	_build_stage()
	_build_menu()
	_connect_server()
	var t := Timer.new()
	t.wait_time = RECONNECT_INTERVAL
	t.timeout.connect(_connect_server)
	add_child(t)
	t.start()
	if OS.get_cmdline_user_args().has("autoquit"):
		get_tree().create_timer(6.0).timeout.connect(
			func():
				print("[godot client] autoquit")
				get_tree().quit(0))
	elif OS.get_cmdline_user_args().has("demo"):
		menu_panel.visible = false
		_run_demo()
	elif OS.get_cmdline_user_args().has("shot"):
		_run_shots()
	elif _tour_arg() != "":
		_run_tour(_tour_arg())


## 通用巡游模式参数：-- tour <scenario_id>
func _tour_arg() -> String:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "tour" and i + 1 < args.size():
			return args[i + 1]
	return ""


## 通用巡游模式（任意景点）：自动选场景 → 触发剧情 → 截图 → 输出平均帧率后退出
func _run_tour(sid: String) -> void:
	menu_panel.visible = false
	get_tree().create_timer(1.0).timeout.connect(func():
		_chat("（tour）切换到 %s …" % sid, Color(1, 0.8, 0.4))
		peer.send_text(JSON.stringify({"type": "scenario.select", "scenario": sid})))
	get_tree().create_timer(2.5).timeout.connect(func():
		peer.send_text(JSON.stringify({"type": "text.in", "text": "带我参观吧"})))
	get_tree().create_timer(8.0).timeout.connect(func():
		get_viewport().get_texture().get_image().save_png("user://_tour_%s.png" % sid)
		print("[godot client] tour shot saved: ", OS.get_user_data_dir()))
	# 环顾自检：9s 合成"左键按下+水平/垂直拖动+抬起"，10s 再截一张（两张对比应看到视角转动）
	get_tree().create_timer(9.0).timeout.connect(func():
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		press.position = Vector2(500, 360)
		Input.parse_input_event(press)
		for i in 12:
			var mv := InputEventMouseMotion.new()
			mv.position = Vector2(500 + i * 18, 360)
			mv.relative = Vector2(18, -8)
			Input.parse_input_event(mv)
		var rel := InputEventMouseButton.new()
		rel.button_index = MOUSE_BUTTON_LEFT
		rel.pressed = false
		rel.position = Vector2(716, 264)
		Input.parse_input_event(rel))
	get_tree().create_timer(10.0).timeout.connect(func():
		get_viewport().get_texture().get_image().save_png("user://_tour_%s_look.png" % sid)
		print("[godot client] tour look-around shot saved"))
	get_tree().create_timer(12.0).timeout.connect(func(): get_tree().quit(0))
	# 帧率采样：2-10 秒间累计（Engine 平滑帧率，process delta 在无 _process 节点上不可靠）
	get_tree().process_frame.connect(func():
		_fps_t += get_process_delta_time()
		if _fps_t >= 2.0 and _fps_t < 10.0 and Engine.get_frames_per_second() > 0:
			_fps_sum += Engine.get_frames_per_second()
			_fps_n += 1)
	get_tree().create_timer(10.5).timeout.connect(func():
		if _fps_n > 0:
			print("[godot client] tour avg_fps=%.1f (n=%d)" % [_fps_sum / _fps_n, _fps_n]))


## shot 模式：自动截"主菜单"与"体验中"两图（整窗含 UI；路径 user:// 兼容导出版）
func _run_shots() -> void:
	get_tree().create_timer(2.5).timeout.connect(func():
		get_viewport().get_texture().get_image().save_png("user://_shot_menu.png")
		print("[godot client] menu shot saved: ", OS.get_user_data_dir()))
	get_tree().create_timer(4.0).timeout.connect(func():
		_start_experience("met_lion_sallet"))
	get_tree().create_timer(7.5).timeout.connect(func():
		peer.send_text(JSON.stringify({"type": "text.in", "text": "带我参观吧"})))
	get_tree().create_timer(12.0).timeout.connect(func():
		get_viewport().get_texture().get_image().save_png("user://_shot_experience.png")
		print("[godot client] experience shot saved"))
	get_tree().create_timer(13.0).timeout.connect(func(): get_tree().quit(0))


## demo 模式：自动跑"切场景→对话→剧情触发→3DGS 实景生成"，三情绪各截图留证（G1）
func _run_demo() -> void:
	get_tree().create_timer(1.0).timeout.connect(func():
		_chat("（demo）切换到狮头盔特展…", Color(1, 0.8, 0.4))
		peer.send_text(JSON.stringify({"type": "scenario.select", "scenario": "met_lion_sallet"})))
	get_tree().create_timer(3.0).timeout.connect(func():
		_chat("（demo）我：带我参观吧", Color(0.9, 0.9, 0.9))
		peer.send_text(JSON.stringify({"type": "text.in", "text": "带我参观吧"})))  # excited
	get_tree().create_timer(6.0).timeout.connect(func():
		_chat("（demo）我：唉，可惜没赶上当年的阅兵", Color(0.9, 0.9, 0.9))
		peer.send_text(JSON.stringify({"type": "text.in", "text": "唉，可惜啊"})))  # sad
	get_tree().create_timer(9.5).timeout.connect(func():
		_chat("（demo）我：谢谢你的讲解", Color(0.9, 0.9, 0.9))
		peer.send_text(JSON.stringify({"type": "text.in", "text": "谢谢你的讲解"})))  # neutral
	get_tree().create_timer(16.0).timeout.connect(func():
		_chat("（demo）我：带我去你的工坊，搭个工坊给我看看", Color(0.9, 0.9, 0.9))
		peer.send_text(JSON.stringify({"type": "text.in", "text": "搭个工坊给我看看"})))  # code.gen
	for item in [[6.0, "excited"], [9.5, "sad"], [13.5, "neutral"], [20.0, "forge"]]:
		get_tree().create_timer(item[0]).timeout.connect(func():
			var img := stage_viewport.get_texture().get_image()
			var path := "res://_demo_shot_%s.png" % item[1]
			img.save_png(path)
			print("[godot client] demo shot saved: ", path, " size=", img.get_size()))
	get_tree().create_timer(21.0).timeout.connect(func(): get_tree().quit(0))


## 产品化布局：左侧 3D 舞台（expand）+ 右侧 330px 信息侧栏（状态/场景/任务/对话/输入）
func _build_ui() -> void:
	root_hbox = HBoxContainer.new()
	root_hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_hbox.add_theme_constant_override("separation", 8)
	add_child(root_hbox)

	var side := PanelContainer.new()
	side.custom_minimum_size = Vector2(330, 0)
	var side_style := StyleBoxFlat.new()
	side_style.bg_color = Color(0.07, 0.08, 0.11, 0.88)
	side_style.set_corner_radius_all(8)
	side.add_theme_stylebox_override("panel", side_style)
	root_hbox.add_child(side)

	var margin := MarginContainer.new()
	for side_m in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side_m, 10)
	side.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)

	title_label = Label.new()
	title_label.text = "华夏实景 · 生成式数字人导览"
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_label.add_theme_font_size_override("font_size", 20)
	title_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	vbox.add_child(title_label)

	status_label = Label.new()
	status_label.text = "未连接"
	vbox.add_child(status_label)

	var top := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = "场景："
	scenario_opt = OptionButton.new()
	scenario_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scenario_opt.disabled = true
	scenario_opt.item_selected.connect(_on_scenario_selected)
	top.add_child(lbl)
	top.add_child(scenario_opt)
	var menu_btn := Button.new()
	menu_btn.text = "☰"
	menu_btn.tooltip_text = "返回主菜单"
	menu_btn.pressed.connect(_toggle_menu)
	top.add_child(menu_btn)
	vbox.add_child(top)

	quest_label = Label.new()
	quest_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quest_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	vbox.add_child(quest_label)

	chat_log = RichTextLabel.new()
	chat_log.scroll_following = true
	chat_log.selection_enabled = true
	chat_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chat_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_log.add_theme_font_size_override("normal_font_size", 15)
	vbox.add_child(chat_log)

	var bottom := HBoxContainer.new()
	input_line = LineEdit.new()
	input_line.placeholder_text = "和 NPC 对话…（回车发送）"
	input_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input_line.text_submitted.connect(func(_t: String): _on_send())
	send_btn = Button.new()
	send_btn.text = "发送"
	send_btn.pressed.connect(_on_send)
	bottom.add_child(input_line)
	bottom.add_child(send_btn)
	vbox.add_child(bottom)


# ---------- 演示主菜单（景点列表来自服务端，零硬编码）----------
func _build_menu() -> void:
	menu_panel = PanelContainer.new()
	menu_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.05, 0.09, 0.94)
	menu_panel.add_theme_stylebox_override("panel", style)
	add_child(menu_panel)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_panel.add_child(center)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	box.custom_minimum_size = Vector2(520, 0)
	center.add_child(box)

	var title := Label.new()
	title.text = "华夏实景 · 生成式数字人导览"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	box.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "AI + 开源 Godot 试验线 · 选择景点开始体验"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_color_override("font_color", Color(0.7, 0.75, 0.85))
	box.add_child(subtitle)

	menu_box = VBoxContainer.new()
	menu_box.add_theme_constant_override("separation", 10)
	box.add_child(menu_box)

	var hint := Label.new()
	hint.text = "对话推进剧情 · NPC 实时生成场景 · 数字人表情随情绪变化"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_color_override("font_color", Color(0.55, 0.6, 0.7))
	hint.add_theme_font_size_override("font_size", 13)
	box.add_child(hint)


func _fill_menu_buttons(ids: Array) -> void:
	_fill_scenarios(ids)
	if menu_box.get_child_count() > 0:
		return  # 只建一次
	for id_v in ids:
		var sid := String(id_v)
		var btn := Button.new()
		btn.text = "　▶  %s" % _scenario_display(sid)
		btn.set_meta("sid", sid)
		btn.custom_minimum_size = Vector2(0, 46)
		btn.add_theme_font_size_override("font_size", 18)
		btn.pressed.connect(func(): _start_experience(sid))
		menu_box.add_child(btn)


## 侧栏"菜单"切换按钮（挂场景行旁）
func _toggle_menu() -> void:
	menu_panel.visible = not menu_panel.visible


## 场景 display_name 缓存（session.start/scenario.select 响应下发）
var _display_names := {}

func _scenario_display(sid: String) -> String:
	return String(_display_names.get(sid, sid))


func _start_experience(sid: String) -> void:
	menu_panel.visible = false
	if peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
		_chat("（尚未连接服务端，请先启动 python server/ws_server.py）", Color(1, 0.4, 0.4))
		menu_panel.visible = true
		return
	if sid != "":
		peer.send_text(JSON.stringify({"type": "scenario.select", "scenario": sid}))


func _set_status(text: String, color: Color) -> void:
	status_label.text = text
	status_label.add_theme_color_override("font_color", color)


func _chat(text: String, color: Color) -> void:
	chat_log.push_color(color)
	chat_log.append_text(text + "\n")
	chat_log.pop()


# ---------- WebSocket ----------

func _connect_server() -> void:
	if peer.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		return
	peer = WebSocketPeer.new()
	peer.connect_to_url(WS_URL)
	_set_status("连接中… " + WS_URL, Color(1, 0.7, 0.2))


func _process(delta: float) -> void:
	_update_face(delta)
	peer.poll()
	match peer.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not connected:
				connected = true
				_set_status("已连接 " + WS_URL, Color(0.4, 1, 0.5))
				peer.send_text(JSON.stringify({"type": "session.start"}))
			while peer.get_available_packet_count() > 0:
				_on_packet(peer.get_packet())
		WebSocketPeer.STATE_CLOSED:
			if connected:
				connected = false
				_set_status("连接断开，%d 秒后自动重连…" % int(RECONNECT_INTERVAL), Color(1, 0.4, 0.4))
				_chat("[连接断开]", Color(1, 0.4, 0.4))


func _on_packet(pkt: PackedByteArray) -> void:
	if pkt.size() > 6 and pkt.slice(0, 6).get_string_from_ascii() == "AUDIO":
		_chat("（收到音频帧 %d 字节，M2 阶段接入播放）" % (pkt.size() - 6), Color(0.6, 0.6, 0.7))
		return
	var data: Variant = JSON.parse_string(pkt.get_string_from_utf8())
	if data == null or not (data is Dictionary):
		_chat("（收到无法解析的消息）", Color(1, 0.4, 0.4))
		return
	match String(data.get("type", "")):
		"npc.reply":
			_on_npc_reply(data)
		"quest.update":
			_show_quest(data)
		"scene.cmd":
			_on_scene_cmd(data)
		"code.gen":
			_on_code_gen(data)
		"error":
			_chat("服务端错误: %s" % data.get("message", ""), Color(1, 0.4, 0.4))


func _on_npc_reply(d: Dictionary) -> void:
	var npc := String(d.get("npc_id", "?"))
	var scenario := String(d.get("scenario", ""))
	var header := npc if scenario == "" else "%s（%s）" % [npc, scenario]
	_chat("【%s】%s" % [header, d.get("reply", "")], Color(0.55, 0.85, 1.0))
	var emo := String(d.get("emotion", ""))
	var act := String(d.get("action_hint", ""))
	if emo != "" or act != "":
		_chat("　·情绪 %s / 动作 %s" % [emo, act], Color(0.55, 0.6, 0.65))
	# G1：情绪 → 数字人表情（平滑过渡由 _process 驱动）
	if face_map.size() > 0:
		face_target = DigitalHumanExpression.preset(emo if emo != "" else "neutral")
	if d.get("quest_update") is Dictionary:
		_show_quest(d["quest_update"])
	# display_name → 场景大标题 + 菜单按钮文案缓存（零景点硬编码）
	if d.has("display_name"):
		var dn := String(d["display_name"])
		title_label.text = dn
		_display_names[String(d.get("scenario", ""))] = dn
	if d.get("scenarios") is Array:
		_fill_menu_buttons(d["scenarios"])
	if d.get("scenario_catalog") is Array:
		for entry in d["scenario_catalog"]:
			if entry is Dictionary:
				_display_names[String(entry.get("id", ""))] = String(entry.get("name", ""))
		# 目录晚于场景列表到达时，补一次按钮文案刷新
		_refresh_menu_labels()


func _refresh_menu_labels() -> void:
	for btn in menu_box.get_children():
		if btn is Button and btn.has_meta("sid"):
			btn.text = "　▶  %s" % _scenario_display(String(btn.get_meta("sid")))
	for i in scenario_opt.item_count:
		var sid := String(scenario_opt.get_item_metadata(i))
		if sid != "":
			scenario_opt.set_item_text(i, _scenario_display(sid))


func _show_quest(q: Dictionary) -> void:
	var hint := String(q.get("next_hint", ""))
	quest_label.text = "任务 %s · %s%s" % [
		q.get("quest_id", "?"), q.get("state", "?"),
		"\n提示：" + hint if hint != "" else ""]


func _fill_scenarios(ids: Array) -> void:
	scenario_opt.clear()
	scenario_opt.disabled = false
	for id in ids:
		var sid := String(id)
		scenario_opt.add_item(_scenario_display(sid))
		scenario_opt.set_item_metadata(scenario_opt.item_count - 1, sid)


func _on_scenario_selected(idx: int) -> void:
	var sid := String(scenario_opt.get_item_metadata(idx))
	if sid == "":
		return
	peer.send_text(JSON.stringify({"type": "scenario.select", "scenario": sid}))


func _on_send() -> void:
	var text := input_line.text.strip_edges()
	if text == "":
		return
	if peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
		_chat("（未连接，消息未发送）", Color(1, 0.4, 0.4))
		return
	_chat("我：" + text, Color(0.9, 0.9, 0.9))
	peer.send_text(JSON.stringify({"type": "text.in", "text": text}))
	input_line.text = ""


# ---------- 生成式场景（scene.cmd，M1-G）----------
## 配方来自服务端场景包 scene_gen（平台化：客户端只做通用构建器，零景点内容）

func _build_stage() -> void:
	var container := SubViewportContainer.new()
	container.stretch = true
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE  # 输入让给上层 UI
	stage_viewport = SubViewport.new()
	stage_viewport.own_world_3d = true
	container.add_child(stage_viewport)
	root_hbox.add_child(container)
	stage_root = Node3D.new()
	stage_viewport.add_child(stage_root)
	stage_camera = Camera3D.new()
	stage_viewport.add_child(stage_camera)
	stage_camera.position = Vector3(0, 0.9, 2.4)
	stage_camera.look_at(Vector3(0, 0.7, 0))
	# 通用默认环境（菜单/空场景兜底，非景点内容；挂 stage_root，scene.cmd 重建时一并清除）
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.09, 0.10, 0.14)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.7, 0.75, 0.9)
	e.ambient_light_energy = 0.8
	env.environment = e
	stage_root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 30, 0)
	stage_root.add_child(sun)
	# 数字人头模常驻舞台（scene.cmd 重建只清 stage_root，不影响数字人）
	avatar_root = Node3D.new()
	stage_viewport.add_child(avatar_root)
	var glb: PackedScene = load(AVATAR_GLB)
	if glb == null:
		_chat("（数字人资产缺失：%s——未跑 --import）" % AVATAR_GLB, Color(1, 0.5, 0.3))
		return
	var model := glb.instantiate()
	model.rotation_degrees = Vector3(0, 180, 0)  # 头模默认背对 -Z，转向相机
	avatar_root.add_child(model)
	for mi in avatar_root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or m.mesh.get_blend_shape_count() == 0:
			continue
		for i in m.mesh.get_blend_shape_count():
			var arkit := DigitalHumanExpression.normalize_name(m.mesh.get_blend_shape_name(i))
			if not face_map.has(arkit):
				face_map[arkit] = []
			face_map[arkit].append({"mesh": m, "idx": i})


func _on_scene_cmd(d: Dictionary) -> void:
	var recipe: Dictionary = d.get("recipe", {})
	_build_scene(recipe)
	var scene_name := String(recipe.get("name", d.get("scene_id", "")))
	_chat("【生成式场景】%s：%s（对象 %d 个）" % [
		scene_name, recipe.get("caption", ""), recipe.get("objects", []).size()],
		Color(0.5, 1.0, 0.6))


func _build_scene(recipe: Dictionary) -> void:
	for c in stage_root.get_children():
		c.queue_free()
	# 环境 + 光照
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = _array_color(recipe.get("fog_color", [0.1, 0.1, 0.1]))
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = float(recipe.get("ambient_energy", 0.8))
	var we := WorldEnvironment.new()
	we.environment = env
	stage_root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, -30, 0)
	stage_root.add_child(sun)
	# 程序化构建配方对象（type=splat 时加载 3DGS 实景资产，GDGS Raster 后端渲染）
	for obj in recipe.get("objects", []):
		if String(obj.get("type", "")) == "splat":
			_add_splat(obj)
			continue
		var mesh := _make_mesh(obj)
		if mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		var p: Array = obj.get("pos", [0, 0, 0])
		mi.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
		mi.rotation_degrees = Vector3(float(obj.get("rotate_deg_x", 0)),
				float(obj.get("rotate_deg_y", 0)), float(obj.get("rotate_deg_z", 0)))
		mi.material_override = _make_material(obj)
		stage_root.add_child(mi)
	# 相机
	var cam: Dictionary = recipe.get("camera", {})
	var cp: Array = cam.get("pos", [0, 2, 8])
	var cl: Array = cam.get("look_at", [0, 0, 0])
	stage_camera.position = Vector3(float(cp[0]), float(cp[1]), float(cp[2]))
	stage_camera.look_at(Vector3(float(cl[0]), float(cl[1]), float(cl[2])))
	avatar_cfg = recipe.get("avatar", {})
	_fp_mode = avatar_cfg.has("floor_y")
	if _fp_mode:
		# 第一人称：从配方相机初始化 yaw/pitch，此后拖动环顾
		var fwd := -stage_camera.global_transform.basis.z
		_fp_yaw = atan2(-fwd.x, -fwd.z)
		_fp_pitch = asin(clampf(fwd.y, -1.0, 1.0))
	_place_avatar()


## 第一人称环顾：按住鼠标拖动旋转视角（仅大场景 floor_y 模式；UI 事件优先不抢）
func _unhandled_input(event: InputEvent) -> void:
	if not _fp_mode:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_fp_dragging = event.pressed
	elif event is InputEventMouseMotion and _fp_dragging:
		_fp_yaw -= event.relative.x * 0.003
		_fp_pitch = clampf(_fp_pitch - event.relative.y * 0.003, -1.3, 1.3)
		stage_camera.rotation = Vector3(_fp_pitch, _fp_yaw, 0.0)  # YXZ 欧拉，FPS 式


## 数字人摆位：特写模式（缺省，相机左前方）或环境模式（配方 avatar.floor_y 时
## 锚定场景地面，可传 pos 绝对站位；dist/side/scale 由 pack 驱动）
func _place_avatar() -> void:
	var xf := stage_camera.global_transform
	var side := float(avatar_cfg.get("side", 1.0))
	var dist := float(avatar_cfg.get("dist", 5.0))
	var scl := float(avatar_cfg.get("scale", 0.6))
	if avatar_cfg.has("pos"):
		# 场景内固定站位（大场景：NPC 站在剧情点位，游客环顾可见）
		var pp: Array = avatar_cfg.get("pos", [0, 0, 0])
		avatar_root.global_position = Vector3(float(pp[0]), float(pp[1]), float(pp[2]))
	elif avatar_cfg.has("floor_y"):
		# 相机前方地面投影（大场景：数字人"站"在地上）
		var fwd := -xf.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		var right := xf.basis.x
		right.y = 0.0
		right = right.normalized()
		var base := xf.origin + fwd * dist - right * side
		avatar_root.global_position = Vector3(base.x,
				float(avatar_cfg.get("floor_y", 0.0)), base.z)
	else:
		avatar_root.global_position = xf.origin - xf.basis.x * side \
				- xf.basis.y * 0.08 - xf.basis.z * dist
	var look := avatar_root.global_position
	if avatar_cfg.has("floor_y") and not avatar_cfg.has("pos"):
		look.y = stage_camera.global_position.y
	avatar_root.look_at(Vector3(stage_camera.global_position.x,
			look.y, stage_camera.global_position.z), Vector3.UP)
	avatar_root.scale = Vector3(scl, scl, scl)


func _add_splat(obj: Dictionary) -> void:
	var path := String(obj.get("asset", ""))
	var res: GaussianResource = load(path)
	if res == null:
		_chat("（splat 资源加载失败: %s——未跑 --import 或资产缺失）" % path, Color(1, 0.5, 0.3))
		return
	var node := GaussianSplatNode.new()
	node.gaussian = res
	var p: Array = obj.get("pos", [0, 0, 0])
	node.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
	var s: Array = obj.get("scale", [1, 1, 1])
	node.scale = Vector3(float(s[0]), float(s[1]), float(s[2]))
	stage_root.add_child(node)


func _make_mesh(obj: Dictionary) -> Mesh:
	var t := String(obj.get("type", ""))
	var s: Array = obj.get("size", [1, 1, 1])
	match t:
		"ground":
			var g := BoxMesh.new()
			g.size = Vector3(float(s[0]), 0.2, float(s[1]))
			return g
		"box":
			var b := BoxMesh.new()
			b.size = Vector3(float(s[0]), float(s[1]), float(s[2]))
			return b
		"cylinder":
			var c := CylinderMesh.new()
			c.top_radius = float(s[0]) / 2.0
			c.bottom_radius = float(s[0]) / 2.0
			c.height = float(s[1])
			return c
		"sphere":
			var sp := SphereMesh.new()
			sp.radius = float(s[0]) / 2.0
			sp.height = float(s[0])
			return sp
		"torus":
			var to := TorusMesh.new()
			to.outer_radius = float(s[0]) / 2.0
			to.inner_radius = float(s[0]) / 2.0 - float(s[2])
			return to
	return null


func _make_material(obj: Dictionary) -> StandardMaterial3D:
	var c: Array = obj.get("color", [0.5, 0.5, 0.5])
	var m := StandardMaterial3D.new()
	m.albedo_color = _array_color(c)
	if obj.has("emissive"):
		m.emission_enabled = true
		m.emission = _array_color(c)
		m.emission_energy_multiplier = float(obj["emissive"])
	return m


func _array_color(a: Array) -> Color:
	return Color(float(a[0]), float(a[1]), float(a[2]))


# ---------- code.gen：AI 生成代码热载（G2）----------
## 服务端已过 code_safety，客户端二次校验（防御纵深）后并存式热载执行。
## 并存式 = 每代代码用新 GDScript 对象（gen_hotload.gd 实测结论），旧实例不受影响。

func _on_code_gen(d: Dictionary) -> void:
	var code := String(d.get("code", ""))
	var sid := String(d.get("scene_id", "generated"))
	var v := GeneratedCodeSafety.validate(code)
	if not v["ok"]:
		_chat("【AI 生成代码】%s 客户端校验拒绝：%s" % [sid, v["reason"]], Color(1, 0.4, 0.4))
		return
	var gd := GDScript.new()
	gd.source_code = code
	var err := gd.reload()
	if err != OK:
		_chat("【AI 生成代码】%s 编译失败（%d）" % [sid, err], Color(1, 0.4, 0.4))
		return
	var node = gd.new()
	node.build_scene()
	stage_root.add_child(node)  # 归入生成场景容器，随 scene.cmd 重建统一管理
	_chat("【AI 生成代码】%s 热载执行成功（%d 行）" % [
			sid, code.strip_edges().split("\n").size()], Color(0.6, 1.0, 0.7))


# ---------- 数字人表情驱动（G1）----------
## 目标权重的平滑逼近（≈1.5s 过渡防跳变）+ 每 4s 自动眨眼；真实设备换 XRFaceTracker 权重即可
func _update_face(delta: float) -> void:
	if face_map.is_empty():
		return
	var t := Time.get_ticks_msec() / 1000.0
	var ph := fmod(t, 4.2)
	var blink := exp(-pow((ph - 2.1) * 8.0, 2.0))  # 高斯脉冲眨眼
	var k := clampf(delta * 2.5, 0.0, 1.0)
	var keys := face_target.keys()
	for w in face_current.keys():
		if not keys.has(w):
			keys.append(w)
	for arkit in keys:
		var target := float(face_target.get(arkit, 0.0))
		var cur := lerpf(float(face_current.get(arkit, 0.0)), target, k)
		if arkit == "eyeBlinkLeft" or arkit == "eyeBlinkRight":
			cur = maxf(cur, blink)
		face_current[arkit] = cur
		for entry in face_map[arkit]:
			(entry["mesh"] as MeshInstance3D).set_blend_shape_value(entry["idx"], cur)
