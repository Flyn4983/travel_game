# 新景点接入 SOP（P1/M1.5）

> 目标：录入资源即可生成专属服务（铁律 7）。新景点 = 复制模板 → 填内容 → 过校验 → 全链路可用，**运行时零代码改动**。

## 一、三文件结构（复制 `server/scenarios/_template/` 为 `scenarios/<site_id>/`）

| 文件 | 作用 | 必需性 |
|---|---|---|
| `pack.json` | 运行时核心：NPC、知识三层、意图、剧情状态机、mock 应答、场景配方 | 必需 |
| `persona.json` | 数字人设（对齐 SillyTavern Character Card V3 spec），供数字人管线/生态复用 | 可选（推荐） |
| `lorebook.json` | 知识条目分层+审核（M1.5/RAGFlow 前置），供检索过滤与审核闸门 | 可选（推荐） |
| `knowledge/` | 多源知识文档目录（M1.5-R），*.md/*.txt 带 front-matter，进检索池 | 可选（推荐） |

向后兼容：只有 pack.json 也能跑；`_` 开头目录不作为景点加载。

## 一.5、knowledge/ 知识文档规范（M1.5-R）

每篇文档头部用 front-matter 声明元数据，**status=draft 时不可检索（审核闸门）**：

```markdown
---
title: 文档标题
layer: fact          # fact 史实 | legend 传说 | ops 运营
status: approved     # draft 待审 | approved 已审（approved 必须填 reviewer）
source: 出处
reviewer: 审核人
---
正文（一事一篇、短段落，检索按中文关键词评分）
```

- 检索后端可插拔（config.json `rag.backend`）：`none`（默认）/ `local`（本机 bigram 评分检索）/ `ragflow`（服务器 RAGFlow `/api/v1/retrieval`，改 base_url/api_key/dataset_ids 即切换）
- lorebook approved 条目自动并入检索池，与 knowledge/ 文档同池评分
- 命中知识注入 system prompt 并随 npc.reply 下发 `sources`（引用追溯，客户端可展示）

## 二、内容填写要点（防史实风险）

1. **knowledge.fact**：只写有出处的史实，逐条列出（出处写进 lorebook.source）
2. **knowledge.legend**：传说/演绎，NPC 引用前必须声明待考（提示词已强制）
3. **knowledge.forbidden**：禁答项 = 编造数字/年份/人名、无据细节、安全红线、诱导确认
4. **lorebook 三层**：`fact` 史实 / `legend` 传说 / `ops` 运营（开放时间票价等）；`status`：draft →（审核人填 `reviewer`）→ approved
5. **一致性**：persona.data.name 必须等于 pack.npc.name（校验器在 test_smoke 断言）

## 三、验收清单（一条命令）

```bash
cd server && python test_smoke.py && python test_contract.py
```

- [ ] `list_scenarios()` 出现新景点（pack.json 校验通过）
- [ ] persona/lorebook 校验通过（spec=chara_card_v3、layer/status/reviewer 合法）
- [ ] `test_contract.py`：结构化 prompt 注入人设与禁止项、穿透清单兜底不编造
- [ ] 手工冒烟：`python cli_demo.py --scenario <site_id>` 走一遍 讲解→探索→告别
- [ ] （可选）GUI 验证：启动 server + `Godot --path client-godot`，切换场景对话

## 四、已有示例

- `terracotta/`（兵马俑·阿荆）、`zhaozhou_bridge/`（赵州桥·李春）、`met_lion_sallet/`（大都会狮头盔·莱昂内，含 scene_gen 配方与 code_gen 生成代码）——迁移后均带 persona+lorebook，可作参考。
