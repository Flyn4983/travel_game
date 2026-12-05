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

var stage_viewport: SubViewport
var stage_root: Node3D
var stage_camera: Camera3D

# 数字人（G1：情绪→表情实时驱动）
const AVATAR_GLB := "res://assets/digital_human/facecap_godot.glb"
var avatar_root: Node3D
var face_map := {}      # ARKit 名 -> [{mesh, idx}]
var face_current := {}  # 当前权重（平滑中）
var face_target := {}   # 目标权重（情绪预设）


func _ready() -> void:
	_build_stage()
	_build_ui()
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
		_run_demo()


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


func _build_ui() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)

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
	vbox.add_child(top)

	quest_label = Label.new()
	quest_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quest_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	vbox.add_child(quest_label)

	chat_log = RichTextLabel.new()
	chat_log.scroll_following = true
	chat_log.selection_enabled = true
	chat_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chat_log.add_theme_font_size_override("normal_font_size", 16)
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
	if d.get("scenarios") is Array:
		_fill_scenarios(d["scenarios"])


func _show_quest(q: Dictionary) -> void:
	var hint := String(q.get("next_hint", ""))
	quest_label.text = "任务 %s · %s%s" % [
		q.get("quest_id", "?"), q.get("state", "?"),
		"\n提示：" + hint if hint != "" else ""]


func _fill_scenarios(ids: Array) -> void:
	scenario_opt.clear()
	scenario_opt.disabled = false
	for id in ids:
		scenario_opt.add_item(String(id))
		scenario_opt.set_item_metadata(scenario_opt.item_count - 1, String(id))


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
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE  # 输入让给上层 UI
	stage_viewport = SubViewport.new()
	stage_viewport.own_world_3d = true
	container.add_child(stage_viewport)
	add_child(container)
	stage_root = Node3D.new()
	stage_viewport.add_child(stage_root)
	stage_camera = Camera3D.new()
	stage_viewport.add_child(stage_camera)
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
	_place_avatar()


## 数字人始终站在相机左前方、面向镜头——任意 recipe 场景都保证同框
func _place_avatar() -> void:
	var xf := stage_camera.global_transform
	avatar_root.global_position = xf.origin - xf.basis.x * 0.9 \
			- xf.basis.y * 0.08 - xf.basis.z * 2.6
	avatar_root.look_at(stage_camera.global_position, Vector3.UP)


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
