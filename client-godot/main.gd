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


func _ready() -> void:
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


func _process(_delta: float) -> void:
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
