"""AI 生成代码安全校验器（G2.4，防御纵深第一道）。

LLM（本地/云端）或规则生成的 GDScript 必须通过本校验器才会下发客户端；
客户端另有镜像校验（runtime/code_safety.gd），双重防线。
原则：生成的场景构建代码只允许"纯几何+材质"API，禁止一切 IO/系统/网络/脚本再入。
"""
import re
from typing import Dict, List

MAX_LINES = 150
MAX_CHARS = 20000

# 黑名单：文件/系统/引擎内部/网络/脚本再入/序列化/并发
DENY_PATTERNS: List[str] = [
    r"\bFileAccess\b", r"\bDirAccess\b", r"\bOS\b", r"\bEngine\b",
    r"\bProjectSettings\b", r"\bClassDB\b", r"\bMarshalls\b",
    r"\bResourceLoader\b", r"\bResourceSaver\b", r"\bResourceImporter\b",
    r"\bload\s*\(", r"\bpreload\s*\(", r"\bGDScript\b", r"\bScript\b",
    r"\bJSON\b", r"\bXML\b", r"\bConfigFile\b",
    r"\bHTTP", r"\bStreamPeer\b", r"\bPacketPeer\b", r"\bWebSocket",
    r"\bThread\b", r"\bMutex\b", r"\bSemaphore\b", r"\bTimer\b",
    r"__", r"\bcallv?\(", r"\bexec\b", r"\beval\b",
    r"\bget_tree\b", r"\bget_node\b", r"\bPackedScene\b", r"\bNode\b",
]
REQUIRED = ["extends Node3D", "func build_scene"]


def validate_generated_code(code: str) -> Dict:
    """返回 {"ok": bool, "reason": str}。"""
    if not code or not code.strip():
        return {"ok": False, "reason": "空代码"}
    if len(code) > MAX_CHARS:
        return {"ok": False, "reason": f"超过字符上限 {MAX_CHARS}"}
    lines = code.strip().splitlines()
    if len(lines) > MAX_LINES:
        return {"ok": False, "reason": f"超过行数上限 {MAX_LINES}（实际 {len(lines)}）"}
    for req in REQUIRED:
        if req not in code:
            return {"ok": False, "reason": f"缺少必需片段: {req}"}
    for pat in DENY_PATTERNS:
        m = re.search(pat, code)
        if m:
            return {"ok": False, "reason": f"命中黑名单 {pat!r}（位置: {m.group(0)}）"}
    return {"ok": True, "reason": ""}
