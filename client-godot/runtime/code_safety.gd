class_name GeneratedCodeSafety
## AI 生成代码客户端安全校验（G2.4 防御纵深第二道，与 server/code_safety.py 镜像）。
## 原则：生成代码只允许"纯几何+材质"API，禁止 IO/系统/网络/脚本再入。

const MAX_LINES := 150
const MAX_CHARS := 20000
const REQUIRED := ["extends Node3D", "func build_scene"]

static var _deny: Array[RegEx] = []

const DENY_PATTERNS := [
    "\\bFileAccess\\b", "\\bDirAccess\\b", "\\bOS\\b", "\\bEngine\\b",
    "\\bProjectSettings\\b", "\\bClassDB\\b", "\\bMarshalls\\b",
    "\\bResourceLoader\\b", "\\bResourceSaver\\b", "\\bResourceImporter\\b",
    "\\bload\\s*\\(", "\\bpreload\\s*\\(", "\\bGDScript\\b", "\\bScript\\b",
    "\\bJSON\\b", "\\bXML\\b", "\\bConfigFile\\b",
    "\\bHTTP", "\\bStreamPeer\\b", "\\bPacketPeer\\b", "\\bWebSocket",
    "\\bThread\\b", "\\bMutex\\b", "\\bSemaphore\\b", "\\bTimer\\b",
    "__", "\\bcallv?\\(", "\\bexec\\b", "\\beval\\b",
    "\\bget_tree\\b", "\\bget_node\\b", "\\bPackedScene\\b", "\\bNode\\b",
]


static func validate(code: String) -> Dictionary:
	if code.strip_edges() == "":
		return {"ok": false, "reason": "空代码"}
	if code.length() > MAX_CHARS:
		return {"ok": false, "reason": "超过字符上限 %d" % MAX_CHARS}
	var lines := code.strip_edges().split("\n")
	if lines.size() > MAX_LINES:
		return {"ok": false, "reason": "超过行数上限 %d（实际 %d）" % [MAX_LINES, lines.size()]}
	for req in REQUIRED:
		if not code.contains(req):
			return {"ok": false, "reason": "缺少必需片段: " + req}
	if _deny.is_empty():
		for pat in DENY_PATTERNS:
			_deny.append(RegEx.create_from_string(pat))
	for re in _deny:
		var m := re.search(code)
		if m != null:
			return {"ok": false, "reason": "命中黑名单 %s（位置: %s）" % [re.get_pattern(), m.get_string()]}
	return {"ok": true, "reason": ""}
