"""会话管线（平台版）：ASR → Director(数据驱动状态机+LLM) → TTS。

LLM 输出走 llm_contract 结构化契约（reply/emotion/action_hint/scene_recipe），
无论后端是云端 API 还是本地部署大模型（Ollama/vLLM），下游行为一致。
检索（M1.5 RAG）可插拔：none/local/ragflow，命中知识注入 system prompt 并随
npc.reply 下发 sources（客户端可展示引用来源）。
"""
from typing import Dict, List, Optional

from backends.llm import LLMBackend
from backends.voice import TTSBackend
from code_safety import validate_generated_code
from director.quest import QuestDirector, build_system_prompt
from llm_contract import build_output_contract_prompt, parse_llm_output
from rag_client import BaseRetriever, NoneRetriever


class SessionPipeline:
    def __init__(self, pack: Dict, llm: LLMBackend, tts: TTSBackend,
                 retriever: Optional[BaseRetriever] = None):
        self.pack = pack
        self.npc_id = pack["npc"]["npc_id"]
        self.llm = llm
        self.tts = tts
        self.retriever = retriever or NoneRetriever()
        self.director = QuestDirector(pack)
        self.history: List[Dict[str, str]] = []

    def handle_text(self, user_text: str) -> Dict:
        intent = self.director.detect_intent(user_text)
        quest_update = self.director.advance(intent)

        self.history.append({"role": "user", "content": user_text})
        hits = self._retrieve(user_text)
        rag_block = ""
        sources = []
        if hits:
            lines = [f"- [{h['layer']}|来源:{h['source']}] {h['text']}" for h in hits]
            rag_block = ("\n\n[知识库检索结果（回答可引用，涉及史实须与来源一致，"
                         "禁止编造知识库外数字/年份/人名）]\n" + "\n".join(lines))
            sources = [{"title": h["title"], "layer": h["layer"],
                        "source": h["source"]} for h in hits]
        messages = [
            {"role": "system",
             "content": build_system_prompt(self.pack, self.director)
                        + "\n" + build_output_contract_prompt() + rag_block},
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
            "generated_code": self._match_generated_code(user_text),  # code.gen（G2）
            "parse_ok": parsed["parse_ok"],
            "quest_update": quest_update,
            "sources": sources,  # 本轮检索命中的知识来源（RAG 引用追溯）
            "audio": audio,  # None = mock 模式
        }

    def _retrieve(self, user_text: str) -> List[Dict]:
        """检索失败不影响应答（降级为纯 LLM）。"""
        try:
            return self.retriever.search(user_text)
        except Exception as e:
            print(f"[pipeline] 检索失败，降级为无检索应答: {e}")
            return []

    def _match_generated_code(self, user_text: str) -> Dict:
        """pack code_gen 触发器（G2.1）：命中即取模板代码，过安全校验器后返回下发结构。
        LLM 接通后此处替换为模型直出代码，校验器不变。"""
        for trig in self.pack.get("code_gen", []):
            if any(k in user_text for k in trig["keywords"]):
                code = trig["code"]
                v = validate_generated_code(code)
                if not v["ok"]:
                    print(f"[pipeline] code_gen 校验拒绝（{trig.get('scene_id')}）: {v['reason']}")
                    return None
                return {"scene_id": trig.get("scene_id", "generated"), "code": code}
        return None

