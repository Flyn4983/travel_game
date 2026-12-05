"""剧情引擎 Director v0：任务状态机 + NPC 大脑。

M1 策略（路线图 M3 再深化）：
- 主线任务用显式状态机控制（greeting → explain → invite → exploring → end）；
- 对话文本由 LLM 生成（人设 + 知识库 RAG 注入 system prompt）；
- 意图识别 M1 用关键词，M2 换 LLM JSON 分类。
"""
from typing import Dict, List

from backends.llm import LLMBackend
from npc.persona_terracotta import PERSONA, KNOWLEDGE, QUEST_HOOKS


class QuestDirector:
    STATES = ["greeting", "explaining", "inviting", "exploring", "farewell"]

    def __init__(self, npc_id: str):
        self.npc_id = npc_id
        self.state = "greeting"
        self.visited_points: List[str] = []   # NPC 记忆：游客去过哪些点位

    # ---------- 意图识别（M1 关键词版） ----------
    def detect_intent(self, text: str) -> str:
        t = text.lower()
        if any(k in text for k in ["制作", "怎么被做", "工艺", "颜色", "彩绘", "头盔"]):
            return "ask_craft"
        if any(k in text for k in ["探险", "地宫", "一起去", "带我", "走吧", "好啊", "走起", "乐意"]):
            return "accept_invite"
        if any(k in text for k in ["不去", "算了", "没兴趣"]):
            return "decline_invite"
        if any(k in text for k in ["再见", "拜拜", "走了"]):
            return "farewell"
        return "chat"

    # ---------- 状态推进 ----------
    def advance(self, intent: str) -> Dict:
        """返回 {quest_update} 字段；纯 chat 意图不改变状态。"""
        upd: Dict = {}
        if intent == "ask_craft":
            self.state = "explaining"
            upd = {"quest_id": "terracotta_intro", "state": "explaining",
                   "next_hint": "听完讲解后，可以直接问：带我去地宫探险吧！"}
        elif intent == "accept_invite":
            if self.state in ("explaining", "greeting", "inviting"):
                self.state = "exploring"
                upd = {"quest_id": "dungeon_exploration", "state": "started",
                       "next_hint": "跟随 NPC 进入地宫剧情（M2 接入场景转场）"}
                self.visited_points.append("dungeon_entrance")
        elif intent == "decline_invite":
            self.state = "explaining"
            upd = {"quest_id": "terracotta_intro", "state": "explaining",
                   "next_hint": "可以继续提问，或改变主意接受邀请"}
        elif intent == "farewell":
            self.state = "farewell"
            upd = {"quest_id": "terracotta_intro", "state": "finished", "next_hint": ""}
        return upd

    def dialogue_directive(self) -> str:
        """根据当前状态给 LLM 的剧情指令。"""
        if self.state == "greeting":
            return "主动自我介绍，抛出'你知道我们是怎么被做出来的吗'的钩子。"
        if self.state == "explaining":
            return "回答讲解问题，结尾自然引导：想知道真正的秦始皇在哪里吗？"
        if self.state == "inviting":
            return f"发出探险邀请：'{QUEST_HOOKS['invite']}'"
        if self.state == "exploring":
            return "以探险同行者口吻描述地宫见闻（基于传说知识，明确说'这是传说'）。"
        return "与游客道别。"


def build_system_prompt(npc_id: str, director: QuestDirector) -> str:
    k = KNOWLEDGE
    facts = "；".join(k["fact"])
    legends = "；".join(k["legend"])
    forbidden = "；".join(k["forbidden"])
    p = PERSONA
    return (
        f"你是{p['name']}，{p['identity']}。{p['personality']}。\n"
        f"称呼游客为'老兄'。语气：{p['speech_style']}。回复不超过 4 句。\n"
        f"当前剧情指令：{director.dialogue_directive()}\n"
        f"【史实知识，可自由使用】{facts}\n"
        f"【传说内容，引用时必须说明'这是传说'】{legends}\n"
        f"【禁止】{forbidden}\n"
        f"游客已访问点位：{'、'.join(director.visited_points) or '无'}"
    )
