# 交接说明（HANDOFF）——2026-12-05 换机开发

> 面向：在另一台电脑上接手本项目的开发者（或 AI 助手）。
> 阅读顺序：本文档 → docs/IRON_RULES.md → docs/devlog/2026-12-05.md（当天 15 轮日志）→ docs/plan/01-执行路线.md。

## 一、项目一句话

文旅实景 XR 生成式数字人交互游戏**平台**：录入景点资源（场景包）即生成专属对话/剧情/实景服务。当前已完成"智能服务闭环 + Godot 生成式试验线"全链路可演示。

## 二、换机快速开始（15 分钟）

```bash
# 1. 克隆（资产含 LFS 时需先装 git-lfs）
git clone https://github.com/Flyn4983/travel_game
cd travel_game

# 2. Python 环境：需 3.9+（server 无重型依赖）
pip install websockets httpx

# 3. Godot 4.7.2 便携版（去 godotengine.org 下载，无需安装）
#    注意把 exe 放进一个文件夹再使用（GitHub 有同名文件夹坑）
#    网页/GUI 版: Godot_v4.7.2-stable_win64.exe
#    控制台版(看日志): Godot_v4.7.2-stable_win64_console.exe

# 4. 冒烟验证（一条命令，应全绿）
cd server && python test_smoke.py && python test_contract.py && python test_code_safety.py

# 5. 跑起来看效果
python ws_server.py        # 终端 1（默认 mock 模式，无需任何 key）
Godot_v4.7.2-stable_win64.exe --path client-godot -- demo   # 终端 2
#   或打开编辑器直接 F5。demo 自动演示：对话→情绪表情→3DGS 实景→AI 生成代码工坊
```

## 三、当前状态（截至 commit e61ee23）

| 批次 | 内容 | 状态 |
|---|---|---|
| M0/M1 | 调研、平台化智能服务闭环（WS 协议、场景包驱动） | ✅ |
| G1 | 情绪→表情（数字人与 3DGS 同框，三情绪截图验收） | ✅ |
| G2 | code.gen 协议 + 双端安全校验 + godot-mcp(385 工具) | ✅ |
| P1 | pack 规范 v2（persona CC V3 + lorebook 审核闸门）+ 模板包 + SOP | ✅ |
| L1b | 本地大模型接通 | ⏸ **等目标机 GPU**（12G 起步/24G 推荐，SOP: docs/deploy/local-llm.md） |
| U1 | UE5 旗舰端 | ⏸ **等装机决策**（30-40GB） |
| M1.5 后半 | RAGFlow 知识库接入 | ⏸ 本机可做 |

**仓库结构**：`server/`（Python 智能层）· `client-godot/`（Godot 客户端+3DGS+数字人）· `client-godot-3dgs/`（3DGS 插件验证工程）· `client-godot-mcp/`（godot-mcp 测试工程）· `client-ue5/` `client-unity/`（未开工）· `docs/`（调研/架构/计划/日志）· `server/scenarios/`（三场景包 + _template 模板）。

## 四、关键机制（接手前必懂）

1. **平台化铁律**：景点内容全在 `server/scenarios/<site_id>/`（pack.json 必需 + persona.json/lorebook.json 可选），运行时零硬编码。新景点照 docs/新景点接入SOP.md 复制 _template。
2. **WS 协议**（server/ws_server.py ↔ client-godot/main.gd）：session.start / scenario.select / text.in / npc.reply / quest.update / scene.cmd（生成式场景配方）/ **code.gen**（AI 生成代码热载）/ error。音频帧二进制（M2 规范化）。
3. **LLM 输出契约**（server/llm_contract.py）：`{reply, emotion, action_hint, scene_recipe}` 结构化 JSON + 容错解析。云端 API 与本地 Ollama 同协议——接模型只改 config.json 的 base_url（docs/deploy/local-llm.md）。
4. **生成代码双端安全校验**：server/code_safety.py + client-godot/runtime/code_safety.gd 镜像，黑名单禁 IO/OS/网络/脚本再入。LLM 直出代码必须过校验。
5. **测试体系**：test_smoke / test_contract（含 24 条史实穿透清单）/ test_code_safety / test_ws_client（需先启 server）/ client-godot/tests/ws_e2e.gd（Godot headless 跑，需先启 server）。**任何改动跑全量；接新模型必须过史实穿透。**

## 五、前人踩过的坑（省你半天）

- **8765 端口残留**：启 server 前必查 `netstat -ano | findstr :8765`，必须确认无 LISTENING 再启动，否则新代码测试打到旧进程（本项目踩过 4 次）。
- **Godot 新增 class_name** 后必须跑一次 `--import` 重扫全局类缓存，否则运行时"未声明"报错。
- **GLB 含 KHR_mesh_quantization** Godot 导入器静默失败——用 `npx @glstf-transform/cli dequantize` 处理。
- **PowerShell**：findstr 管道 exit code 1 是"无匹配"不是错误；变量 `$` 前缀可能被环境剥离，复杂命令先写临时 ps1。
- **后台任务通知会丢**：重要长任务用前台或读 output.log 确认。
- **Git 提交**：`git -c user.name="Flyn4983" -c user.email="Flyn4983@users.noreply.github.com" commit ...`（或在新机配好全局）；大文件走 LFS，Godot .godot/ 缓存与 demo 截图已 ignore，勿提交。

## 六、下一步建议顺序

1. **本机立即可做**：M1.5 后半 RAGFlow 接入（knowledge/ 摄取 + chunk 审核，复用 lorebook 契约）
2. **等硬件**：目标机 GPU 到位 → L1b（十分钟接通，跑史实穿透回归）；UE5 决策 → U1
3. **演示准备**：GUI demo 是现成演示脚本（`-- demo` 全自动）；如需给外部演示建议录屏备份
