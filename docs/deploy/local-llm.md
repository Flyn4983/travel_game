# 本地部署大模型 SOP（L1 目标机接入指南）

> 决策背景（2026-12-05 用户指示）：API key 相关工作未来采用本地部署大模型方式。
> 架构已预留：`openai_compat` 后端与 Ollama/vLLM/LM Studio 全兼容（OpenAI Chat Completions 协议），**服务端代码零改动，只改 config.json**。
> 输出契约与后端无关：`server/llm_contract.py` 定义的结构化 JSON（reply/emotion/action_hint/scene_recipe）对云端与本地模型统一生效。

## 一、可行性结论（2026-12-05 评估）

| 环境 | 结论 | 说明 |
|---|---|---|
| 开发机 GTX 1650 Ti 4G | ❌ | 4G 显存跑不动实用级模型；CPU 推理 4B 约 2-5 tok/s，仅够调试链路 |
| 目标机 24G 显存（RTX 4090/5090 级） | ✅ 推荐 | Qwen3-8B Q4 量化：对话质量良好，延迟 30-80ms/首 token |
| 目标机 12-16G 显存 | ⚠️ 可用 | Qwen3-4B Q4：质量打折，现场讲解够用 |
| 端侧 NPU（眼镜/手机） | ⚠️ 有限 | Qwen3-1.7B 级，仅简单指令理解 |

## 二、目标机接入步骤（Ollama，最简路径）

```bash
# 1. 安装 Ollama（Windows/Linux 均有安装包）：https://ollama.com/download
# 2. 拉模型（按显存选择其一）
ollama pull qwen3:8b        # 24G 显存推荐，约 5GB
ollama pull qwen3:4b        # 12-16G 显存，约 2.6GB
# 3. 启动服务（默认监听 11434，OpenAI 兼容路径 /v1/chat/completions）
ollama serve
```

`server/config.json` 修改（其余零改动）：

```json
{
  "llm": {
    "backend": "openai_compat",
    "base_url": "http://<目标机IP>:11434/v1",
    "model": "qwen3:8b",
    "api_key": ""
  }
}
```

验证：`python server/test_contract.py` + `python server/test_ws_client.py`（全绿即接通）。

## 三、可选进阶

- **vLLM**（高并发现场多游客场景）：`vllm serve Qwen/Qwen3-8B --port 8000`，base_url 改 `http://<IP>:8000/v1`
- **结构化输出加固**：Ollama 支持 `format: json` 参数，可在 `backends/llm.py` 请求体中加 `"format": "json"`（vLLM 用 `guided_json`）——降低解析失败率，llm_contract 的容错解析已兜底
- **离线内网部署**：目标机不联外网即可运行（模型权重本地化），符合景区数据安全要求

## 四、延迟预估与目标（<1.5s 端到端）

| 环节 | 预估 | 备注 |
|---|---|---|
| 本地 LLM 首 token（8B Q4/24G） | 0.3-0.8s | 视 prompt 长度 |
| 完整回复生成（4 句内） | 1-3s | 流式可降低感知延迟 |
| TTS（CosyVoice2 本地） | 0.5-1s | M2 阶段实测 |
| 优化手段 | — | 流式输出 + 分句 TTS + 回复长度约束（prompt 已限 4 句） |

## 五、责任边界

- 契约（server/llm_contract.py）与提示词（director/quest.py + llm_contract.py）不变——换模型只动 config
- 史实保护回归：`server/test_contract.py` ⑤（穿透清单 24 条，接入任何新模型必须全绿）
- MockLLM 永远保留：模型不可用时的兜底应答（知识域外不编造）
