"""LLM 后端：mock（离线规则）与 openai_compat（云端 API / Ollama 通用）。"""
import json
from typing import List, Dict, Optional

import httpx

from config import LLMConfig


class LLMBackend:
    def chat(self, messages: List[Dict[str, str]]) -> str:
        raise NotImplementedError


class MockLLM(LLMBackend):
    """无网络/无 GPU 时的规则应答，用于本机闭环联调。

    回复内容基于兵马俑人设的关键词匹配，保证演示可跑通；
    接入真实 LLM 后此内容作为兜底。
    """

    RULES = [
        (["制作", "怎么被做", "做出来", "工艺"],
         "将军大人说，我们每个俑都是照着真人捏出来的：先塑出躯干，再盘泥条做手臂，"
         "头上贴发髻，身上刻铠甲，最后一笔一笔描上彩绘。窑火烧成后，再写上工匠的名字——"
         "物勒工名，质量不好是要治罪的。你猜我们为什么都没有头盔？"),
        (["颜色", "彩绘", "为什么是灰"],
         "老兄，我年轻时可不是这副灰头土脸的样子！我穿过朱红色的战袍、绿色的甲带，"
         "脸上还是粉扑扑的。只是埋了两千多年，一出土颜色就飞快褪掉了。"),
        (["探险", "地宫", "秦始皇", "一起", "带我"],
         "好胆量！老兄，想知道真正的秦始皇在哪里吗？快跟我一起来！"
         "水银为江河，人鱼膏为烛，地宫的门就在前面……"),
        (["你是谁", "介绍", "名字"],
         "我是大秦锐士，一号坑前排的弓弩手，在这站了两千多年。"
         "别的先不提，你可知道我们是怎么被造出来的？"),
        (["头盔", "为什么没有"],
         "问得好！军中传言：军功靠奋勇，戴盔显得怯战。其实也为了轻便——"
         "我们弩兵要拉弓搭箭，头上只需挽个发髻。"),
    ]

    def chat(self, messages: List[Dict[str, str]]) -> str:
        last = messages[-1]["content"] if messages else ""
        for keywords, reply in self.RULES:
            if any(k in last for k in keywords):
                return reply
        return "（dummy 模式） travelers 请在 config.json 中将 llm.backend 改为 openai_compat 并填入 base_url，" \
               "即可获得真实生成式对话。你也可以问我：你是谁？你们怎么被制作出来的？带我去地宫探险吧！"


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


def create_llm(cfg: LLMConfig) -> LLMBackend:
    if cfg.backend == "mock":
        return MockLLM()
    if cfg.backend == "openai_compat":
        return OpenAICompatLLM(cfg)
    raise ValueError(f"未知 LLM 后端: {cfg.backend}")
