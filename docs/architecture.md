# 系统架构设计 v1（初代原型）

## 设计原则

1. **引擎无关的智能层**：语音（ASR/LLM/TTS）、剧情编排、NPC 记忆全部放在独立 Python 服务中，通过 WebSocket/HTTP 与任何客户端（UE5、Unity、手机）通信。换引擎不换大脑。
2. **写实渲染集中在渲染端**：PC/VR 端用 UE5 MetaHuman；移动/AR 眼镜端用 Unity + URP + 3DGS。
3. **不重复造轮子**：所有环节优先用调研确认的开源组件（见 docs/research/02）。

## 总体架构

```
┌─────────────────────────── 端侧（客户端）───────────────────────────┐
│  UE5 客户端（PC/Quest3-PCVR）        Unity 客户端（手机/AR眼镜）      │
│  ├ MetaHuman 数字人渲染              ├ AR Foundation 定位/图像追踪    │
│  ├ Audio2Face 口型驱动               ├ uLipSync 口型                 │
│  ├ 场景/任务 UI                      ├ 3DGS 实景（UnityGaussianSplatting）│
│  └ WS 客户端 ────────────────────────────┘                          │
└──────────────────────────────┬──────────────────────────────────────┘
                               │ WebSocket (JSON/二进制音频流)
┌──────────────────────────────┴──────────────────────────────────────┐
│                     智能服务层（Python，Pipecat 编排）                 │
│  ┌─────────┐   ┌──────────┐   ┌──────────┐   ┌────────────────────┐ │
│  │ ASR     │→  │ LLM      │ → │ TTS      │   │ 剧情引擎 (Director) │ │
│  │ FunASR  │   │ Qwen3    │   │ CosyVoice│   │ Yarn 主线+LLM 支线  │ │
│  └─────────┘   └──────────┘   └──────────┘   │ 任务/世界状态机      │ │
│        ↑             ↑                        │ NPC 记忆（向量库）   │ │
│  Silero VAD   人设/知识库(RAG)                 └────────────────────┘ │
└─────────────────────────────────────────────────────────────────────┘
```

## 关键接口（初版约定）

客户端 ↔ 智能服务层的消息类型（WebSocket JSON）：

- `session.start` {scenario, npc_id} — 进入剧情会话
- `audio.in`（二进制 PCM/Opus 流）— 游客语音
- `asr.result` {text} — 识别结果回显
- `npc.reply` {text, emotion, action_hint} — NPC 台词+情绪+动作提示
- `audio.out`（二进制流）— NPC 语音（驱动口型）
- `quest.update` {quest_id, state, next_hint} — 剧情/任务状态更新
- `scene.cmd` {action, params} — 场景指令（转场、显隐、特效）

## 目录规划

```
travel_game/
├── docs/                  # 调研、规划、架构、日志（已有）
├── server/                # Python 智能服务层
│   ├── pipecat_pipeline/  # 语音链路编排（ASR→LLM→TTS）
│   ├── director/          # 剧情引擎（Yarn 主线 + LLM 支线 + 状态机）
│   ├── npc_memory/        # 人设、知识库、游客记忆
│   └── scenarios/         # 场景剧本（兵马俑、赵州桥）
├── client-ue5/            # UE5 客户端（阶段 A）
├── client-unity/          # Unity 客户端（阶段 B）
└── assets/                # 3D 资产、场景、音视频
```

## 风险与对策

| 风险 | 对策 |
|---|---|
| 端到端延迟 >1.5s | 全链路流式（流式 ASR/LLM/TTS）；先句级再句内流式 |
| 口型对齐 | Audio2Face-3D（UE）；uLipSync（Unity） |
| 史实错误/不当输出 | RAG 知识库约束 + 拒答模板 + 日志审核 |
| 眼镜算力/散热 | 云端渲染或手机计算；眼镜只做显示与传感器 |
| MetaHuman 跨引擎许可冲突 | 初代忽略（铁律 5），商用前法务确认 |
