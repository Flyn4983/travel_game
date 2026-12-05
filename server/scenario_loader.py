"""场景包加载器：平台化核心——景点内容与运行时解耦。

新增景点 = 在 scenarios/ 下新建 <id>/pack.json（可选用 persona.json/lorebook.json 扩展，
见 docs/新景点接入SOP.md），运行时零改动。
pack.json 为必需核心；persona.json 对齐 SillyTavern Character Card V3；lorebook.json
知识条目分层（fact 史实/legend 传说/ops 运营）带审核状态（P1 平台化规范 v2）。
"""
import json
import os
from typing import Dict, List

SCENARIOS_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "scenarios")


def list_scenarios() -> List[str]:
    return sorted(d for d in os.listdir(SCENARIOS_DIR)
                  if not d.startswith("_")
                  and os.path.exists(os.path.join(SCENARIOS_DIR, d, "pack.json")))


def load_scenario(scenario_id: str) -> Dict:
    path = os.path.join(SCENARIOS_DIR, scenario_id, "pack.json")
    if not os.path.exists(path):
        raise FileNotFoundError(f"场景包不存在: {path}（可用场景: {list_scenarios()}）")
    with open(path, "r", encoding="utf-8") as f:
        pack = json.load(f)
    _validate(pack, path)
    # 规范 v2 扩展文件（可选，向后兼容：只有 pack.json 也能跑）
    ppath = os.path.join(SCENARIOS_DIR, scenario_id, "persona.json")
    if os.path.exists(ppath):
        with open(ppath, "r", encoding="utf-8") as f:
            pack["_persona"] = json.load(f)
        _validate_persona(pack["_persona"], ppath)
    lpath = os.path.join(SCENARIOS_DIR, scenario_id, "lorebook.json")
    if os.path.exists(lpath):
        with open(lpath, "r", encoding="utf-8") as f:
            pack["_lorebook"] = json.load(f)
        _validate_lorebook(pack["_lorebook"], lpath)
    return pack


REQUIRED_KEYS = ["scenario_id", "npc", "knowledge", "intents", "quest", "mock_replies"]
REQUIRED_NPC = ["npc_id", "name", "identity", "personality", "speech_style", "address_guest"]
LAYER_ENUM = {"fact", "legend", "ops"}
STATUS_ENUM = {"draft", "approved"}


def _validate(pack: Dict, path: str) -> None:
    missing = [k for k in REQUIRED_KEYS if k not in pack]
    if missing:
        raise ValueError(f"{path} 缺少必需字段: {missing}")
    missing_npc = [k for k in REQUIRED_NPC if k not in pack["npc"]]
    if missing_npc:
        raise ValueError(f"{path} npc 缺少必需字段: {missing_npc}")
    for section in ("fact", "legend", "forbidden"):
        if section not in pack["knowledge"]:
            raise ValueError(f"{path} knowledge 缺少 {section}")
    for name, spec in pack["intents"].items():
        if "keywords" not in spec:
            raise ValueError(f"{path} intents.{name} 缺少 keywords")


def _validate_persona(p: Dict, path: str) -> None:
    """Character Card V3 结构校验：spec + data 必需字段。"""
    if p.get("spec") != "chara_card_v3":
        raise ValueError(f"{path} spec 必须为 chara_card_v3（实际: {p.get('spec')}）")
    data = p.get("data") or {}
    missing = [k for k in ("name", "description", "personality", "first_mes") if not data.get(k)]
    if missing:
        raise ValueError(f"{path} persona.data 缺少必需字段: {missing}")


def _validate_lorebook(lb: Dict, path: str) -> None:
    """lorebook 校验：layer 三层枚举 + 审核状态（approved 必须有 reviewer）。"""
    entries = lb.get("entries")
    if not isinstance(entries, list):
        raise ValueError(f"{path} 缺少 entries 列表")
    for i, e in enumerate(entries):
        if e.get("layer") not in LAYER_ENUM:
            raise ValueError(f"{path} entries[{i}].layer 必须为 {sorted(LAYER_ENUM)}")
        if e.get("status") not in STATUS_ENUM:
            raise ValueError(f"{path} entries[{i}].status 必须为 {sorted(STATUS_ENUM)}")
        if not e.get("content") or not e.get("id"):
            raise ValueError(f"{path} entries[{i}] 缺少 id/content")
        if e["status"] == "approved" and not e.get("reviewer"):
            raise ValueError(f"{path} entries[{i}] status=approved 但缺 reviewer（审核闸门）")
