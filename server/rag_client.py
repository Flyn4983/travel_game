"""可插拔检索后端（M1.5 后半 RAGFlow 接入）。

设计原则（与 LLM/ASR/TTS 同模式，铁律 7 平台化）：
- none：不启用检索（默认，向后兼容）；
- local：本机检索闭环——摄取场景包 knowledge/ 文档 + lorebook approved 条目，
  中文 bigram 关键词评分，无需外部依赖（本机无 Docker/16GB 内存，RAGFlow 全家桶不可行）；
- ragflow：真 RAGFlow HTTP API（/api/v1/retrieval），部署到服务器后
  改 config.json 的 base_url/api_key/dataset_ids 即切换，代码零改动。

知识来源规范（knowledge/ 目录，多源文档）：
  server/scenarios/<site_id>/knowledge/*.md|*.txt
  文档头部 front-matter（人工审核闸门，铁律：draft 不可检索）：
    ---
    title: 文档标题
    layer: fact          # fact 史实 | legend 传说 | ops 运营
    status: approved     # draft 待审 | approved 已审（approved 必须有 reviewer）
    source: 出处
    reviewer: 审核人      # approved 时必填
    ---
"""
import os
import re
import glob
import json
import urllib.request
from typing import Dict, List, Optional

SCENARIOS_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "scenarios")

VALID_LAYERS = ("fact", "legend", "ops")
VALID_STATUS = ("draft", "approved")


class BaseRetriever:
    def search(self, query: str, layers: Optional[List[str]] = None,
               top_k: int = 3) -> List[Dict]:
        """返回 [{text, title, layer, source, score}]，无命中返回空列表。"""
        raise NotImplementedError


class NoneRetriever(BaseRetriever):
    """不启用检索（backend=none）。"""

    def search(self, query, layers=None, top_k=3):
        return []


def _parse_front_matter(raw: str, path: str) -> Dict:
    """解析文档头 front-matter（--- 包裹的 key: value），正文为 text 字段。"""
    m = re.match(r"\s*---\s*\n(.*?)\n\s*---\s*\n?(.*)", raw, re.S)
    if not m:
        raise ValueError(f"{path}: 缺少 front-matter（--- title/layer/status ---）")
    meta = {}
    for line in m.group(1).splitlines():
        if ":" in line:
            k, _, v = line.partition(":")
            meta[k.strip()] = v.strip()
    for key in ("title", "layer", "status", "source"):
        if not meta.get(key):
            raise ValueError(f"{path}: front-matter 缺少 {key}")
    if meta["layer"] not in VALID_LAYERS:
        raise ValueError(f"{path}: layer 非法（{meta['layer']}，应为 fact/legend/ops）")
    if meta["status"] not in VALID_STATUS:
        raise ValueError(f"{path}: status 非法（{meta['status']}，应为 draft/approved）")
    if meta["status"] == "approved" and not meta.get("reviewer"):
        raise ValueError(f"{path}: approved 缺少 reviewer（人工审核闸门）")
    meta["text"] = m.group(2).strip()
    return meta


def _tokens(s: str) -> List[str]:
    """中文 bigram + 英文/数字词。"""
    s = re.sub(r"[^\w\u4e00-\u9fff]+", " ", s.lower())
    out = []
    for w in s.split():
        if re.search(r"[\u4e00-\u9fff]", w):
            out.extend(w[i:i + 2] for i in range(len(w) - 1))
        else:
            out.append(w)
    return out


