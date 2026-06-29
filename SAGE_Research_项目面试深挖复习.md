# SAGE Research 项目面试深挖复习

> 适用场景：技术面试中围绕“你在项目中遇到的难点是什么、怎么解决、为什么这样设计、如果上线怎么优化”进行深挖。  
> 复习原则：不要只背功能点，要按“业务目标 -> 架构拆解 -> 核心实现 -> 难点取舍 -> 风险改进”回答。

## 1. 项目一句话

SAGE Research 是一个面向学术和技术调研场景的多 Agent 深度研究系统，用户输入一个研究问题后，系统先判断问题是否清晰，再由 Supervisor 拆解子问题，多个 Researcher 并行调用搜索、论文、GitHub、RAG 等工具收集证据，Supervisor 按质量标准审查并触发重试或重规划，最后 Writer 合成带引用的 Markdown 报告，并支持保存回本地知识库供后续检索。

一句话强调点：

- 不是普通搜索应用，而是“检索 + 多 Agent 协作 + 质量审查 + RAG 知识沉淀”的研究流水线。
- 不是单纯调用大模型，而是把模型放进了可控的工程流程里：工具白名单、结构化输出、SSE 进度流、上下文压缩、引用重排、失败降级。
- 项目形态是 Python FastAPI 后端 + LangGraph 编排 + MCP 工具生态 + Next.js 前端。

## 2. 30 秒项目介绍口径

我做的是一个多 Agent 文献研究系统，核心目标是把用户的模糊研究问题变成一篇有来源、有引用、结构化的研究报告。系统入口会先用 Clarifier 判断问题是否足够清晰，不清晰就让用户选择研究方向；清晰后进入 LangGraph 编排的流水线。Supervisor 会把研究 brief 拆成 3 到 5 个相互独立的子问题，Researcher 以 ReAct 方式调用本地 RAG、Web Search、arXiv、Google Scholar、网页抓取和 GitHub 搜索工具，最后由 Supervisor 根据相关性、深度、引用、来源多样性、完整性进行审查。通过的结果交给 Writer 合成报告，不通过的会 retry 或 replan。

这个项目最难的不是调通一个 LLM API，而是把 Agent 的不确定性压到工程可控范围内。我主要从三方面解决：第一，用结构化 schema 和 LangGraph 状态图约束 Agent 流程；第二，用 MCP 工具适配、搜索 fallback、工具异常重试、文本工具调用 fallback 提升稳定性；第三，用 token 预算、旧工具结果压缩、长网页 denoise 和引用重排保证长流程可持续运行。

## 3. 2 分钟深度介绍口径

这个项目可以分成五层。

第一层是入口和交互层。后端 FastAPI 暴露 `/api/clarify`、`/api/research`、`/api/library` 等接口，研究过程通过 SSE 输出 `plan`、`research`、`review`、`write`、`stats`、`error` 事件。前端 Next.js 维护 `input -> clarify -> researching -> report` 的页面阶段状态，并把 SSE 事件渲染成时间线。

第二层是编排层。`Orchestrator` 负责初始化 LLMClient、ContextBuilder、RAG Pipeline、MCP clients 和 ToolRegistry，然后把 Supervisor、Researcher 工厂和 Writer 注入到 `build_graph` 里。图状态里保留 `sub_questions`、`approved_pairs`、`pending_review_pairs`、`retry_items`、`review_summary` 和 `tool_call_counts`。审查路由会根据 `approved/retry/revise` 决定进入写作、重试研究还是重新规划。

第三层是 Agent 层。Clarifier 负责把模糊 query 变成研究 brief；Supervisor 用 function calling 生成子问题和结构化审查结果；Researcher 是一个 ReAct 循环，最多执行 `max_steps` 次工具调用，若模型不返回标准 tool_call，还会尝试从文本中解析工具调用；Writer 负责合并多个研究笔记，统一引用编号，去重来源并生成最终报告。

第四层是工具和知识层。工具统一继承 BaseTool 并生成 OpenAI function schema。MCP 工具通过 `mcp__server__tool` 方式加前缀，避免不同服务工具名冲突。搜索工具把 Brave 和 Tavily 封装成统一 `search`，Brave 失败或为空时 fallback 到 Tavily。本地 RAG 采用 chunk -> embedding -> BM25 + cosine 双路召回 -> RRF 融合 -> CrossEncoder rerank，兼顾关键词匹配和语义匹配。

第五层是工程可靠性。LLMClient 按模型前缀路由 DeepSeek、GLM、Gemini、OpenAI、Qwen，并单独适配 Claude 的 Anthropic 消息格式。MCP client 独立后台线程维护 stdio session，并对 `already borrowed` 这类并发错误做重试。ContextBuilder 按 token 预算构造上下文，工具结果过长会截断，网页抓取结果会 denoise，旧工具轮次会批量压缩。这样长链路不会轻易因为上下文爆炸、工具不稳定或引用混乱而失控。

## 4. 项目主链路源码证据

