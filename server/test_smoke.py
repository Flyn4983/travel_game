"""平台版冒烟测试：场景包加载、双场景剧情流、记忆窗口、ASR 直通。
运行：python test_smoke.py"""
import sys
import os
import json

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from config import load_config
from backends.llm import MockLLM
from backends.voice import MockTTS, MockASR
from director.quest import QuestDirector, build_system_prompt
from pipeline import SessionPipeline
from scenario_loader import load_scenario, list_scenarios


def make_pipeline(scenario_id):
    pack = load_scenario(scenario_id)
    return SessionPipeline(pack, MockLLM(pack["mock_replies"]), MockTTS()), pack


def test_scenario_packs():
    s = list_scenarios()
    assert "terracotta" in s and "zhaozhou_bridge" in s
    for sid in s:
        pack = load_scenario(sid)
        assert pack["scenario_id"] == sid
        assert pack["knowledge"]["fact"] and pack["knowledge"]["legend"]


def test_terracotta_flow():
    p, _ = make_pipeline("terracotta")
    r1 = p.handle_text("你好")
    assert r1["reply"] and r1["quest_update"] == {}
    r2 = p.handle_text("你们是怎么被制作出来的？")
    assert r2["intent"] == "ask_craft" and r2["quest_update"]["state"] == "explaining"
    assert "彩绘" in r2["reply"] or "捏" in r2["reply"]
    r3 = p.handle_text("好啊，带我去地宫探险吧")
    assert r3["intent"] == "accept_invite"
    assert r3["quest_update"]["quest_id"] == "dungeon_exploration"
    assert r3["action_hint"] == "lead_walk"
    assert p.director.visited_points == ["dungeon_exploration"]


def test_zhaozhou_flow():
    p, pack = make_pipeline("zhaozhou_bridge")
    r1 = p.handle_text("你好")
    assert r1["reply"]
    r2 = p.handle_text("这桥是怎么设计的？")
    assert r2["intent"] == "ask_design" and r2["quest_update"]["state"] == "designing"
    assert "敞肩" in r2["reply"]
    r3 = p.handle_text("好，我来评评理")
    assert r3["intent"] == "accept_judge"
    assert r3["quest_update"]["quest_id"] == "bridge_debate"
    r4 = p.handle_text("驴蹄印是真的吗？")
    assert "传说" in r4["reply"]  # 传说必须标注


def test_history_window():
    p, _ = make_pipeline("terracotta")
    for i in range(20):
        p.handle_text(f"消息{i}你好")
    assert len(p.history) == 40
    sp = build_system_prompt(p.pack, p.director)
    assert "禁止" in sp and "传说" in sp and "史实" in sp


def test_mock_asr_passthrough():
    a = MockASR()
    assert a.transcribe(json.dumps({"text": "测试文本"}).encode("utf-8")) == "测试文本"


def test_pack_validation_rejects_bad():
    import tempfile
    from scenario_loader import _validate
    pack = load_scenario("terracotta")
    bad = dict(pack)
    del bad["quest"]
    try:
        _validate(bad, "fake.json")
        assert False, "应当抛出异常"
    except ValueError:
        pass


if __name__ == "__main__":
    test_scenario_packs()
    test_terracotta_flow()
    test_zhaozhou_flow()
    test_history_window()
    test_mock_asr_passthrough()
    test_pack_validation_rejects_bad()
    cfg = load_config()
    print(f"OK - all smoke tests passed (scenarios={list_scenarios()})")
