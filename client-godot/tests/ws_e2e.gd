extends SceneTree
## Godot 客户端 WS 端到端冒烟测试（headless）
##
## 前置：python server/ws_server.py 已启动（mock 模式，127.0.0.1:8765）
## 运行：Godot_v4.7.2-stable_win64.exe --headless --path client-godot --script tests/ws_e2e.gd
##
## 平台化铁律：断言只依赖 WS 协议与场景包 mock 数据，不硬编码运行时内容。

const URL := "ws://127.0.0.1:8765"
const TIMEOUT := 25.0

var peer: WebSocketPeer
var elapsed := 0.0
var step := 0
var started := false
var fail_count := 0
var pending_scene := {}  # 上一步声明 expect_scene 后，等待对应 scene.cmd 到达
var pending_code := {}   # 同理，等待 code.gen（G2）

# 每步：send 消息 + reply 应包含关键词 + 可选 npc_id / scenarios / quest_update 断言
var steps := [
	{
		"send": {"type": "session.start"},
		"reply_has": "会话已建立",
		"npc_id": "terracotta_archer",
		"scenarios": ["met_lion_sallet", "terracotta", "zhaozhou_bridge"],
	},
	{
		"send": {"type": "text.in", "text": "你们是怎么被制作出来的"},
		"reply_has": "泥条",
		"quest": {"state": "explaining"},
	},
	{
		"send": {"type": "text.in", "text": "带我去地宫探险吧"},
		"reply_has": "地宫",
		"quest": {"state": "started", "quest_id": "dungeon_exploration"},
		"expect_scene": {"scene_id": "dungeon_exploration"},
	},
	{
		"send": {"type": "scenario.select", "scenario": "zhaozhou_bridge"},
		"reply_has": "赵州桥",
		"npc_id": "zhaozhou_li_chun",
	},
	{
		"send": {"type": "text.in", "text": "这桥是怎么建的"},
		"reply_has": "敞肩",
		"quest": {"state": "designing"},
	},
	{
		"send": {"type": "text.in", "text": "我来评评理"},
		"reply_has": "断个公道",
		"quest": {"state": "debating", "quest_id": "bridge_debate"},
		"expect_scene": {"scene_id": "bridge_debate"},
	},
	{
		"send": {"type": "scenario.select", "scenario": "met_lion_sallet"},
		"reply_has": "狮头盔",
		"npc_id": "met_leone",
	},
	{
		"send": {"type": "text.in", "text": "带我参观吧"},
		"reply_has": "走近",
		"quest": {"state": "started", "quest_id": "exhibit_tour"},
		"expect_scene": {"scene_id": "exhibit_tour"},
	},
	{
		"send": {"type": "text.in", "text": "搭个工坊给我看看"},
		"expect_code": {"scene_id": "gen_forge"},
	},
]


func _initialize() -> void:
	peer = WebSocketPeer.new()
	peer.connect_to_url(URL)
	print("[godot-e2e] connecting %s" % URL)


func _process(delta: float) -> bool:
	elapsed += delta
	if elapsed > TIMEOUT:
		_fail("测试超时（step=%d/%d）" % [step, steps.size()])
		_finish()
		return true
	peer.poll()
	if peer.get_ready_state() == WebSocketPeer.STATE_OPEN and not started:
		started = true
		print("[godot-e2e] connected, send step0")
		peer.send_text(JSON.stringify(steps[0]["send"]))
	while peer.get_available_packet_count() > 0:
		var data: Variant = JSON.parse_string(peer.get_packet().get_string_from_utf8())
		if data is Dictionary:
			_handle(data)
	if peer.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		_fail("连接被服务端关闭（step=%d）" % step)
		_finish()
		return true
	return false


func _handle(d: Dictionary) -> void:
	var t := String(d.get("type", ""))
	if t == "error":
		_fail("服务端 error: %s" % d.get("message", ""))
		_finish()
		return
	if t == "scene.cmd":
		if pending_scene.is_empty():
			_fail("收到意外 scene.cmd: %s" % d.get("scene_id", ""))
		else:
			var recipe: Dictionary = d.get("recipe", {})
			_check(String(d.get("scene_id", "")) == String(pending_scene["scene_id"])
					and recipe.get("objects", []).size() > 0,
					"scene.cmd 应为 %s 且 objects 非空（实际 objects=%d）"
					% [pending_scene["scene_id"], recipe.get("objects", []).size()])
			pending_scene = {}
		return
	if t == "code.gen":
		if pending_code.is_empty():
			_fail("收到意外 code.gen")
		else:
			var code := String(d.get("code", ""))
			_check(String(d.get("scene_id", "")) == String(pending_code["scene_id"])
					and code.contains("func build_scene"),
					"code.gen 应为 %s 且含 build_scene（%d 行）"
					% [pending_code["scene_id"], code.split("\n").size()])
			pending_code = {}
		return
	if t != "npc.reply" or step >= steps.size():
		return
	var s: Dictionary = steps[step]
	var reply := String(d.get("reply", ""))
	# 契约字段只对 text.in 的 pipeline 回复断言（session.start/scenario.select 是服务端手拼欢迎消息）
	if String(s.get("send", {}).get("type", "")) == "text.in":
		_check(d.has("emotion") and d.has("action_hint") and d.has("parse_ok"),
				"step%d 回复含契约字段（emotion/action_hint/parse_ok，G1）" % step)
	_check(String(s.get("reply_has", "")) == "" or reply.contains(s["reply_has"]),
			"step%d reply 应包含 '%s'，实际: %s" % [step, s.get("reply_has", ""), reply.left(80)])
	if s.has("npc_id"):
		_check(String(d.get("npc_id", "")) == s["npc_id"],
				"step%d npc_id 应为 %s，实际 %s" % [step, s["npc_id"], d.get("npc_id", "")])
	if s.has("scenarios"):
		var got: Array = d.get("scenarios", [])
		# 平台化断言：核心景点必须存在（允许新增景点，不写死总数）
		var missing := []
		for need in s["scenarios"]:
			if not got.has(need):
				missing.append(need)
		_check(missing.is_empty(),
				"step%d scenarios 应包含 %s，实际 %s" % [step, s["scenarios"], got])
	if s.has("quest"):
		var q: Dictionary = d.get("quest_update", {})
		var ok := true
		for k in s["quest"].keys():
			if String(q.get(k, "")) != String(s["quest"][k]):
				ok = false
		_check(ok, "step%d quest_update 应含 %s，实际 %s" % [step, s["quest"], q])
	_advance()


func _advance() -> void:
	pending_scene = steps[step].get("expect_scene", {})
	pending_code = steps[step].get("expect_code", {})
	step += 1
	if step >= steps.size():
		_finish()
	else:
		print("[godot-e2e] sent step%d: %s" % [step, steps[step]["send"]])
		peer.send_text(JSON.stringify(steps[step]["send"]))


func _same_str_array(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if String(a[i]) != String(b[i]):
			return false
	return true


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  ✓ " + msg)
	else:
		fail_count += 1
		print("  ✗ FAIL " + msg)


func _fail(msg: String) -> void:
	fail_count += 1
	print("  ✗ FAIL " + msg)


func _finish() -> void:
	if fail_count == 0:
		print("[godot-e2e] PASS: %d 步全部通过" % steps.size())
	else:
		print("[godot-e2e] FAIL: %d 处断言失败" % fail_count)
	quit(1 if fail_count > 0 else 0)