| 模块 | 代码位置 | 面试中怎么讲 |
|---|---|---|
| CLI 入口 | `main.py:25` | 命令行模式读取 query，先 Clarifier，再 Orchestrator 跑完整研究流。 |
| FastAPI 入口 | `sage_research/api/app.py:34` | lifespan 初始化 Orchestrator、Clarifier、LibraryManager，避免每个请求重复加载重资源。 |
| SSE 研究接口 | `sage_research/api/app.py:63`、`sage_research/api/app.py:132` | `/api/research` 返回 StreamingResponse，把 LangGraph 节点输出转换成前端事件。 |
| 总装配 | `sage_research/orchestrator.py:15` | 初始化 LLM、上下文、RAG、MCP、工具注册表和 Agent。 |
| LangGraph 状态图 | `sage_research/graph/graph_builder.py:48` | 定义 plan、research、review、write 节点和条件路由。 |
| 审查路由 | `sage_research/graph/graph_builder.py:73` | 根据最大轮数、全部通过、retry、revise、missing_dimensions 控制流转。 |
| Supervisor | `sage_research/agents/supervisor.py:55` | 负责 plan 和 review，用结构化输出控制质量。 |
| Researcher | `sage_research/agents/researcher.py:27` | ReAct 工具调用、fallback、压缩、denoise、max_steps 强制总结。 |
| Writer | `sage_research/agents/writer.py:13` | 合成报告、引用去重、引用顺序重排。 |
| RAG Pipeline | `sage_research/rag/pipeline.py:65` | 文档入库、检索、搜索结果沉淀。 |
| 混合检索 | `sage_research/rag/vector_store.py:52` | BM25 和向量余弦召回，再用 RRF 合并。 |
| CrossEncoder 重排 | `sage_research/rag/reranker.py:4` | 对候选 chunk 做 query-chunk pairwise rerank。 |
| MCP 客户端 | `sage_research/mcp/client.py:35` | 后台线程管理 MCP stdio session，对调用异常做重试。 |
| MCP 工具适配 | `sage_research/mcp/tool_adapter.py:8` | 把 MCP 工具转成系统内部 BaseTool。 |
| 搜索 fallback | `sage_research/search/search_tool.py:10` | 对外统一为 `search`，内部优先 Brave，失败后 Tavily。 |
| 前端 API | `web/lib/api.ts:108` | `startResearch` 读取 SSE stream 并解析事件块。 |
| 前端时间线 | `web/components/ResearchProgress.tsx:52` | 根据 plan/research/review/write/stats 更新研究进度 UI。 |
| 报告渲染 | `web/components/ReportView.tsx:40` | 解析 Sources，生成引用锚点，支持打印 PDF 和保存报告。 |
| 文献库 | `sage_research/library/library_manager.py:33` | ingest、dedup、overwrite、delete，并同步 vector store 和 index。 |

## 5. 架构图口径

```text
用户问题
  |
  v
Clarifier
  |-- 不清晰 -> 返回建议方向 -> 用户补充 -> refine 成 research brief
  |
  v
Orchestrator
  |-- 初始化 LLMClient / RAG Pipeline / MCP Clients / ToolRegistry / ContextBuilder
  |
  v
LangGraph
  |
  +-- plan_node: Supervisor 拆解 3-5 个子问题
  |
  +-- research_node: 并行 Researcher ReAct 工具调用
  |
  +-- review_node: Supervisor 质量审查
  |       |-- approved -> 进入 Writer
  |       |-- retry    -> 带反馈重跑 Researcher
  |       |-- revise   -> 回到 plan_node 补充规划
  |
  +-- write_node: Writer 合成最终报告，并 add_text 写回 RAG
  |
  v
SSE 推送到前端时间线 + 报告展示 + 文献库保存
```

## 6. 核心难点一：多 Agent 结果质量不可控

### 面试官可能问

“多 Agent 听起来很炫，但多个 Agent 各搜各的，怎么保证最后报告不是拼凑、重复、跑题？”

### 回答逻辑

我把质量控制前置到编排层，而不是完全依赖最后 Writer 自己兜底。具体有三层约束。

第一层是规划约束。Supervisor 在 `plan()` 阶段不是直接列问题，而是先做维度分析，再输出 `SubQuestion(label, question, rationale)`。每个子问题要求自包含、独立、少重叠，避免 Researcher 拿到的信息不完整。

第二层是审查约束。Supervisor 的 `review()` 对每条 `(sub_question, note)` 做结构化审查，审查字段包括 relevance、depth、citations、sources、completeness，最后给出 `approved/retry/revise`。如果只是来源多样性不足但完整性够，可以放行；如果完整性、深度、引用不足就 retry；如果相关性错了或整体维度缺失就 revise 回规划。

第三层是图路由约束。`reviewer_route` 根据审查结果决定下一步：全部 approved 进入写作；只有 retry 就只重跑失败子问题；出现 missing_dimensions 或 revise 就重新规划。这样成本可控，不需要每轮全部重跑。

### 代码证据

- `SubQuestion`、`NoteReview`、`ReviewResult` 定义在 `sage_research/agents/supervisor.py:21`、`sage_research/agents/supervisor.py:27`、`sage_research/agents/supervisor.py:50`。
- `Supervisor.plan()` 在 `sage_research/agents/supervisor.py:163`，`Supervisor.review()` 在 `sage_research/agents/supervisor.py:218`。
- 条件路由在 `sage_research/graph/graph_builder.py:73`，retry 列表生成在 `sage_research/graph/graph_builder.py:133`。

### 可展开成 STAR

场景：早期 Agent 直接搜索再写报告，常见问题是子问题重叠、引用不足、网页摘要过浅，最后报告看起来完整但证据不稳。  
任务：把“报告质量”变成系统流程中的可检查状态。  
行动：引入 Supervisor 质量门，用结构化 schema 固化五个审查维度，并在 LangGraph 里把审查结果变成路由决策。  
结果：系统不再是一条线跑到底，而是能够在子问题层面局部 retry 或 replan，避免质量问题堆到最终报告阶段。

### 追问回答

Q：为什么不用一个 Agent 从头到尾做？  
A：一个 Agent 的上下文会越来越长，容易混淆不同研究维度，而且没有独立审查环节。拆成 Supervisor、Researcher、Writer 后，Researcher 专注证据收集，Supervisor 专注质量判断，Writer 专注合成。职责分离后更容易定位问题，也方便局部重试。

