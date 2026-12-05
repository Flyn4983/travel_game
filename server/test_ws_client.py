"""WS 协议端到端测试客户端。先启动 ws_server.py，再运行本脚本。"""
import asyncio
import json
import sys
import os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import websockets


async def main():
    uri = "ws://127.0.0.1:8765"
    async with websockets.connect(uri) as ws:
        await ws.send(json.dumps({"type": "session.start", "npc_id": "terracotta_archer"}))
        print("<<", await ws.recv())

        for text in ["你们是怎么被制作出来的？", "好啊，带我去地宫探险吧"]:
            await ws.send(json.dumps({"type": "text.in", "text": text}, ensure_ascii=False))
            reply = json.loads(await ws.recv())
            quest = json.loads(await ws.recv()) if reply.get("quest_update") else None
            print(f"<< [{reply.get('intent')}] {reply.get('reply')}")
            if quest:
                print(f"<< quest: {quest}")
    print("WS E2E OK")


if __name__ == "__main__":
    asyncio.run(main())
