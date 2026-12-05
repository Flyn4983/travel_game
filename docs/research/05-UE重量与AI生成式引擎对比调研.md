# 调研五：UE 重量问题、AI 生成式控制与轻量写实引擎（2026-12-05）

## 一、UE 是否太重？开源库是否同样重？

**重量量化**（UE 5.8 vs Unity 6 vs Godot 4）：

| 指标 | UE 5.8 | Unity 6 | Godot 4 |
|---|---|---|---|
| 引擎安装体积 | 30–40 GB 起，全组件 >100 GB（需 120–130 GB 空闲） | 约 5–10 GB（未核实） | <1 GB |
| 空工程 Windows 包 | 280–500 MB | 未核实 | 未核实 |
| 空工程 Android APK | 75 MB 下载/196 MB 安装 | 30–50 MB | 30–60 MB |
| 增量编译 | 15–60 s；5.5→5.6 曾回归 104s→925s | C# 3–10 s | 即时（0.31s） |
| 编辑器内存 | 官方建议 32 GB RAM | 常见 16 GB | 8 GB 可用 |
| 派生数据 | 1GB 工程可膨胀至 70GB（Binaries+Intermediate） | 小 | 极小 |

**结论：UE 的重主要在开发机侧（安装/编译/中间文件），运行时基线可接受（PC 约 300–500 MB，移动 75–200 MB）。**

**开源库独立性**：
- **MetaHuman 5.8 MIT 开源（OpenRigLogic）= 真正独立轻量**：RigLogic+DNA 两库纯 C++，带 Python 绑定，官方明确可脱离 UE 在第三方工具/Unity/自研渲染器中求值绑定，不依赖引擎。但只覆盖"绑定求值"——不含 Groom 发丝、蒙皮网格、材质、角色资产本体（角色仍受 Epic 内容许可）。→ 省掉 Rig 工作量，不省美术工作量。
- XScene（UE 3DGS 插件）是 UE 插件而非独立库；>1000 万 splat 有 VRAM 瓶颈——这是"内容重"，非引擎重。

**裁剪可行性**：官方支持插件禁用/内容剥离/死代码消除（空包 500→280MB，移动可压至 ~100MB）；**任意裁引擎模块无干净方案**（社区多轮求证，Epic 不支持），"只留渲染+MetaHuman"不成立。正确减重姿势：UBA 分布式编译 + SSD/内存投入 + 内容治理。

**现场部署**：PCVR 点位不受包体影响，瓶颈在单机配置（MetaHuman+Lumen 建议 12–16GB VRAM）；CloudXR 边缘方案门槛 = RTX 6000 Ada 级 GPU + 下行 200Mbps + 抖动 <10ms，每点位一台专业服务器——成本高，初代不建议。

## 二、AI 生成式控制引擎：Godot 是唯一选择吗？

**不是唯一，但分三档**。判据三条：AI 能生成代码 → 有运行时执行环境 → 能运行中改场景。

| 引擎 | 运行时代码注入 | 说明 |
|---|---|---|
| Web（Three.js/Babylon/PlayCanvas） | ✅ 最顺滑 | LLM 生成 JS 即时运行；3DGS 全支持；写实=中近景照片级，无 Nanite/Lumen |
| Godot 4.x | ✅ 成本最低的原生引擎 | `GDScript.new()+set_source_code()+reload()` 热载；MIT |
| Unity 6 | ⚠️ 仅实验包+dev build | 发布包（IL2CPP）不可运行时注入代码 |
| UE 5 | ❌ | Python 仅编辑器期；蓝图需预编译；cooked 包不可 |

**MCP 生态（AI→引擎控制协议，2026-11）**：unity-mcp 13.6k★（47 工具）> godot-mcp 6.7k★ > unreal-engine-mcp 1.1k★（仅编辑器）。学术佐证：GARP 论文在 Godot 内跑 3B 本地模型实时生成式 NPC 全离线闭环。

**对本项目的关键洞察**：文旅"写实"本质是**实景扫描重建（3DGS）**，不依赖引擎内置 Nanite/Lumen。3DGS 环境 + Godot 做数字人/交互/前向渲染 = 恰好绕开 Godot 短板；MetaHuman 资产可经 DNA/glTF 管线导出给 Godot 驱动（OpenRigLogic MIT 求值）。高保真特写可 UE Pixel Streaming 旁路，混合架构优于单引擎妥协。

## 三、"写实略逊 UE 但轻量很多"的 C++ 引擎找到了

| 项目 | 许可 | 定位 | 写实度 | 轻量 | AI 可编程 | 活跃 |
|---|---|---|---|---|---|---|
| **O3DE**（Amazon） | Apache-2.0 | 全功能引擎 | Atom PBR 接近 UE，无 Nanite/Lumen | ❌ GB 级 | Lua 运行时热更 | 9,971★，2025 下载 +87.8% |
| **Stride** | MIT | C# 引擎 | PBR+光探针，中上 | 中 | C# 运行时（热编译未核实） | 7,985★ |
| **Filament**（Google） | Apache-2.0 | PBR **渲染器库** | 移动端顶级 PBR，无场景 GI | ✅ 最像你印象中的那个 | ❌ 需自建引擎层 | 20,810★ |
| **Bevy**（Rust） | MIT/Apache | 引擎 | 0.20 Solari 实时路径追踪+DLSS-RR | 中 | 编译型无热载 | 50,205★ 极活跃 |
| bgfx / Diligent / Ogre-Next | 开源 | 渲染层 | 需自建 | ✅ | ❌ | 一般 |

你印象中最可能是 **Filament**（轻量 PBR 库）或 **O3DE**（全功能但并不轻）。若要"写实+轻量+可 AI 控制"三者兼得：**Godot + 3DGS** 是现成组合，PlayCanvas 次之（全链 MIT，Web 分发）。

## 综合建议（架构影响）

三层引擎矩阵：
1. **UE 5.8 旗舰端**（不变）：写实特写、体验店 PCVR——重的是开发流程，运行时可接受。
2. **Unity 6.3 移动/眼镜端**（不变）：AR 设备硬约束。
3. **新增 Godot 生成式试验线**（低成本）：验证"AI 实时生成场景/剧情/动作"闭环（MCP + GDScript 热载 + 3DGS），这直接命中你产品定义中"根据游客交互生成式产生三维场景、动作交互"的核心能力——UE/Unity 都做不到运行时生成代码。
4. WebXR 仍为引流端。

未核实项：Unity 6.x 安装体积；Falcor 许可；Stride 运行时热编译；Plasma/Lumix 活跃度；Groom 是否纳入 MetaHuman Devkit 后续版本。

## 主要来源

techspot.com（UE 体积）；forums.unrealengine.com（工程膨胀/编译回归/裁剪求证/MetaHuman 5.8 公告）；dev.epicgames.com（Android 体积/编辑器 Python/CloudXR 前置）；epicgames.github.io/OpenRigLogic（MIT 独立性）；docs.unity3d.com（Hot Reload 0.6 实验包）；flockbay/chatforest.com（MCP 生态对比）；arxiv.org 2611.11064（GARP）；arxiv.org 2609.33678（SWE-Game）；o3de.org；stride3d.net；bevy.org；hysenlabs.com（Filament）；playcanvas.com。