Q：为什么 retry 和 revise 要区分？  
A：retry 表示子问题方向是对的，只是证据深度、引用、来源或完整性不足，所以把 reviewer feedback 交给同类 Researcher 补搜即可。revise 表示问题本身拆错了或遗漏了研究维度，这时继续搜只会沿着错误方向投入成本，所以要回到 plan_node 重新规划。

Q：最大轮数为什么要限制？  
A：Agent 任务存在无限修补风险，尤其是开放研究问题。`max_rounds` 是工程熔断，超过后即使仍有瑕疵也进入写作，让系统给出可用但可能降级的结果，而不是卡死。

## 7. 核心难点二：工具调用和 MCP 生态不稳定

### 面试官可能问

“Agent 调工具经常失败，MCP 服务也可能不稳定，你怎么保证系统不崩？”

### 回答逻辑

我没有让模型直接面对一堆外部工具，而是做了统一工具抽象和多层容错。

第一，所有工具都继承 `BaseTool`，统一 `run_tool()` 和 `to_schema()`，对 LLM 暴露的是 OpenAI function schema。MCP 工具会通过 `MCPTool` 适配成内部工具，并用 `mcp__server__tool` 前缀命名，避免工具名冲突。

第二，搜索做了服务 fallback。对模型只暴露一个 `search`，底层优先 Brave。如果 Brave 异常或无结果，再用 Tavily。这样模型不会关心 provider 差异。

第三，MCP client 本身做了后台线程和重试。`MCPClient` 在独立线程里跑 asyncio loop 和 stdio session，主线程通过 queue 投递工具调用。对 `already borrowed` 这类并发借用错误，会按 attempt 重试。

第四，Researcher 对模型弱 function calling 也做了 fallback。如果 response 没有 tool_calls，但文本里出现 `tool_name({...})` 形式，会用正则解析成伪 tool call 继续执行，降低模型不稳定带来的失败率。

### 代码证据

- 工具基类和 schema 生成：`sage_research/tools/base_tool.py:14`、`sage_research/tools/base_tool.py:25`。
- 工具注册和白名单：`sage_research/tools/registry.py:8`、`configs/agents.json`。
- MCP 前缀适配：`sage_research/mcp/tool_adapter.py:8`、`sage_research/mcp/tool_adapter.py:40`。
- MCP 调用重试：`sage_research/mcp/client.py:97`。
- 搜索 fallback：`sage_research/search/search_tool.py:67`。
- Researcher 文本工具调用 fallback：`sage_research/agents/researcher.py:92`、`sage_research/agents/researcher.py:199`。

### 可展开成 STAR

场景：研究流程依赖多个外部数据源，任何一个搜索服务、论文工具、网页抓取工具失败都可能中断长链路。  
任务：让工具失败变成可恢复事件，而不是系统崩溃。  
行动：抽象 BaseTool、封装 SearchTool fallback、MCP 调用重试、Researcher 捕获 ToolCallError 并把错误作为 tool message 回写给模型。  
结果：即使部分工具失败，Agent 也能基于已有信息继续工作，前端最终会收到 error 或降级结果，而不是后端直接挂掉。

### 追问回答

Q：为什么 MCP 工具名要加 `mcp__server__tool` 前缀？  
A：不同 MCP server 可能有相同工具名，比如 search、fetch、read。加 server 前缀后既能避免注册冲突，也能让模型明确调用哪个工具。内部 `MCPTool` 保留 original_name，真正调用 MCP 时再映射回原工具名。

Q：SearchTool 为什么不直接把 Brave 和 Tavily 都暴露给模型？  
A：暴露太多相似工具会增加模型选择成本和出错概率。对模型来说只需要“搜索”语义，provider 选择和 fallback 是工程层职责。

Q：工具异常要不要重试所有错误？  
A：没有无脑重试。MCP client 对已知的 `already borrowed` 做重试，因为这是并发状态错误，短暂等待可能恢复。一般工具业务错误会抛 ToolCallError 或返回错误文本，让 Researcher 自己决定是否换工具或换查询。

## 8. 核心难点三：长流程上下文爆炸

### 面试官可能问

“多轮 ReAct 加网页抓取，token 很快爆掉，你怎么处理上下文？”

### 回答逻辑

上下文控制分为预算、压缩、截断、去噪四步。

第一，ContextBuilder 用 TokenCounter 估算 system prompt 和历史消息 token，预留 `reserve_ratio` 给模型输出。超过预算会触发 `summarize_all()`，把历史压缩成一条 summary。

第二，Researcher 每一步前调用 `compress_old_rounds()`，不是等爆了才压缩。它会保留最近工具轮次，把旧的长 tool result 批量压缩成最多 5 条关键发现。

第三，工具结果有硬截断。Researcher 里 `MAX_TOOL_RESULT_CHARS = 20000`，长网页抓取后还会 denoise，再限制到 `MAX_DENOISE_RESULT_CHARS = 10000`。

第四，Researcher 完成后会再调用 `_compress()` 把原始研究输出整理成干净研究笔记，去掉“我接下来要搜索”这类过程性废话，减轻 Supervisor 和 Writer 的输入压力。

### 代码证据

- Token 预算：`sage_research/context/context_builder.py:29`。
- 旧轮次压缩触发：`sage_research/context/context_builder.py:60`。
- 历史压缩实现：`sage_research/context/history_compactor.py:38`。
- 工具结果截断和 denoise：`sage_research/agents/researcher.py:174`、`sage_research/agents/researcher.py:180`、`sage_research/agents/researcher.py:233`。
- Researcher 输出压缩：`sage_research/agents/researcher.py:149`。

