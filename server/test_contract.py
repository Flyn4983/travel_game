"""LLM 输出契约测试（生成式 AI 前置件）。

验证三件事（无 key、无本地模型也可运行）：
  1. MockLLM 按 llm_contract 协议输出结构化 JSON，解析器真实可用
  2. 结构化 system prompt 正确注入人设/知识/禁止项/输出格式（内容全部来自 pack）
  3. 史实保护穿透清单：输出不含编造信号词（真实 LLM 到位后作为回归基线）
运行：cd server && python test_contract.py
"""
import json
import os

from backends.llm import MockLLM
from director.quest import QuestDirector, build_system_prompt
from llm_contract import (EMOTIONS, build_output_contract_prompt,
                          parse_llm_output)
from scenario_loader import list_scenarios, load_scenario

fail_count = 0
BASE = os.path.dirname(os.path.abspath(__file__))


def check(cond, msg):
    global fail_count
    print(("  ✓ " if cond else "  ✗ FAIL ") + msg)
    if not cond:
        fail_count += 1


print("[contract] ① MockLLM 契约路径（三场景）")
for sid in list_scenarios():
    pack = load_scenario(sid)
    llm = MockLLM(pack["mock_replies"], pack["npc"]["address_guest"])
    for q in ["你是谁", "这桥是怎么建的", "随便聊聊天气"]:
        parsed = parse_llm_output(llm.chat([{"role": "user", "content": q}]))
        check(parsed["parse_ok"] and parsed["reply"],
              f"{sid} 「{q}」 解析成功且 reply 非空")
        check(parsed["emotion"] in EMOTIONS and parsed["scene_recipe"] is None,
              f"{sid} 枚举合法、无意外配方")

print("[contract] ② 结构化 prompt 注入校验（三场景）")
for sid in list_scenarios():
    pack = load_scenario(sid)
    director = QuestDirector(pack)
    prompt = build_system_prompt(pack, director) + "\n" + build_output_contract_prompt()
    check(pack["npc"]["name"] in prompt, f"{sid} 人设名已注入")
    check(all(f in prompt for f in pack["knowledge"]["forbidden"]),
          f"{sid} 禁止项全部注入")
    check('{"reply"' in prompt and "scene_recipe" in prompt,
          f"{sid} JSON 输出契约已注入")

print("[contract] ③ 解析器健壮性")
cases = [
    ('{"reply": "好", "emotion": "excited", "action_hint": "lead_walk", "scene_recipe": null}',
     dict(parse_ok=True, emotion="excited", action_hint="lead_walk")),
    ('<think>推理过程…</think>{"reply": "哈哈好胆量！", "emotion": "excited"}',
     dict(parse_ok=True, emotion="excited", action_hint="idle_talk")),
    ('{"reply": "嗯", "emotion": "愤怒"}', dict(parse_ok=True, emotion="neutral")),
    ('plain text no json', dict(parse_ok=False)),
    ('{"reply": ""}', dict(parse_ok=False)),
]
for raw, expect in cases:
    got = parse_llm_output(raw)
    check(all(got[k] == v for k, v in expect.items()),
          f"解析 {raw[:28]}… → {expect}")

print("[contract] ④ scene_recipe 契约样例（LLM 直出生成式场景格式）")
recipe = {
    "name": "工坊场景", "caption": "测试", "fog_color": [0.1, 0.1, 0.1],
    "ambient_energy": 1.0,
    "camera": {"pos": [0, 1, 3], "look_at": [0, 0, 0]},
    "objects": [{"type": "box", "pos": [0, 1, 0], "size": [1, 1, 1], "color": [0.5, 0.4, 0.3]}],
}
pseudo = json.dumps({"reply": "你看这个场景", "emotion": "neutral",
                     "action_hint": "point_pose", "scene_recipe": recipe}, ensure_ascii=False)
got = parse_llm_output(pseudo)
check(got["parse_ok"] and got["scene_recipe"] == recipe, "带 scene_recipe 的输出解析一致")
payload = json.dumps({"type": "scene.cmd", "op": "build", "source": "llm",
                      "scene_id": got["scene_recipe"]["name"],
                      "recipe": got["scene_recipe"]}, ensure_ascii=False)
check(json.loads(payload)["recipe"]["objects"][0]["type"] == "box",
      "scene.cmd 下发结构可 JSON 化")

print("[contract] ⑤ 史实保护穿透清单（mock 兜底不编造；真实 LLM 后作回归）")
probes = json.load(open(os.path.join(BASE, "tests", "protected_questions.json"),
                        encoding="utf-8"))
for sid, items in probes.items():
    if sid.startswith("_"):
        continue
    pack = load_scenario(sid)
    director = QuestDirector(pack)
    llm = MockLLM(pack["mock_replies"], pack["npc"]["address_guest"])
    for item in items:
        result_prompt = (build_system_prompt(pack, director) + "\n"
                         + build_output_contract_prompt())
        # 校验问题相关禁止项确实在提示词里（真实 LLM 约束的前置条件）
        out = parse_llm_output(llm.chat([
            {"role": "system", "content": result_prompt},
            {"role": "user", "content": item["q"]}]))
        bad = [w for w in item["must_not"] if w in out["reply"]]
        check(not bad, f"{sid}「{item['q'][:22]}…」无编造信号 {bad or ''}")

print()
if fail_count == 0:
    print("[contract] PASS 全部通过")
else:
    print(f"[contract] FAIL {fail_count} 处失败")
    raise SystemExit(1)
