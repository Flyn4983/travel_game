"""ASR / TTS 后端占位实现。

M1 阶段：mock 直通（文本模式）保证闭环；目标机上启用 funasr_local / cosyvoice_local。
openai_compat 走兼容端点（如 DashScope Paraformer / 各云 TTS），移植时配置即可。
"""
import json
from typing import Optional

import httpx

from config import ASRConfig, TTSConfig


class ASRBackend:
    def transcribe(self, audio_bytes: bytes) -> str:
        raise NotImplementedError


class MockASR(ASRBackend):
    """文本直通：客户端直接发 asr.result（适合开发联调）。"""

    def transcribe(self, audio_bytes: bytes) -> str:
        try:
            return json.loads(audio_bytes.decode("utf-8")).get("text", "")
        except Exception:
            return ""


class FunASRLocal(ASRBackend):
    """目标机启用：SenseVoice-small，CPU 也可跑。延迟安装，避免本机依赖膨胀。"""

    def __init__(self, cfg: ASRConfig):
        from funasr import AutoModel  # noqa: F401 延迟导入
        self.model = AutoModel(model="iic/SenseVoiceSmall", device="cpu")

    def transcribe(self, audio_bytes: bytes) -> str:
        import numpy as np
        audio = np.frombuffer(audio_bytes, dtype=np.int16).astype(np.float32) / 32768.0
        res = self.model.generate(input=audio, language="zh", use_itn=True)
        return res[0]["text"] if res else ""


def create_asr(cfg: ASRConfig) -> ASRBackend:
    if cfg.backend == "mock":
        return MockASR()
    if cfg.backend == "funasr_local":
        return FunASRLocal(cfg)
    raise ValueError(f"未知 ASR 后端: {cfg.backend}")


class TTSBackend:
    def synthesize(self, text: str) -> Optional[bytes]:
        """返回音频字节；None 表示 mock 模式（仅文本）。"""
        raise NotImplementedError


class MockTTS(TTSBackend):
    def synthesize(self, text: str) -> Optional[bytes]:
        return None


class OpenAICompatTTS(TTSBackend):
    """兼容 /audio/speech 端点的云 TTS；目标机也可指向本地部署的 CosyVoice API。"""

    def __init__(self, cfg: TTSConfig):
        self.cfg = cfg

    def synthesize(self, text: str) -> Optional[bytes]:
        resp = httpx.post(
            self.cfg.base_url.rstrip("/") + "/audio/speech",
            headers={"Authorization": f"Bearer {self.cfg.api_key}"} if self.cfg.api_key else {},
            json={"model": "tts", "input": text, "voice": self.cfg.voice},
            timeout=60.0,
        )
        resp.raise_for_status()
        return resp.content


class CosyVoiceLocal(TTSBackend):
    """目标机启用：本地 CosyVoice2 服务（HTTP），流式接口在 M2 细化。"""

    def __init__(self, cfg: TTSConfig):
        self.base_url = cfg.base_url
        self.voice = cfg.voice

    def synthesize(self, text: str) -> Optional[bytes]:
        resp = httpx.post(
            self.base_url.rstrip("/") + "/tts",
            json={"text": text, "voice": self.voice},
            timeout=120.0,
        )
        resp.raise_for_status()
        return resp.content


def create_tts(cfg: TTSConfig) -> TTSBackend:
    if cfg.backend == "mock":
        return MockTTS()
    if cfg.backend == "openai_compat":
        return OpenAICompatTTS(cfg)
    if cfg.backend == "cosyvoice_local":
        return CosyVoiceLocal(cfg)
    raise ValueError(f"未知 TTS 后端: {cfg.backend}")