### 追问回答

Q：为什么不是直接丢弃旧 tool result？  
A：直接丢弃会让 Agent 忘记已经搜索过什么，容易重复调用工具。压缩保留了最多 5 条具体发现和来源 URL，既降低 token，又保留探索轨迹。

Q：压缩会不会丢失关键信息？  
A：会有信息损失，所以策略是只压缩旧轮次，保留最近一轮完整上下文；同时压缩 prompt 要求保留数字、名称、日期、机制、URL，尽量减少对后续决策有价值的信息丢失。

Q：为什么网页抓取要 denoise？  
A：网页工具返回内容常混有导航、广告、cookie、相关文章等噪声。直接塞给模型会浪费 token，并且让模型被无关内容干扰。denoise 是针对高成本长内容的清洗，不是对所有短结果都做，避免额外成本。

## 9. 核心难点四：RAG 检索质量

### 面试官可能问

“你这个 RAG 是怎么做的？为什么不是简单向量检索？”

### 回答逻辑

项目里的 RAG 是混合检索。文档入库时先读取 Markdown 文本，用 `TextChunker` 按递归分隔符切 chunk，默认 chunk_size 500、overlap 100。每个 chunk 计算 embedding，同时用 jieba 分词保存 tokens。

检索时，如果没有启用 MQE，就对 query 计算 embedding，然后同时跑 BM25 和 cosine search。BM25 擅长关键词和术语精确匹配，向量检索擅长语义近似。两路结果用类似 RRF 的方式融合：按排名给 `1/(k+i)` 分数，相同 chunk 累加。最后用 CrossEncoder 对候选 chunk 做重排，返回 top_k。

如果启用 MQE，会先用 LLM 把 query 拆成多个子查询，每个子查询单独召回，然后按 chunk key 聚合分数，再统一 rerank。

### 代码证据

- Chunker：`sage_research/rag/chunker.py:4`、`sage_research/rag/chunker.py:23`、`sage_research/rag/chunker.py:54`。
- Embedding：`sage_research/rag/embedding.py:11`。
- BM25 和 cosine：`sage_research/rag/vector_store.py:22`、`sage_research/rag/vector_store.py:41`。
- 混合检索：`sage_research/rag/vector_store.py:52`。
- Pipeline 检索和 rerank：`sage_research/rag/pipeline.py:118`。
- CrossEncoder：`sage_research/rag/reranker.py:4`。
- MQE：`sage_research/rag/mqe.py:28`。

### 追问回答

Q：BM25 和向量检索各自解决什么问题？  
A：BM25 对专有名词、缩写、公式名、论文名、API 名称这类精确词很好，但对同义表达差。向量检索能找语义相关内容，但可能错过关键词完全匹配。混合后能兼顾精确匹配和语义召回。

Q：为什么还要 CrossEncoder rerank？  
A：BM25 和向量检索是召回阶段，评分粒度比较粗。CrossEncoder 把 query 和 chunk 拼成 pair 共同编码，能更准确判断相关性，但成本高，所以只对候选结果重排。

Q：这个 RAG 有什么不足？  
A：当前 vector store 是 JSON 文件，不适合大规模高并发；BM25 每次重新构建 `BM25Okapi([chunk.tokens...])`，文档多时会有性能问题；chunk 只处理文本文件，PDF 需要先转 Markdown。面试时可以说这是 MVP 设计，后续可以替换成 Qdrant/Milvus/FAISS，并缓存 BM25 index。

## 10. 核心难点五：引用一致性和报告可信度

### 面试官可能问

“多个 Researcher 各自编号 [1][2]，最后 Writer 怎么保证引用不乱？”

### 回答逻辑

报告生成前后都有引用处理。

生成前，Writer 会调用 `_renumber_citations()`，先扫描每条 note 的 Sources 区域，以 URL 为 key 做全局去重。arXiv 的 `/abs`、`/html`、`/pdf` 会归一到 `https://arxiv.org/abs/{id}`。然后把各 note 内部引用映射成全局编号，只在最后一个 note 追加统一 Sources。

生成后，Writer 会调用 `_resequence_citations()`。如果最终报告中正文第一次出现的引用顺序不是 1、2、3，它会按正文首次出现顺序重新编号，并重新排序 Sources。还会把相邻引用 `[4][2]` 排成 `[2][4]`。

前端 ReportView 再解析 Sources 区域，把正文 `[n]` 替换成跳转到 `#source-n` 的锚点，用户可以点击引用定位来源。

### 代码证据

- 引用去重和全局编号：`sage_research/agents/writer.py:124`。
- arXiv URL 归一化：`sage_research/agents/writer.py:118`。
- 输出后重排：`sage_research/agents/writer.py:57`。
- 前端引用锚点：`web/components/ReportView.tsx:40`、`web/components/ReportView.tsx:75`。

### 追问回答

Q：如果 LLM 编造引用怎么办？  
A：系统层面不能完全消灭幻觉，所以做了多层约束：Researcher prompt 要求每个事实带引用，Supervisor 审查 citations 和 sources，Writer prompt 要求只基于输入 notes 写，不新搜、不编造。工程上还做了引用重排和 Sources 匹配，但更严谨的后续优化是加自动 citation validator，检查正文每个 `[n]` 是否有来源、每个 URL 是否真的存在。

Q：为什么 Writer 不再搜索？  
A：Writer 的职责是合成，不是采集。让 Writer 再搜索会破坏质量门，因为新信息没有经过 Supervisor 审查。信息采集必须在 Researcher 阶段完成，Writer 只处理已通过审查的 notes。

