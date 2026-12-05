"""WebSocket 服务（平台版）：场景包驱动，实现 docs/architecture.md 协议。

消息类型（JSON，文本通道）：
  client → server: session.start / scenario.select / text.in / audio.in（二进制）
  server → client: npc.reply / quest.update / error
"""
import asyncio
import json

import websockets

from config import Config, load_config
from backends.llm import create_llm
from backends.voice import create_asr, create_tts
from pipeline import SessionPipeline
from rag_client import create_rag
from scenario_loader import load_scenario, list_scenarios


def build_pipeline(cfg: Config, scenario_id: str) -> SessionPipeline:
    pack = load_scenario(scenario_id)
    npc = pack["npc"]
    llm = create_llm(cfg.llm, pack["mock_replies"], npc["address_guest"])
    return SessionPipeline(pack, llm, create_tts(cfg.tts),
                           retriever=create_rag(cfg.rag, scenario_id))


async def handler(ws, path=None):  # path 参数兼容 websockets 新旧版本
    cfg = load_config()
    pipeline = build_pipeline(cfg, cfg.scenario)
    try:
        async for raw in ws:
            if isinstance(raw, bytes):
                text = create_asr(cfg.asr).transcribe(raw)
            else:
                msg = json.loads(raw)
                mtype = msg.get("type")
                if mtype == "session.start":
                    await ws.send(json.dumps({
                        "type": "npc.reply", "npc_id": pipeline.npc_id,
                        "scenario": cfg.scenario, "display_name": pack_display(cfg.scenario),
                        "scenarios": list_scenarios(),  # 客户端据此动态生成场景列表
                        "scenario_catalog": [  # id→display_name 目录（主菜单按钮文案）
                            {"id": s, "name": pack_display(s)} for s in list_scenarios()],
                        "reply": f"（会话已建立：{pack_display(cfg.scenario)}，开始对话吧）",
                        "quest_update": {"quest_id": pipeline.director.quest_id,
                                         "state": pipeline.director.state},
                    }, ensure_ascii=False))
                    continue
                elif mtype == "scenario.select":
                    sid = msg.get("scenario")
                    pipeline = build_pipeline(cfg, sid)
                    await ws.send(json.dumps({
                        "type": "npc.reply", "npc_id": pipeline.npc_id, "scenario": sid,
                        "display_name": pack_display(sid),
                        "reply": f"（已切换场景：{pack_display(sid)}）",
                        "quest_update": {"quest_id": pipeline.director.quest_id,
                                         "state": pipeline.director.state},
                    }, ensure_ascii=False))
                    continue
                elif mtype == "text.in":
                    text = msg.get("text", "")
                else:
                    continue

            if not text:
                continue
            result = pipeline.handle_text(text)
            payload = {k: v for k, v in result.items() if k != "audio"}
            await ws.send(json.dumps({"type": "npc.reply", **payload}, ensure_ascii=False))
            if result.get("quest_update"):
                await ws.send(json.dumps({"type": "quest.update", **result["quest_update"]},
                                         ensure_ascii=False))
            # scene.cmd（M1-G 最小版）：任务推进到场景包 scene_gen 配置的剧情节点时，
            # 下发程序化场景配方，客户端据此生成式构建 3D 场景（内容全在 pack，运行时通用）
            qid = (result.get("quest_update") or {}).get("quest_id", "")
            recipe = pipeline.pack.get("scene_gen", {}).get(qid)
            if recipe:
                await ws.send(json.dumps({"type": "scene.cmd", "op": "build",
                                          "scene_id": qid, "recipe": recipe},
                                         ensure_ascii=False))
            # LLM 直出的生成式场景配方（llm_contract.scene_recipe，本地/云端模型同协议）
            if result.get("scene_recipe"):
                await ws.send(json.dumps({"type": "scene.cmd", "op": "build",
                                          "scene_id": result["scene_recipe"].get("name", "generated"),
                                          "recipe": result["scene_recipe"], "source": "llm"},
                                         ensure_ascii=False))
            # code.gen（G2）：AI 生成代码热载——服务端校验已过，客户端二次校验后并存式热载
            if result.get("generated_code"):
                gen = result["generated_code"]
                await ws.send(json.dumps({"type": "code.gen", **gen}, ensure_ascii=False))
            if result.get("audio"):
                await ws.send(b"AUDIO" + result["audio"])  # 简易二进制帧，M2 规范化
    except websockets.ConnectionClosed:
        pass
    except Exception as e:  # 单会话异常不影响服务
        try:
            await ws.send(json.dumps({"type": "error", "message": str(e)}, ensure_ascii=False))
        except Exception:
            pass


def pack_display(scenario_id: str) -> str:
    try:
        return load_scenario(scenario_id)["display_name"]
    except Exception:
        return scenario_id


async def run_server():
    cfg = load_config()
    async with websockets.serve(handler, cfg.host, cfg.port):
        print(f"[travel_game server] scenarios={list_scenarios()} default={cfg.scenario} "
              f"llm={cfg.llm.backend} asr={cfg.asr.backend} tts={cfg.tts.backend} "
              f"rag={cfg.rag.backend} "
              f"ws://{cfg.host}:{cfg.port}")
        await asyncio.Future()  # 永久运行


def main():
    asyncio.run(run_server())


if __name__ == "__main__":
    main()
