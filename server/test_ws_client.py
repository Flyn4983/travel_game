"""WS 协议端到端测试客户端。先启动 ws_server.py，再运行本脚本。

注意：剧情推进命中 scene_gen 配置或 LLM 直出配方时，npc.reply/quest.update 之间
会插播 scene.cmd——本测试用 next_reply() 跳过非 reply 消息（与 client-godot E2E 一致）。
"""
import asyncio
import json
import sys
import os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import websockets


async def next_reply(ws) -> dict:
    while True:
        msg = json.loads(await ws.recv())
        if msg.get("type") == "npc.reply":
            return msg
        print(f"<< [{msg.get('type')}] 已收到（跳过）")


async def main():
    uri = "ws://127.0.0.1:8765"
    async with websockets.connect(uri) as ws:
        await ws.send(json.dumps({"type": "session.start", "npc_id": "terracotta_archer"}))
        reply = await next_reply(ws)
        assert reply.get("type") == "npc.reply", reply
        print("<< session.start OK")

        for text in ["你们是怎么被制作出来的？", "好啊，带我去地宫探险吧"]:
            await ws.send(json.dumps({"type": "text.in", "text": text}, ensure_ascii=False))
            reply = await next_reply(ws)
            print(f"<< [{reply.get('intent')}] {reply.get('reply')}")
            assert reply.get("parse_ok") is True, "回复应走契约解析路径"
            assert reply.get("emotion") in ("neutral", "excited", "sad", "surprise"), reply

        # 场景切换（平台化验证）：兵马俑 → 赵州桥
        await ws.send(json.dumps({"type": "scenario.select", "scenario": "zhaozhou_bridge"},
                                 ensure_ascii=False))
        reply = await next_reply(ws)
        assert reply.get("npc_id") == "zhaozhou_li_chun", reply
        await ws.send(json.dumps({"type": "text.in", "text": "这桥靠谱吗？我来评评理"},
                                 ensure_ascii=False))
        reply = await next_reply(ws)
        assert reply.get("npc_id") == "zhaozhou_li_chun" and reply.get("intent") == "accept_judge"
        print(f"<< [切场景] {reply.get('reply')}")
    print("WS E2E OK")


if __name__ == "__main__":
    asyncio.run(main())