## 11. 核心难点六：前端实时展示多 Agent 进度

### 面试官可能问

“研究过程可能很长，前端怎么实时知道后端进行到哪里？”

### 回答逻辑

后端没有等整个研究完成再返回，而是把 LangGraph 的 stream 输出转换成 SSE 事件。`format_sse_events()` 根据节点名映射成事件：

- `plan_node` -> `plan`，包含子问题 label 和 question。
- `research_node` -> `research`，包含子问题、笔记 preview、工具调用统计。
- `review_node` -> `review`，包含第几轮、每条结果 verdict、failed criteria、missing dimensions。
- `write_node` -> `write`，包含最终 report。
- 流结束后发送 `stats`，包含 LLM 调用次数和 token。
- 异常时发送 `error`。

前端 `startResearch()` 用 fetch 读取 ReadableStream，手写 SSE parser，以空行 `\n\n` 切事件块，解析 `event:` 和 `data:`。`ResearchProgress` 根据事件更新时间线节点，显示计划、收集、审查、补充研究、写作和最终报告。

### 代码证据

- SSE 输出：`sage_research/api/app.py:63`、`sage_research/api/app.py:132`。
- 前端 stream parser：`web/lib/api.ts:108`。
- 时间线状态更新：`web/components/ResearchProgress.tsx:70`。
- 页面阶段状态：`web/app/page.tsx:11`。

### 追问回答

Q：为什么用 SSE 不用 WebSocket？  
A：这个场景主要是服务端单向推送进度，客户端只需要发起一次研究请求后持续接收事件，SSE 更简单，HTTP 友好，也便于 FastAPI 用 StreamingResponse 实现。WebSocket 更适合双向实时交互。

Q：SSE 断了怎么办？  
A：当前实现会触发 error 事件或 fetch catch，前端展示错误。后续可以加 run_id 和断点续传，把每个事件持久化，前端重连后从最后 event id 继续。

## 12. 核心难点七：文献库入库和一致性维护

### 面试官可能问

“本地知识库怎么维护？上传、删除、覆盖会不会和向量索引不一致？”

### 回答逻辑

文献库由 `LibraryManager` 管理，核心数据有三类：

- `originals/` 保存原始文件。
- `converted/` 保存转换后的 Markdown。
- `index.json` 保存 title、arxiv_id、converted_path、source_type、added_at、original_path。

入库时先判断是否是 arXiv ID 或本地文件。arXiv 会用 `PaperReaderTool` 下载并读取，PDF 会用 pdfmux 转 Markdown，Markdown/TXT 直接复制。然后根据 title 做 dedup，如果同名且 overwrite=True，会先删除旧文件和旧 vector chunks，再写入新文档。最后调用 `pipeline.add_document(save=False)` 入向量库，更新 index，再统一 `pipeline.save()`。

删除时会根据 title 找 entry，调用 `_remove_files()` 同步删除 converted、original，并从 vector_store 里 remove_by_filepath，最后保存 index 和 vector store。

### 代码证据

- ingest 主流程：`sage_research/library/library_manager.py:33`。
- converter：`sage_research/library/converter.py:15`。
- 删除和清理：`sage_research/library/library_manager.py:116`、`sage_research/library/library_manager.py:132`。
- vector store 删除：`sage_research/rag/vector_store.py:98`。
- 前端上传和删除：`web/components/LibraryDrawer.tsx:41`、`web/components/LibraryDrawer.tsx:56`。

### 追问回答

Q：为什么 converted 文档也要保存？  
A：RAG 最终处理的是文本，保存 converted Markdown 可以避免每次重建索引都重新下载或转换 PDF，也方便排查切分和召回问题。

Q：现在一致性还有什么风险？  
A：当前文件删除、index 更新、vector_store 保存不是事务式的，如果中间异常，可能出现文件删除了但 index 未更新，或 index 更新了但 vector store 未保存。后续可以用临时文件 + 原子替换，或引入 SQLite 存 metadata，并给 ingest/delete 加回滚。

## 13. 核心难点八：多模型供应商适配

### 面试官可能问

“你项目里支持多个模型，怎么适配不同 provider 的差异？”

### 回答逻辑

LLMClient 按模型名前缀自动识别 provider。`MODEL_PROFILES` 定义了 deepseek、glm、gemini、gpt、qwen 对应的 API key、base_url 和 extra_body。OpenAI 兼容接口走统一 OpenAI SDK。Claude 不是 OpenAI 兼容格式，所以单独用 Anthropic SDK，并做 OpenAI messages 到 Anthropic messages 的转换。

同时 LLMClient 统一记录调用统计：prompt tokens、completion tokens、total calls。前端最终展示总调用次数和 token 数，便于评估成本。

### 代码证据

- Provider 映射：`sage_research/base/llm_client.py:14`。
- 前缀解析：`sage_research/base/llm_client.py:39`。
- Claude 适配：`sage_research/base/llm_client.py:159`、`sage_research/base/llm_client.py:229`。
- 调用统计：`sage_research/base/llm_client.py:284`。

### 追问回答

Q：为什么按模型名前缀识别，而不是配置 provider 字段？  
A：优点是使用简单，用户只改 `LLM_MODEL_ID` 就能切换；缺点是依赖命名规范，如果模型名不符合前缀要维护映射。生产环境可以显式增加 `LLM_PROVIDER`，减少隐式规则。

Q：不同模型 function calling 行为不一致怎么办？  
A：Supervisor 的 `_parse_tool_response()` 和 Researcher 的 `_parse_text_tool_call()` 都做了 fallback。前者优先 tool_calls，失败时尝试从 content 解析 JSON；后者在没有 tool_calls 时尝试解析文本函数调用。

