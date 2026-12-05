"""LLM 输出契约（生成式 AI 前置件）：服务端与任意 LLM 后端之间的结构化协议。

设计目标：无论后端是云端 API 还是本地部署大模型（Ollama/vLLM，openai_compat 兼容，
见 docs/deploy/local-llm.md），都产出同一结构化 JSON，下游（情绪表情/动作/生成式场景）
无需关心模型来源。无 key 阶段由 MockLLM 按同一契约输出，解析器被真实测试。

协议：
  {"reply": str,                      # 对游客的话（纯文本）
   "emotion": neutral|excited|sad|surprise,
   "action_hint": idle_talk|lead_walk|judge_pose|point_pose,
   "scene_recipe": dict|null}         # 生成式场景配方（schema 同 client scene.cmd）
"""
import json
import re
from typing import Dict

EMOTIONS = ["neutral", "excited", "sad", "surprise"]
ACTIONS = ["idle_talk", "lead_walk", "judge_pose", "point_pose"]

EMOTION_WORDS = {
    "excited": ["哈", "好胆量", "快跟我", "痛快", "来得正好", "眼睛就发亮", "好眼光"],
    "sad": ["唉", "可惜", "褪掉", "遗憾", "没能赶上"],
    "surprise": ["哇", "竟然", "居然", "天哪", "没想到", "厉害"],
}
ACTION_WORDS = {
    "lead_walk": ["跟我一起来", "跟我来"],
    "judge_pose": ["评评理", "断个公道"],
    "point_pose": ["你瞧", "你摸摸", "你看"],
}


def build_output_contract_prompt() -> str:
    """附加在基础人设 prompt 之后的输出格式约束（静态，零景点内容）。"""
    return (
        "【输出格式（严格遵守）】你的回复必须且只能是一个 JSON 对象，不要输出任何其他文字：\n"
        '{"reply": "以角色口吻对游客说的话，不超过4句",\n'
        ' "emotion": "neutral|excited|sad|surprise 之一",\n'
        ' "action_hint": "idle_talk|lead_walk|judge_pose|point_pose 之一",\n'
        ' "scene_recipe": null}\n'
        '仅当剧情指令明确要求"生成场景"时，scene_recipe 才输出如下结构（坐标系：+X右 +Y上，'
        "游客在 -Z 方向，单位米；颜色/fog_color 取值 0-1；ambient_energy 0-2）：\n"
        '{"name": "场景名", "caption": "一句话说明", "fog_color": [r,g,b], "ambient_energy": 1.0,\n'
        ' "camera": {"pos": [x,y,z], "look_at": [x,y,z]},\n'
        ' "objects": [{"type": "ground|box|cylinder|sphere|torus", "pos": [x,y,z], '
        '"size": [x,y,z], "color": [r,g,b], "rotate_deg_x": 0, "rotate_deg_y": 0, "emissive": 0}]}\n'
        "object 的 size 语义：box=长宽高，cylinder=直径/高/直径，sphere=直径，torus=直径/直径/管粗，"
        "ground=平面长宽。禁止输出 JSON 以外的任何内容。"
    )


def strip_think(raw: str) -> str:
    """剥离推理模型的 <think>...</think> 段。"""
    if "<think>" in raw and "</think>" in raw:
        raw = raw.split("</think>", 1)[1]
    return raw.strip()


def guess_emotion(text: str) -> str:
    for name, words in EMOTION_WORDS.items():
        if any(w in text for w in words):
            return name
    return "neutral"


def guess_action(text: str) -> str:
    for name, words in ACTION_WORDS.items():
        if any(w in text for w in words):
            return name
    return "idle_talk"


def parse_llm_output(raw: str) -> Dict:
    """解析 LLM 原始输出为契约结构；任何失败都降级为纯文本回复，绝不抛异常。"""
    clean = strip_think(str(raw or ""))
    fallback = {"reply": clean, "emotion": "neutral", "action_hint": "idle_talk",
                "scene_recipe": None, "parse_ok": False}
    m = re.search(r"\{.*\}", clean, re.DOTALL)
    if not m:
        return fallback
    try:
        data = json.loads(m.group(0))
    except json.JSONDecodeError:
        return fallback
    if not isinstance(data, dict) or not isinstance(data.get("reply"), str) or not data["reply"]:
        return fallback
    emotion = data.get("emotion", "neutral")
    action = data.get("action_hint", "idle_talk")
    recipe = data.get("scene_recipe")
    return {
        "reply": data["reply"],
        "emotion": emotion if emotion in EMOTIONS else "neutral",
        "action_hint": action if action in ACTIONS else "idle_talk",
        "scene_recipe": recipe if isinstance(recipe, dict) else None,
        "parse_ok": True,
    }
