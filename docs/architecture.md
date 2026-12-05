# 系统架构设计 v2（平台化版，2026-12-05）

> v1→v2 变更：从"单景点应用"升级为"通用平台"。依据：docs/research/03（引擎）、04（平台化）。

## 设计原则

1. **平台化铁律**：景点内容（人设/知识/剧情/点位/资产）全部在"场景包"数据中，运行时零硬编码；录入资源即可生成景点专属服务。
2. **引擎无关的智能层**：语音（ASR/LLM/TTS）、剧情编排、NPC 记忆在独立 Python 服务，WS 协议对接所有客户端。剧情逻辑在服务端 pack，不进客户端包（绕开 Unity 不能热更 C# 的硬约束）。
3. **三层引擎矩阵**（调研三/五结论）：UE 5.8 = 旗舰体验端（RTX PC/PCVR/MetaHuman）；Unity 6.3 LTS = 移动与 AR 眼镜端（Quest 3/手机/Rokid/XREAL）；**Godot = 生成式试验线**（MCP+GDScript 运行时热载+3DGS，验证"AI 实时生成场景/剧情/动作"闭环，client-godot/，复用同一 WS 协议）。WebXR 仅引流。
4. **资产双格式**：USD 作制作归档层，glTF/GLB 作运行时交换层（调研四结论）。

## 总体架构

```
┌───────────────────────── 客户端（双引擎，同一协议）─────────────────────────┐
│ UE 5.8 旗舰端                Unity 6.3 移动/眼镜端        WebXR 引流端      │
│ ├ MetaHuman + Audio2Face     ├ AR Foundation 定位/图像追踪  ├ 3DGS 预览     │
│ ├ XScene 3DGS                ├ 3DGS(aras-p/Gracia)         └ 扫码即玩      │
│ └ WS 客户端 ─────────────────┴──────────────────────────────────┘          │
│        内容包：Unity Addressables Group / UE Chunk（site_id@version）       │
└──────────────────────────────┬─────────────────────────────────────────────┘
                               │ WS（JSON + 音频流，带 site_id/version）
┌──────────────────────────────┴─────────────────────────────────────────────┐
│                    平台服务层（Python，多租户 tenant_id+site_id）             │
│  ┌────────────┐  ┌─────────────┐  ┌────────────┐  ┌──────────────────────┐ │
│  │ Pack 编译器 │→ │ NPC 运行时   │  │ RAG 知识库  │  │ 空间定位管理          │ │
│  │ 校验/编译/  │  │ 状态机+LLM   │  │ RAGFlow     │  │ map_id+transform     │ │
│  │ 发版 manifest│ │ 记忆/情绪/动作│  │ layer 分层过滤│ │ (Mega/Immersal 对齐) │ │
│  └────────────┘  └─────────────┘  └────────────┘  └──────────────────────┘ │
│  语音链路：FunASR → Qwen3(openai_compat/local) → CosyVoice2（可插拔）        │
│  设备管理：眼镜/头显状态、固件、日志（无开源可复用，自建）                     │
└─────────────────────────────────────────────────────────────────────────────┘
```

## 场景包（pack）规范 v2

一个景点一个目录，录入即发布（八步流水线见调研四）：

```
scenarios/<site_id>/
├── pack.json      # 元数据+人设+意图+剧情FSM+mock应答（M1 已实现）
├── persona.json   # 对齐 Character Card V3（后续）
├── lorebook.json  # 知识条目含 layer=史实|传说|运营、reviewer、status（后续）
├── knowledge/     # 多源文档（RAGFlow dataset 摄取，后续）
├── assets/        # runtime glb+ktx2+LOD；archive usd/fbx（M3/M4）
└── poi.json       # 点位: poi_id+map_id+transform+radius（M4）
```

已有实现：pack.json（terracotta、zhaozhou_bridge 双场景验证）。演进方向：知识层接 RAGFlow、资产层接 Addressables/Chunk、点位层接 Mega/Immersal。

## WS 协议（已实现部分标 ✓）

- ✓ `session.start`（下发场景列表）/ ✓ `text.in` / ✓ `scenario.select`（热切换） / ✓ `npc.reply` / ✓ `quest.update` / ✓ `scene.cmd`（M1-G 最小版：pack `scene_gen` 配方驱动程序化场景构建）
- `audio.in`/`audio.out`（M2 音频阶段规范化）、`poi.enter`（M4 点位触发）

## 风险与对策

| 风险 | 对策 |
|---|---|
| Unity 不能热更 C# | 剧情逻辑全在服务端 pack，客户端只做渲染与输入 |
| Volinga 停售 | UE 3DGS 用开源 XScene |
| MetaHuman 跨引擎许可 | 初代忽略（铁律5）；移动端用烘焙 LOD-GLB |
| 端到端延迟 | 全链路流式，目标 <1.5s |
| Addressables 发布顺序坑 | manifest 带 catalog_hash；bundle 先上、catalog 后上；保留 N 版回滚 |
| 知识审核 | RAGFlow chunk 人工订正 = 审核闸门；史实/传说 metadata 分层过滤 |
