"""会话管线：ASR → Director(状态机+LLM) → TTS。

M1 为串行版本（延迟基准在 M2 上流式化时测量）。
"""
from typing import Dict, List

from backends.llm import LLMBackend
from backends.voice import TTSBackend
from director.quest import QuestDirector, build_system_prompt


class SessionPipeline:
    def __init__(self, npc_id: str, llm: LLMBackend, tts: TTSBackend):
        self.npc_id = npc_id
        self.llm = llm
        self.tts = tts
        self.director = QuestDirector(npc_id)
        self.history: List[Dict[str, str]] = []

    def handle_text(self, user_text: str) -> Dict:
        """处理一条游客输入，返回完整回复载荷。"""
        intent = self.director.detect_intent(user_text)
        quest_update = self.director.advance(intent)

        self.history.append({"role": "user", "content": user_text})
        messages = [
            {"role": "system", "content": build_system_prompt(self.npc_id, self.director)},
            *self.history[-12:],  # 简单滑动窗口记忆
        ]
        reply_text = self.llm.chat(messages)
        self.history.append({"role": "assistant", "content": reply_text})

        audio = self.tts.synthesize(reply_text)
        return {
            "npc_id": self.npc_id,
            "intent": intent,
            "reply": reply_text,
            "emotion": _guess_emotion(reply_text),
            "action_hint": _guess_action(intent, reply_text),
            "quest_update": quest_update,
            "audio": audio,  # None = mock 模式
        }


def _guess_emotion(text: str) -> str:
    if any(w in text for w in ["哈", "好胆量", "快跟我", "痛快"]):
        return "excited"
    if any(w in text for w in ["唉", "可惜", "褪掉"]):
        return "sad"
    return "neutral"


def _guess_action(intent: str, text: str) -> str:
    if intent == "accept_invite" or "跟我一起来" in text:
        return "lead_walk"
    if "弓" in text or "弩" in text:
        return "bow_shooting_pose"
    return "idle_talk"
