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


def test_pack_v2_extensions():
    """P1：persona/lorebook 可选加载 + 模板包 + 向后兼容。"""
    # 模板包不作为景点列出，但可校验通过
    assert not any(s.startswith("_") for s in list_scenarios()), "_ 开头目录不应列入景点"
    tpl = load_scenario("_template")
    assert tpl["scenario_id"] == "TEMPLATE_SITE"
    assert tpl["_persona"]["spec"] == "chara_card_v3"
    assert tpl["_lorebook"]["entries"][0]["layer"] == "fact"

    # 三场景迁移后自动带扩展（向后兼容：字段可选，缺失为 None）
    for sid in list_scenarios():
        pack = load_scenario(sid)
        assert pack["_persona"]["spec"] == "chara_card_v3", sid
        assert pack["_persona"]["data"]["name"] == pack["npc"]["name"], f"{sid} persona.name 与 npc.name 不一致"
        layers = {e["layer"] for e in pack["_lorebook"]["entries"]}
        assert "fact" in layers, f"{sid} lorebook 缺 fact 层"
        for e in pack["_lorebook"]["entries"]:
            if e["status"] == "approved":
                assert e["reviewer"], f"{sid} {e['id']} approved 无审核人"

    # 向后兼容：只有 pack.json 的目录仍可加载
    from scenario_loader import SCENARIOS_DIR
    compat = os.path.join(SCENARIOS_DIR, "_compat_test")
    os.makedirs(compat, exist_ok=True)
    try:
        core = {k: v for k, v in load_scenario("terracotta").items() if not k.startswith("_")}
        with open(os.path.join(compat, "pack.json"), "w", encoding="utf-8") as f:
            json.dump(core, f, ensure_ascii=False)
        p2 = load_scenario("_compat_test")
        assert "_persona" not in p2 and "_lorebook" not in p2
    finally:
        for name in os.listdir(compat):
            os.remove(os.path.join(compat, name))
        os.rmdir(compat)


def test_persona_validation_rejects_bad():
    from scenario_loader import _validate_persona, _validate_lorebook
    for bad in [{"spec": "v2", "data": {}}, {"spec": "chara_card_v3", "data": {"name": "x"}}]:
        try:
            _validate_persona(bad, "fake")
            assert False, "应当抛出异常"
        except ValueError:
            pass
    bad_lb = {"entries": [{"id": "x", "layer": "rumor", "content": "c", "status": "draft"}]}
    try:
        _validate_lorebook(bad_lb, "fake")
        assert False, "应当抛出异常"
    except ValueError:
        pass
    no_reviewer = {"entries": [{"id": "x", "layer": "fact", "content": "c", "status": "approved"}]}
    try:
        _validate_lorebook(no_reviewer, "fake")
        assert False, "approved 缺 reviewer 应当抛出异常"
    except ValueError:
        pass


def test_rag_retrieval_and_gate():
    """M1.5-R：knowledge/ 摄取、检索评分、layer 过滤、status 审核闸门、pipeline sources。"""
    from rag_client import LocalRetriever, NoneRetriever, RagFlowRetriever, create_rag, _parse_front_matter

    # 摄取：knowledge 文档 + lorebook 条目都进池
    r = LocalRetriever("terracotta")
    paths = {c["path"] for c in r.chunks}
    assert "修复与保护.md" in paths and "秦陵封土之谜.md" in paths and "lorebook.json" in paths

    # 审核闸门：draft 文档不可检索（"封土"只出现在 draft 文档中，命中即闸门失效）
    assert r.search("封土") == [], "draft 文档应被闸门拦截"
    hits = r.search("修复 保护")
    assert hits and hits[0]["title"] == "兵马俑修复与保护" and hits[0]["layer"] == "fact"
    # lorebook approved 条目可命中（legend 已审也可检索）
    assert any(h["title"] == "t-l001" for h in r.search("水银 江河 大海"))
    # layer 过滤：只要 fact，legend/ops 全排除
    for h in r.search("彩绘 修复 水银", layers=["fact"]):
        assert h["layer"] == "fact"

    # front-matter 校验：非法 layer / approved 缺 reviewer 都要拒绝
    for bad in ("---\ntitle: t\nlayer: rumor\nstatus: draft\nsource: s\n---\n正文",
                "---\ntitle: t\nlayer: fact\nstatus: approved\nsource: s\n---\n正文"):
        try:
            _parse_front_matter(bad, "fake.md")
            assert False, "应当抛出异常"
        except ValueError:
            pass

    # pipeline 接入：命中时 system prompt 注入知识且 npc.reply 带 sources；无检索时降级
    from rag_client import create_rag as _cr
    pack = load_scenario("terracotta")
    p = SessionPipeline(pack, MockLLM(pack["mock_replies"]), MockTTS(),
                        retriever=LocalRetriever("terracotta"))
    resp = p.handle_text("兵马俑是怎么修复的？")
    assert resp["sources"] and resp["sources"][0]["title"] == "兵马俑修复与保护"
    p2 = SessionPipeline(pack, MockLLM(pack["mock_replies"]), MockTTS())
    assert p2.handle_text("你好")["sources"] == []

    # 工厂：none/local/ragflow/非法
    from config import RAGConfig
    assert isinstance(create_rag(RAGConfig(), "x"), NoneRetriever)
    assert isinstance(create_rag(RAGConfig(backend="ragflow", base_url="http://s:9380",
                                          api_key="k", dataset_ids=["d1"]), "x"), RagFlowRetriever)
    try:
        create_rag(RAGConfig(backend="bad"), "x")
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
    test_pack_v2_extensions()
    test_persona_validation_rejects_bad()
    test_rag_retrieval_and_gate()
    cfg = load_config()
    print(f"OK - all smoke tests passed (scenarios={list_scenarios()})")