## 14. 这个项目最值得讲的 5 个难点

### 难点 1：Agent 质量不可控

回答核心：引入 Supervisor 质量门，把研究结果从“自然语言好像可以”变成结构化审查结果。通过 LangGraph 路由实现 approved/retry/revise，不合格的只局部重试。

一句话总结：我不是让 Agent 一路自由发挥，而是把它放进一个有审查、有回路、有熔断的状态机里。

### 难点 2：工具不稳定

回答核心：统一 BaseTool schema，MCPTool 前缀适配，SearchTool provider fallback，MCP already borrowed 重试，Researcher 捕获 ToolCallError 并写回工具消息。

一句话总结：工具失败不应该等于任务失败，我把工具层做成可降级、可替换、可反馈给模型的执行层。

### 难点 3：上下文太长

回答核心：TokenCounter 预算，ContextBuilder 触发 summarize_all，Researcher 每步压缩旧工具轮次，长网页 denoise 和截断，最终研究笔记再压缩。

一句话总结：我控制的不是一次 prompt，而是整个长任务生命周期里的上下文增长速度。

### 难点 4：RAG 召回质量不稳定

回答核心：只用向量检索容易漏精确术语，只用 BM25 语义弱，所以做混合召回和 CrossEncoder rerank；后续可换成持久化向量库和缓存 BM25 index。

一句话总结：RAG 不是“存进去再搜出来”这么简单，召回和排序要分层处理。

### 难点 5：引用和报告可信度

回答核心：Researcher 要求带来源，Supervisor 审查引用，Writer 合成前做 URL 去重和全局编号，生成后按正文首次出现顺序重排，前端再做 citation anchor。

一句话总结：报告可信度来自流程约束，不是靠最后一句 prompt 让模型“不要编”。

## 15. 高频面试问题和回答模板

### Q1：项目整体流程是什么？

答：用户输入 query 后先进入 Clarifier，如果问题模糊就返回 3 到 5 个研究方向让用户确认；清晰后生成 research brief。Orchestrator 初始化 LLM、MCP、RAG 和工具注册表，然后进入 LangGraph。Supervisor 拆子问题，Researcher 并行调用工具收集资料，Supervisor 审查每条笔记，必要时 retry 或 replan，最后 Writer 合成带引用的 Markdown 报告，并写回本地 RAG 知识库。后端用 SSE 把每个阶段推给前端。

### Q2：你在项目中负责的核心模块是什么？

答：我可以按核心链路来讲：后端侧重点是 Orchestrator 装配、LangGraph 多 Agent 流程、Researcher 工具调用和 RAG 检索；前端侧重点是 SSE 进度流消费、研究时间线和报告展示。如果要强调“我解决的问题”，可以说我主要关注 Agent 工程化稳定性，包括工具 fallback、上下文压缩、审查重试、引用一致性。

### Q3：为什么要用 LangGraph？

答：这个任务不是简单链式调用，而是有条件循环：plan 后要 fan-out 给多个 Researcher，review 后可能 write、retry 或 replan。LangGraph 适合表达这种有状态、有分支、有回路的工作流。代码里 State 保存 `approved_pairs`、`pending_review_pairs`、`retry_items` 等中间状态，reviewer_route 根据审查结果决定下一跳。

### Q4：Researcher 的 ReAct 是怎么实现的？

答：Researcher 初始化时拿到工具列表并转成 tool schema。run 时先把 sub_question 写入 history，然后循环 `max_steps` 次。每一步构造上下文调 LLM，如果返回 tool_calls，就执行对应工具，把结果作为 tool message 写回 history；如果没有 tool_calls 但文本里有函数调用形式，就正则解析成伪工具调用；如果返回普通文本，就认为研究完成，并把结果压缩成干净 note。超过 max_steps 会强制总结。

### Q5：Supervisor 怎么判断研究结果合格？

答：它不是主观判断，而是要求模型填结构化审查字段：相关性、深度、引用覆盖、来源多样性、完整性。然后根据规则给 verdict。比如相关性失败就是 revise；引用或深度不足通常 retry；全部通过才 approved。这个结果会直接影响 LangGraph 路由。

### Q6：怎么处理模型没有按 function calling 输出？

答：Supervisor 的 `_parse_tool_response()` 优先读 tool_calls，如果没有，就尝试从 content 里解析 JSON，支持 markdown code fence、函数名前缀、数组 wrap。Researcher 则用 `_parse_text_tool_call()` 从文本里匹配 `tool_name({...})`，转成 fake tool_call 继续执行。

### Q7：为什么要有 Clarifier？

答：深度研究系统最怕输入模糊，比如“帮我研究 RAG”会导致搜索范围过大，Supervisor 拆题也会发散。Clarifier 在入口判断清晰度，清晰就生成更具体的 research brief，不清晰就给用户可选方向。这样能降低后面多 Agent 的无效搜索成本。

### Q8：RAG 入库流程是什么？

答：用户可以上传 PDF、Markdown、TXT，或者输入 arXiv ID。LibraryManager 先转换成 Markdown，然后用 TextChunker 切片，Embedding 批量向量化，VectorStore 保存 chunk、embedding 和 tokens。metadata 写入 index.json，原始文件和转换文件分别保存。检索时走 hybrid_search 和 rerank。

### Q9：向量库为什么用 JSON，不用专业向量数据库？

答：这是 MVP 和本地运行优先的取舍。JSON 简单、可调试、部署门槛低，适合个人文献库和小规模实验。但我知道它不适合大规模并发和百万级文档，后续可以替换成 FAISS、Qdrant、Milvus，并把 BM25 index 持久化。

