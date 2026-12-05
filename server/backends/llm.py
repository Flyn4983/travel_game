"""LLM 后端（平台版）：mock（离线规则，由场景包驱动）与 openai_compat。"""
import json
from typing import List, Dict

import httpx

from config import LLMConfig
from llm_contract import guess_action, guess_emotion


class LLMBackend:
    def chat(self, messages: List[Dict[str, str]]) -> str:
        raise NotImplementedError


class MockLLM(LLMBackend):
    """无网络/无 GPU 时的场景包规则应答，用于本机闭环联调；
    接入真实 LLM（云端 API 或本地部署，见 docs/deploy/local-llm.md）后作为知识域外的兜底。
    按 llm_contract 协议输出结构化 JSON，使下游解析器被真实测试。"""

    FALLBACK = ("（mock 模式）请在 config.json 将 llm.backend 改为 openai_compat "
                "并填入 base_url（云端 API 或本地 Ollama/vLLM 均可）获得真实生成式对话。")

    def __init__(self, rules: List[Dict], npc_address: str = "老兄"):
        self.rules = rules
        self.npc_address = npc_address

    def chat(self, messages: List[Dict[str, str]]) -> str:
        last = messages[-1]["content"] if messages else ""
        for rule in self.rules:
            if any(k in last for k in rule["keywords"]):
                payload = self._payload(rule["reply"], rule)
                break
        else:
            payload = self._payload(
                f"{self.FALLBACK}（未命中关键词，{self.npc_address}请换个说法）", {})
        return json.dumps(payload, ensure_ascii=False)

    def _payload(self, reply: str, rule: Dict) -> Dict:
        return {"reply": reply,
                # 规则可显式指定 emotion/action_hint，未指定时按词表猜测
                "emotion": rule.get("emotion", guess_emotion(reply)),
                "action_hint": rule.get("action_hint", guess_action(reply)),
                "scene_recipe": None}


class OpenAICompatLLM(LLMBackend):
    """兼容 OpenAI Chat Completions 的云端 API / 本地 Ollama / vLLM。"""

    def __init__(self, cfg: LLMConfig):
        self.cfg = cfg

    def chat(self, messages: List[Dict[str, str]]) -> str:
        resp = httpx.post(
            self.cfg.base_url.rstrip("/") + "/chat/completions",
            headers={"Authorization": f"Bearer {self.cfg.api_key}"} if self.cfg.api_key else {},
            json={
                "model": self.cfg.model,
                "messages": messages,
                "temperature": self.cfg.temperature,
            },
            timeout=60.0,
        )
        resp.raise_for_status()
        data = resp.json()
        content = data["choices"][0]["message"]["content"]
        # 部分推理模型返回 <think>...</think>，剥离
        if "<think>" in content and "</think>" in content:
            content = content.split("</think>", 1)[1]
        return content.strip()


def create_llm(cfg: LLMConfig, mock_rules: List[Dict] = None, npc_address: str = "老兄") -> LLMBackend:
    if cfg.backend == "mock":
        return MockLLM(mock_rules or [], npc_address)
    if cfg.backend == "openai_compat":
        return OpenAICompatLLM(cfg)
    raise ValueError(f"未知 LLM 后端: {cfg.backend}")
