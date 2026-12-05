"""全局配置：后端可插拔（mock / openai_compat / local）。

设计原则（架构文档 docs/architecture.md）：
- 本机开发（4G 显存）用 mock 模式跑通全流程；
- 云端 API 或目标机 Ollama 都走 openai_compat（同一接口，改 base_url 即可）；
- 移植到目标机后切 local 模式，代码无需改动。
"""
import json
import os
from dataclasses import dataclass, field
from typing import Optional

CONFIG_PATH = os.path.join(os.path.dirname(__file__), "config.json")


@dataclass
class LLMConfig:
    backend: str = "mock"            # mock | openai_compat
    base_url: str = ""               # 例如 https://dashscope.aliyuncs.com/compatible-mode/v1 或 http://localhost:11434/v1
    api_key: str = ""
    model: str = "qwen3-4b"
    temperature: float = 0.7


@dataclass
class ASRConfig:
    backend: str = "mock"            # mock（文本直通）| openai_compat（whisper 风格）| funasr_local（目标机）
    model_path: str = ""             # funasr_local 时使用
    language: str = "zh"


@dataclass
class TTSConfig:
    backend: str = "mock"            # mock（仅返回文本）| openai_compat | cosyvoice_local（目标机）
    base_url: str = ""
    api_key: str = ""
    voice: str = "terracotta_warrior"


@dataclass
class RAGConfig:
    backend: str = "none"            # none（不检索）| local（本机检索闭环）| ragflow（服务器 RAGFlow）
    base_url: str = ""               # ragflow 时：http://<server>:9380
    api_key: str = ""
    dataset_ids: list = field(default_factory=list)  # ragflow 知识库 ID（按 fact/legend/ops 分库）
    top_k: int = 3


@dataclass
class Config:
    host: str = "127.0.0.1"
    port: int = 8765
    scenario: str = "terracotta"     # terracotta | zhaozhou_bridge
    llm: LLMConfig = field(default_factory=LLMConfig)
    asr: ASRConfig = field(default_factory=ASRConfig)
    tts: TTSConfig = field(default_factory=TTSConfig)
    rag: RAGConfig = field(default_factory=RAGConfig)


def load_config() -> Config:
    cfg = Config()
    if os.path.exists(CONFIG_PATH):
        with open(CONFIG_PATH, "r", encoding="utf-8") as f:
            data = json.load(f)
        cfg.host = data.get("host", cfg.host)
        cfg.port = data.get("port", cfg.port)
        cfg.scenario = data.get("scenario", cfg.scenario)
        for section, cls in (("llm", LLMConfig), ("asr", ASRConfig), ("tts", TTSConfig),
                             ("rag", RAGConfig)):
            if section in data:
                d = data[section]
                # 环境变量可覆盖 api_key，避免密钥入库
                if "api_key" in d and os.environ.get("TG_API_KEY"):
                    d["api_key"] = os.environ["TG_API_KEY"]
                setattr(cfg, section, cls(**d))
    return cfg
