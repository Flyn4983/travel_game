"""文本模式 CLI 演示：不依赖任何硬件/GPU，验证 M1 全链路逻辑。

用法：
  python cli_demo.py                # mock 全后端
  python cli_demo.py --input 你好   # 单条输入
"""
import sys
import os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from config import load_config
from pipeline import SessionPipeline
from backends.llm import create_llm
from backends.voice import create_tts


def main():
    cfg = load_config()
    pipeline = SessionPipeline("terracotta_archer", create_llm(cfg.llm), create_tts(cfg.tts))
    print("=== 文旅 XR 数字人 · M1 文本模式演示 ===")
    print(f"NPC: {pipeline.npc_id} | LLM: {cfg.llm.backend} | TTS: {cfg.tts.backend}")
    print("输入内容与兵马俑对话（quit 退出）。示例：你是谁？/ 你们怎么被制作出来的？/ 带我去地宫探险吧\n")

    if len(sys.argv) > 2 and sys.argv[1] == "--input":
        inputs = [" ".join(sys.argv[2:])]
    else:
        inputs = None

    it = iter(inputs) if inputs else None
    while True:
        try:
            text = next(it) if it else input("游客> ").strip()
        except StopIteration:
            break
        if not text or text == "quit":
            break
        r = pipeline.handle_text(text)
        q = r["quest_update"]
        print(f"阿荆> [{r['emotion']}|{r['action_hint']}|{r['intent']}] {r['reply']}")
        if q:
            print(f"  [任务] {q.get('quest_id')}: {q.get('state')} → {q.get('next_hint')}")
        if it:
            break


if __name__ == "__main__":
    main()
