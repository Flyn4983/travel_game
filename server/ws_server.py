"""WebSocket 服务：实现 docs/architecture.md 定义的通信协议。

消息类型（JSON，文本通道）：
  client → server: session.start / text.in（M1 文本模式）/ audio.in（二进制，后续）
  server → client: npc.reply / quest.update / error
音频通道：audio.out 二进制帧（首帧带 meta 前缀），M1 mock 模式不发送。
"""
import asyncio
import json

import websockets

from config import Config, load_config
from backends.llm import create_llm
from backends.voice import create_asr, create_tts
from pipeline import SessionPipeline


def build_pipeline(cfg: Config) -> SessionPipeline:
    npc_id = "terracotta_archer" if cfg.scenario == "terracotta" else "zhaozhou_li_chun"
    return SessionPipeline(npc_id, create_llm(cfg.llm), create_tts(cfg.tts))


async def handler(ws, path=None):  # path 参数兼容 websockets 新旧版本
    cfg = load_config()
    pipeline = None
    try:
        async for raw in ws:
            if isinstance(raw, bytes):
                # 音频输入：mock ASR 下仅用于联调文本直通
                text = create_asr(cfg.asr).transcribe(raw)
            else:
                msg = json.loads(raw)
                mtype = msg.get("type")
                if mtype == "session.start":
                    pipeline = build_pipeline(cfg)
                    await ws.send(json.dumps({
                        "type": "npc.reply", "npc_id": msg.get("npc_id", pipeline.npc_id),
                        "reply": "（会话已建立，向兵马俑阿荆说话吧）",
                        "quest_update": {"quest_id": "terracotta_intro", "state": "greeting"},
                    }, ensure_ascii=False))
                    continue
                elif mtype == "text.in":
                    text = msg.get("text", "")
                else:
                    continue

            if not text or pipeline is None:
                continue

            result = pipeline.handle_text(text)
            payload = {k: v for k, v in result.items() if k != "audio"}
            await ws.send(json.dumps({"type": "npc.reply", **payload}, ensure_ascii=False))
            if result.get("quest_update"):
                await ws.send(json.dumps({"type": "quest.update", **result["quest_update"]},
                                         ensure_ascii=False))
            if result.get("audio"):
                await ws.send(b"AUDIO" + result["audio"])  # 简易二进制帧，M2 规范化
    except websockets.ConnectionClosed:
        pass
    except Exception as e:  # 单会话异常不影响服务
        try:
            await ws.send(json.dumps({"type": "error", "message": str(e)}, ensure_ascii=False))
        except Exception:
            pass


async def run_server():
    cfg = load_config()
    async with websockets.serve(handler, cfg.host, cfg.port):
        print(f"[travel_game server] scenario={cfg.scenario} llm={cfg.llm.backend} "
              f"asr={cfg.asr.backend} tts={cfg.tts.backend} ws://{cfg.host}:{cfg.port}")
        await asyncio.Future()  # 永久运行


def main():
    asyncio.run(run_server())


if __name__ == "__main__":
    main()
