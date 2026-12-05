"""剧情引擎（平台版）：数据驱动的任务状态机 + NPC 大脑提示词构建。

所有剧情逻辑由场景包 pack.json 定义（states/transitions/directives），
本文件不含任何具体景点内容——新增景点不改此文件。
"""
from typing import Dict

from scenario_loader import load_scenario


class QuestDirector:
    def __init__(self, pack: Dict):
        self.pack = pack
        self.quest_id = pack["quest"]["quest_id"]
        self.state = pack["quest"]["initial_state"]
        self.visited_points: list = []   # NPC 记忆：游客去过哪些点位

    # ---------- 意图识别（M1 关键词版，由 pack.intents 驱动） ----------
    def detect_intent(self, text: str) -> str:
        best = "chat"
        for name, spec in self.pack["intents"].items():
            if any(k in text for k in spec["keywords"]):
                best = name
                break
        return best

    # ---------- 状态推进（由 pack.quest.transitions 驱动） ----------
    def advance(self, intent: str) -> Dict:
        transitions = self.pack["quest"]["transitions"]
        if intent == "chat" or intent not in transitions:
            return {}
        t = transitions[intent]
        self.state = t["to"]
        upd = dict(t["update"])
        if "switch_quest" in t:
            upd["quest_id"] = t["switch_quest"]
            self.visited_points.append(t["switch_quest"])
        else:
            upd["quest_id"] = self.quest_id
        return upd

    def dialogue_directive(self) -> str:
        return self.pack["quest"]["dialogue_directives"].get(self.state, "")


def build_system_prompt(pack: Dict, director: QuestDirector) -> str:
    npc = pack["npc"]
    k = pack["knowledge"]
    facts = "；".join(k["fact"])
    legends = "；".join(k["legend"])
    forbidden = "；".join(k["forbidden"])
    return (
        f"你是{npc['name']}，{npc['identity']}。{npc['personality']}。\n"
        f"称呼游客为'{npc['address_guest']}'。语气：{npc['speech_style']}。回复不超过 4 句。\n"
        f"你的目标：{npc.get('goal', '')}\n"
        f"当前剧情指令：{director.dialogue_directive()}\n"
        f"【史实知识，可自由使用】{facts}\n"
        f"【传说内容，引用时必须说明'这是传说'】{legends}\n"
        f"【禁止】{forbidden}\n"
        f"游客已访问点位：{'、'.join(director.visited_points) or '无'}"
    )
