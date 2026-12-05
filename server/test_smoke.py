"""协议与剧情逻辑冒烟测试（不依赖网络/GPU）。运行：python -m pytest test_smoke.py 或 python test_smoke.py"""
import sys
import os

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__))))

from config import load_config
from backends.llm import MockLLM
from backends.voice import MockTTS, MockASR
from director.quest import QuestDirector, build_system_prompt
from pipeline import SessionPipeline


def test_pipeline_full_flow():
    p = SessionPipeline("terracotta_archer", MockLLM(), MockTTS())
    # 1) 打招呼 → greeting 钩子
    r1 = p.handle_text("你好")
    assert r1["reply"], "必须有回复"
    assert r1["quest_update"] == {}
    # 2) 问工艺 → 进入 explaining
    r2 = p.handle_text("你们是怎么被制作出来的？")
    assert r2["intent"] == "ask_craft"
    assert r2["quest_update"]["state"] == "explaining"
    assert "彩绘" in r2["reply"] or "捏" in r2["reply"]
    # 3) 接受邀请 → 探险开始
    r3 = p.handle_text("好啊，带我去地宫探险吧")
    assert r3["intent"] == "accept_invite"
    assert r3["quest_update"]["quest_id"] == "dungeon_exploration"
    assert r3["action_hint"] == "lead_walk"
    assert p.director.visited_points == ["dungeon_entrance"]
    # 4) 探险中的问题 → 传说要标注
    r4 = p.handle_text("地宫里有什么？")
    assert p.director.state == "exploring"
    print(r4["reply"])


def test_history_window():
    p = SessionPipeline("t", MockLLM(), MockTTS())
    for i in range(20):
        p.handle_text(f"消息{i}你好")
    assert len(p.history) == 40  # 20 轮 user+assistant
    sp = build_system_prompt("t", p.director)
    assert "禁止" in sp and "传说" in sp


def test_mock_asr_passthrough():
    import json as _json
    a = MockASR()
    assert a.transcribe(_json.dumps({"text": "测试文本"}).encode("utf-8")) == "测试文本"


if __name__ == "__main__":
    test_pipeline_full_flow()
    test_history_window()
    test_mock_asr_passthrough()
    cfg = load_config()
    print(f"OK - all smoke tests passed (scenario={cfg.scenario})")
