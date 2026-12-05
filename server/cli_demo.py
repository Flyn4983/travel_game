"""文本模式 CLI 演示（平台版）：--scenario 选择场景包，不依赖任何硬件/GPU。

用法：
  python cli_demo.py                          # 默认场景
  python cli_demo.py --scenario zhaozhou_bridge
  python cli_demo.py --input 你好
"""
import sys
import os
import json

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from config import load_config
from pipeline import SessionPipeline
from backends.llm import create_llm
from backends.voice import create_tts
from scenario_loader import load_scenario, list_scenarios


def main():
    cfg = load_config()
    scenario_id = cfg.scenario
    if "--scenario" in sys.argv:
        scenario_id = sys.argv[sys.argv.index("--scenario") + 1]
    pack = load_scenario(scenario_id)

    pipeline = SessionPipeline(
        pack,
        create_llm(cfg.llm, pack["mock_replies"], pack["npc"]["address_guest"]),
        create_tts(cfg.tts),
    )
    print("=== 文旅 XR 数字人平台 · M1 文本模式演示 ===")
    print(f"场景: {pack['display_name']} | NPC: {pipeline.npc_id} "
          f"| LLM: {cfg.llm.backend} | TTS: {cfg.tts.backend} | 可用场景: {list_scenarios()}")
    print("输入内容与 NPC 对话（quit 退出）。示例：你是谁？/ 你们的工艺？/ " 
          + next(iter(pack["hooks"].values())) + "\n")

    inputs = None
    if "--input" in sys.argv:
        inputs = [" ".join(sys.argv[sys.argv.index("--input") + 1:])]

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
        print(f"{pack['npc']['name']}> [{r['emotion']}|{r['action_hint']}|{r['intent']}] {r['reply']}")
        if q:
            print(f"  [任务] {q.get('quest_id')}: {q.get('state')} → {q.get('next_hint')}")
        if it:
            break


if __name__ == "__main__":
    main()
