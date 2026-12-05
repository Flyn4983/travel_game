"""会话管线（平台版）：ASR → Director(数据驱动状态机+LLM) → TTS。

LLM 输出走 llm_contract 结构化契约（reply/emotion/action_hint/scene_recipe），
无论后端是云端 API 还是本地部署大模型（Ollama/vLLM），下游行为一致。
"""
from typing import Dict, List

from backends.llm import LLMBackend
from backends.voice import TTSBackend
from director.quest import QuestDirector, build_system_prompt
from llm_contract import build_output_contract_prompt, parse_llm_output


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
            {"role": "system",
             "content": build_system_prompt(self.pack, self.director)
                        + "\n" + build_output_contract_prompt()},
            *self.history[-12:],  # 简单滑动窗口记忆
        ]
        parsed = parse_llm_output(self.llm.chat(messages))
        reply_text = parsed["reply"]
        self.history.append({"role": "assistant", "content": reply_text})

        audio = self.tts.synthesize(reply_text)
        return {
            "npc_id": self.npc_id,
            "intent": intent,
            "reply": reply_text,
            "emotion": parsed["emotion"],
            "action_hint": parsed["action_hint"],
            "scene_recipe": parsed["scene_recipe"],  # LLM 直出生成式场景配方（可为 None）
            "parse_ok": parsed["parse_ok"],
            "quest_update": quest_update,
            "audio": audio,  # None = mock 模式
        }

