"""场景包加载器：平台化核心——景点内容与运行时解耦。

新增景点 = 在 scenarios/ 下新建 <id>/pack.json，运行时零改动。
字段结构见 scenarios/terracotta/pack.json（范例与事实标准）。
"""
import json
import os
from typing import Dict, List

SCENARIOS_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "scenarios")


def list_scenarios() -> List[str]:
    return sorted(d for d in os.listdir(SCENARIOS_DIR)
                  if os.path.exists(os.path.join(SCENARIOS_DIR, d, "pack.json")))


def load_scenario(scenario_id: str) -> Dict:
    path = os.path.join(SCENARIOS_DIR, scenario_id, "pack.json")
    if not os.path.exists(path):
        raise FileNotFoundError(f"场景包不存在: {path}（可用场景: {list_scenarios()}）")
    with open(path, "r", encoding="utf-8") as f:
        pack = json.load(f)
    _validate(pack, path)
    return pack


REQUIRED_KEYS = ["scenario_id", "npc", "knowledge", "intents", "quest", "mock_replies"]
REQUIRED_NPC = ["npc_id", "name", "identity", "personality", "speech_style", "address_guest"]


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