class LocalRetriever(BaseRetriever):
    """本机检索：knowledge/ 文档 + lorebook approved 条目，关键词评分。"""

    def __init__(self, scenario_id: str):
        self.chunks: List[Dict] = []
        self._ingest_knowledge(scenario_id)
        self._ingest_lorebook(scenario_id)

    def _ingest_knowledge(self, scenario_id: str):
        kdir = os.path.join(SCENARIOS_DIR, scenario_id, "knowledge")
        paths = glob.glob(os.path.join(kdir, "*.md")) + glob.glob(os.path.join(kdir, "*.txt"))
        for p in sorted(paths):
            with open(p, "r", encoding="utf-8-sig") as f:
                meta = _parse_front_matter(f.read(), p)
            meta["path"] = os.path.basename(p)
            self.chunks.append(meta)

    def _ingest_lorebook(self, scenario_id: str):
        lb_path = os.path.join(SCENARIOS_DIR, scenario_id, "lorebook.json")
        if not os.path.exists(lb_path):
            return
        with open(lb_path, "r", encoding="utf-8") as f:
            entries = json.load(f).get("entries", [])
        for e in entries:
            self.chunks.append({
                "title": e.get("id", ""), "layer": e.get("layer", "fact"),
                "status": e.get("status", "draft"), "source": e.get("source", ""),
                "reviewer": e.get("reviewer", ""), "text": e.get("content", ""),
                "path": "lorebook.json",
            })

    def search(self, query, layers=None, top_k=3):
        """layer 过滤 + status=approved 审核闸门，bigram 命中评分（标题权重 x2）。"""
        pool = [c for c in self.chunks
                if c["status"] == "approved"
                and (not layers or c["layer"] in layers)]
        q_tokens = set(_tokens(query))
        if not q_tokens:
            return []
        scored = []
        for c in pool:
            title_t = set(_tokens(c.get("title", "")))
            text_t = set(_tokens(c.get("text", "")))
            score = len(q_tokens & title_t) * 2 + len(q_tokens & text_t)
            if score > 0:
                scored.append({**{k: c[k] for k in ("text", "title", "layer", "source")},
                               "score": score})
        scored.sort(key=lambda x: -x["score"])
        return scored[:top_k]


class RagFlowRetriever(BaseRetriever):
    """真 RAGFlow HTTP 检索（部署在服务器；本机只发请求，无依赖）。
    文档：https://ragflow.io/docs/dev/http_api_reference → POST /api/v1/retrieval"""

    def __init__(self, base_url: str, api_key: str, dataset_ids: List[str],
                 top_k: int = 3, similarity_threshold: float = 0.2):
        self.base_url = base_url.rstrip("/")
        self.api_key = api_key
        self.dataset_ids = dataset_ids
        self.top_k = top_k
        self.similarity_threshold = similarity_threshold

    def search(self, query, layers=None, top_k=None):
        body = json.dumps({
            "question": query,
            "dataset_ids": self.dataset_ids,
            "top_k": top_k or self.top_k,
            "similarity_threshold": self.similarity_threshold,
        }).encode("utf-8")
        req = urllib.request.Request(
            f"{self.base_url}/api/v1/retrieval", data=body, method="POST",
            headers={"Content-Type": "application/json",
                     "Authorization": f"Bearer {self.api_key}"})
        with urllib.request.urlopen(req, timeout=10) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        out = []
        for c in (data.get("data") or {}).get("chunks", []):
            chunk = {
                "text": c.get("content", c.get("content_with_weight", "")),
                "title": c.get("document_keyword", c.get("docnm_kwd", "")),
                # RAGFlow 原生无 layer 概念：建 dataset 按 fact/legend/ops 划分，
                # 或在文档元数据带 layer 字段，这里尽量透传
                "layer": c.get("layer", "fact"),
                "source": c.get("document_id", "ragflow"),
            }
            if layers and chunk["layer"] not in layers:
                continue
            out.append(chunk)
        return out


def create_rag(rag_cfg, scenario_id: str) -> BaseRetriever:
    """工厂：config.json rag.backend 决定后端（none/local/ragflow）。"""
    backend = getattr(rag_cfg, "backend", "none")
    if backend == "none":
        return NoneRetriever()
    if backend == "local":
        r = LocalRetriever(scenario_id)
        draft = [c["path"] for c in r.chunks if c["status"] != "approved"]
        if draft:
            print(f"[rag] 审核闸门：{len(draft)} 个待审文档不参与检索（{scenario_id}）：{draft}")
        return r
    if backend == "ragflow":
        return RagFlowRetriever(rag_cfg.base_url, rag_cfg.api_key,
                                rag_cfg.dataset_ids, rag_cfg.top_k)
    raise ValueError(f"rag.backend 非法: {backend}（应为 none/local/ragflow）")