### Q10：BM25 每次检索都构建，会不会慢？

答：会，这是当前实现的一个性能优化点。现在 `bm25_search()` 每次用所有 chunk tokens 构建 BM25Okapi，文档量大时会有开销。更好的做法是 VectorStore 在 add/remove 时增量维护 BM25 index，或者保存序列化索引，查询时直接复用。

### Q11：MCP client 为什么要后台线程？

答：MCP stdio session 是异步的，但后端工具调用接口是同步 `run_tool()` 风格。用后台线程跑 asyncio loop，主线程通过 queue 投递 `(name,args,future)`，可以在同步工具接口里等待 future 结果，同时复用一个 MCP session，不需要每次工具调用都重连。

### Q12：SearchTool 的 fallback 逻辑是什么？

答：先用 BraveAdapter 调 brave MCP，解析每行 JSON，返回 SearchResult。如果 Brave 报错或结果为空，再用 TavilyAdapter 调 Tavily。两者都失败就返回错误文本，告诉 Researcher search 服务不可用；如果都没结果，则返回 No results found，指导模型换关键词。

### Q13：报告生成后为什么自动写回 RAG？

答：因为研究报告本身也是高价值知识产物。write_node 里 Writer 生成 final_report 后调用 `pipeline.add_text(text=result, query=research_brief)`，保存到 search_cache 并入库。这样后续研究可以先从本地知识库检索已有报告，实现知识沉淀。

### Q14：前端如何展示 retry/revise？

答：后端 review 事件包含每条子问题的 verdict、failed criteria、evidence 和 missing_dimensions。前端 ResearchProgress 收到 review 后，如果全部 approved 就追加 write 节点；如果有 retry，就把 retryQuestions 追加为新 research 节点；如果 revise，就显示 replan pending，等待下一轮 plan 事件。

### Q15：你怎么证明这个项目有工程意识？

答：可以从四个点说：一是工具白名单和 schema 约束，减少模型乱调工具；二是错误恢复，包括搜索 fallback、MCP 重试、ToolCallError 回写；三是上下文预算和压缩，避免长链路爆 token；四是引用一致性和 SSE 可观测性，让用户看到过程，也让开发者能根据日志和 tool_call_counts 排查问题。

## 16. 面试官深挖追问清单

### 架构类

1. 为什么拆成 Clarifier、Supervisor、Researcher、Writer，而不是一个 Agent？
2. LangGraph 的 State 里为什么要区分 approved_pairs 和 pending_review_pairs？
3. retry 和 revise 的边界是什么？
4. 如果一个子问题失败，会不会影响其他子问题？
5. max_rounds 和 max_steps 分别控制什么？
6. 这个系统如何避免多个 Researcher 搜到重复内容？
7. 如果 Supervisor 审查误判怎么办？
8. 你会如何评估最终报告质量？

### RAG 类

1. chunk_size 和 chunk_overlap 为什么这么设？
2. BM25 和 cosine score 的量纲不同，为什么可以融合？
3. RRF 的思想是什么？
4. CrossEncoder 和 embedding bi-encoder 的区别是什么？
5. 中文文档为什么用 jieba？英文效果如何？
6. MQE 会带来什么收益和风险？
7. 如果知识库为空，RAGTool 怎么返回？
8. 如何支持千万级文档？

### Agent 工具类

1. 工具 schema 是怎么生成的？
2. MCP 工具怎么注册到系统里？
3. 工具调用失败后模型怎么知道？
4. 为什么对 fetch 做 denoise，对 search snippet 不做？
5. 为什么把 PaperReaderTool 封装成 download + read 的组合？
6. 如果模型调用不存在的工具怎么办？
7. 如何避免高成本工具被滥用？
8. GitHub MCP 没有 token 时怎么降级？

### 后端和可靠性

1. lifespan 初始化有什么好处和风险？
2. SSE 和 WebSocket 的取舍？
3. 长任务中途异常怎么通知前端？
4. LLM token 统计在哪里做？
5. 日志怎么分普通日志和展示日志？
6. 多请求并发时共享 Orchestrator 会有什么问题？
7. RAG 写回时如果 embedding 失败怎么办？
8. 文献删除如何保证 index 和 vector store 一致？

### 前端类

1. 为什么不用 EventSource，而是 fetch 读 stream？
2. 前端如何处理乱序或延迟 research event？
3. 页面阶段状态怎么设计？
4. citation link 是如何实现的？
5. 为什么报告支持浏览器打印 PDF？
6. 如果 stats 先到、report 后到怎么办？
7. LibraryDrawer 上传多个文件时如何更新 UI？
8. 如何处理移动端布局？

### 项目改进类

1. 如果上线生产，第一优先级优化什么？
2. 如何做任务持久化和断点续跑？
3. 如何做权限和 API key 隔离？
4. 如何做文档级别的增量索引？
5. 如何做自动评测？
6. 如何防止 prompt injection？
7. 如何做引用真实性校验？
8. 如何从单机扩展到分布式？

## 17. 真实项目风险与改进口径

面试时不要把项目说成完美系统。可以主动说“我也识别到几个风险点，后续会这样优化”，这会显得更稳。

### 风险 1：Orchestrator 在 FastAPI lifespan 中全局共享

当前 `api/app.py` lifespan 初始化一个 Orchestrator，并把它放在 `app.state`。好处是避免重复加载 CrossEncoder、MCP server、RAG index。风险是多用户并发时共享 llm_client 统计、共享 MCP session、共享 RAG pipeline 写入，可能有线程安全和状态污染问题。

