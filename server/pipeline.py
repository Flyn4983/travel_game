"""会话管线（平台版）：ASR → Director(数据驱动状态机+LLM) → TTS。"""
from typing import Dict, List

from backends.llm import LLMBackend
from backends.voice import TTSBackend
from director.quest import QuestDirector, build_system_prompt


class SessionPipeline:
    def __init__(self, pack: Dict, llm: LLMBackend, tts: TTSBackend):
        self.pack = pack
        self.npc_id = pack["npc"]["npc_id"]
        self.llm = llm
        self.tts = tts
        self.director = QuestDirector(pack)
        self.history: List[Dict[str, str]] = []

    def handle_text(self, user_text: str) -> Dict:
        intent = self.director.detect_intent(user_text)
        quest_update = self.director.advance(intent)

        self.history.append({"role": "user", "content": user_text})
        messages = [
            {"role": "system", "content": build_system_prompt(self.pack, self.director)},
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


EMOTION_WORDS = {
    "excited": ["哈", "好胆量", "快跟我", "痛快", "来得正好", "眼睛就发亮"],
    "sad": ["唉", "可惜", "褪掉"],
}
ACTION_WORDS = {
    "lead_walk": ["跟我一起来", "跟我来"],
    "judge_pose": ["评评理", "断个公道"],
    "point_pose": ["你瞧", "你摸摸", "你看"],
}


def _match(words_map: Dict[str, List[str]], text: str, default: str) -> str:
    for name, words in words_map.items():
        if any(w in text for w in words):
            return name
    return default


def _guess_emotion(text: str) -> str:
    return _match(EMOTION_WORDS, text, "neutral")


def _guess_action(intent: str, text: str) -> str:
    hint = _match(ACTION_WORDS, text, "")
    return hint or "idle_talk"
