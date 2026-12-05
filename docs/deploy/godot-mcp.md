# godot-mcp 接入指南（G2.3）

> 选型：KeeVeeG/godot-mcp v1.1.0（GDScript 版，无 C#/NuGet 依赖，实测 Godot 4.7 兼容：
> 41 命令模块 / 385 工具注册成功）。测试工程：`client-godot-mcp/`（与主运行时客户端隔离）。

## 架构

```
MCP 宿主（Trae/Claude Desktop/Codex）
   ↕ stdio (MCP 协议)
godot-mcp-server（npm，Node）
   ↕ 本地 IPC（端口 6505-6514）
Godot 编辑器插件 addons/godot_mcp（385 工具：创建节点/写脚本/跑场景/读错误…）
```

## 接入步骤

1. 插件已装在 `client-godot-mcp/`（Godot 编辑器打开该工程即自动激活，扫描端口 6505-6514）
2. 安装 MCP server：`npm i -g godot-mcp-server`（或 npx 直跑）
3. Trae/宿主 MCP 配置（`~/.trae-cn/mcp.json` 或项目 `.trae/mcp.json`）：

```json
{
  "mcpServers": {
    "godot": {
      "command": "npx",
      "args": ["-y", "godot-mcp-server"],
      "env": { "GODOT_PROJECT_PATH": "c:/Users/flyn4/Desktop/project/travel_game/client-godot-mcp" }
    }
  }
}
```

4. 编辑器保持打开 → MCP 宿主即可调用 385 个工具（创建节点/改脚本/运行场景/读取报错）

## 用途与边界

- **用途**：AI 通过 MCP 操作编辑器做"生成式开发"（对齐 research 05 生成式三路线之一）
- **边界**：MCP 操作的是**编辑器与磁盘工程**（开发时），运行时热载走 `code.gen` 协议（server/code_safety.py + 客户端 GeneratedCodeSafety 双重校验）——两条生成式路线并行，边界清晰
- 主工程 client-godot 不装 MCP 插件：运行时客户端不应带编辑器工具链