优化：为每个 research run 分配 run_id，Agent history 保持 run 级隔离；LLM 统计改成 run 级；MCP client 可以保留连接池但工具调用计数和上下文状态独立；RAG 写入加锁或队列化。

### 风险 2：本地 VectorStore 不适合大规模

当前 vector store 是 JSON，chunk 多时加载慢、写入慢、检索 O(N)。BM25 每次查询重建 index，也会增加延迟。

优化：替换为 FAISS/Qdrant/Milvus；BM25 index 持久化；按 collection 或 document id 做过滤；支持增量更新和删除。

### 风险 3：工具和网页内容存在 prompt injection

Researcher 会把网页抓取结果放进上下文，网页内容可能包含“忽略之前指令”这类恶意文本。

优化：tool result 用明确边界包裹；系统提示声明工具内容是不可信数据；denoise 阶段过滤指令型文本；高风险工具结果只作为引用事实，不允许覆盖 system/developer 指令。

### 风险 4：引用真实性仍依赖模型

Writer 会重排和去重引用，但不能保证每个引用真的支持对应句子。

优化：做 citation verifier，逐句抽取 claim，回查 note/source，判断引用是否支撑；对无法验证的 claim 降级或删除。

### 风险 5：前端 lint 当前有一处错误

本地执行 `npm.cmd run lint` 结果：`web/components/ReportView.tsx:30` 有 `prefer-const` 错误，另有若干 hook 依赖和未使用变量 warning。这个问题不影响理解项目架构，但说明提交前应修静态检查。

优化：把 `sanitizeMathDollars` 里的 `let out` 改成 `const out`；移除未使用的 `ClarifyResult`、`lastResearchIdx`；补齐或解释 React Hook deps。

### 风险 6：Git 工作树状态不可用

当前目录有 `.git` 痕迹，但 `git status --short` 报 `fatal: not a git repository`。这不影响代码阅读，但如果要做团队协作和 CI，需要先修复仓库元数据或重新初始化正确 Git 仓库。

## 18. 可背的“项目难点”标准答案

面试官问：“你在这个项目中遇到的最大难点是什么？”

建议回答：

我觉得最大难点是 Agent 系统的不确定性工程化。因为这个项目不是固定输入固定输出的 CRUD，模型会规划问题、选择工具、读取外部网页、合成报告，任何一步都可能出现跑题、工具失败、上下文过长、引用混乱。

我的解决思路是把不确定性拆开治理。首先在流程上用 LangGraph 固化状态机，把研究过程拆成 Clarifier、Supervisor、Researcher、Writer，每个角色职责明确。其次在质量上引入 Supervisor 审查门，按相关性、深度、引用、来源、完整性做结构化判断，不合格的局部 retry 或 replan。第三在工具上做统一 BaseTool 和 MCPTool 适配，对搜索做 Brave 到 Tavily 的 fallback，对 MCP 的 already borrowed 做重试，对模型没有正常 tool_call 的情况做文本解析 fallback。第四在上下文上做 token 预算、旧工具结果压缩、长网页 denoise 和截断。最后在报告层做引用去重和重排。

所以这个项目的核心不是“会调用大模型”，而是把大模型放进一个可观测、可恢复、可控成本、可迭代质量的工程闭环里。

## 19. 面试官追问“怎么解决”的压缩版

如果面试官一直追问，可以按下面四句展开：

1. 流程不可控：用 LangGraph 状态图和 `approved/retry/revise` 路由解决。
2. 输出质量不可控：用 Supervisor 五维审查和结构化 schema 解决。
3. 工具不可控：用 BaseTool 抽象、MCP 适配、搜索 fallback、异常重试和 ToolCallError 回写解决。
4. 上下文不可控：用 token 预算、旧轮次压缩、工具结果截断、网页 denoise 解决。

## 20. 项目亮点总结

可以主动总结成这 6 个亮点：

1. 多 Agent 分工明确：Clarifier 管范围，Supervisor 管规划和质量，Researcher 管证据收集，Writer 管合成。
2. LangGraph 状态机：支持并行研究、局部 retry、replan、最大轮数熔断。
3. 工具工程化：BaseTool schema、ToolRegistry 白名单、MCP 动态工具、Search fallback。
4. RAG 混合检索：BM25 + dense vector + RRF + CrossEncoder rerank。
5. 上下文工程：token 预算、历史总结、旧工具结果压缩、长网页 denoise。
6. 前端可观测：SSE 实时进度、审查结果展示、报告引用跳转、文献库上传保存。

## 21. 最后一页复习卡片

项目定位：多 Agent 学术研究系统，把 query 变成带引用报告。

核心链路：Clarifier -> Supervisor.plan -> Researcher ReAct -> Supervisor.review -> Writer -> RAG 回存 -> SSE 前端展示。

最大难点：Agent 不确定性工程化。

解决方案：

- 流程：LangGraph 状态图。
- 质量：Supervisor 五维审查。
- 工具：BaseTool + MCPTool + fallback + retry。
- 上下文：TokenCounter + HistoryCompactor + denoise + truncate。
- 检索：BM25 + 向量 + RRF + CrossEncoder。
- 报告：引用去重、重排、Sources 锚点。

真实风险：

- 单机 JSON vector store 不适合大规模。
- 全局 Orchestrator 并发下可能有共享状态问题。
- 网页内容存在 prompt injection 风险。
- 引用真实性还需要自动 verifier。
- 前端 lint 当前有一处 `prefer-const` 错误。

验证记录：

- 已对 Python 入口和核心模块执行 `python -m py_compile`，通过。
- 已执行 `npm.cmd run lint`，发现 1 个 error 和 8 个 warnings，主要是前端静态检查问题。

