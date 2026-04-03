# AI Pipeline（多智能体流水线）— 需求文档

## 1. 项目概述

### 1.1 项目名称

AI Pipeline（多智能体流水线）

### 1.2 一句话描述

一个基于 tmux 的命令行工具，将多个 AI CLI 编排成一条串行流水线——每个 stage 由一个 agent 负责，上一步的产出自动注入到下一步的 prompt 中，最终形成 "生成 → 审查 → 测试 → 执行" 的完整代码生产线。

### 1.3 与 Arena 的区别

| 维度 | Arena（方案一） | Pipeline（方案二） |
|------|----------------|-------------------|
| 执行方式 | 并行竞赛 | 串行流水线 |
| agent 关系 | 互相独立，做同一任务 | 互相协作，做不同任务 |
| 数据流 | 无数据传递 | 上游产出 → 下游输入 |
| 核心价值 | 对比评测 | 协作生产 |

### 1.4 核心价值

- **分工协作**：每个 agent 做最擅长的事（有的擅长生码、有的擅长审查）
- **质量保障**：代码经过 "生成 → 审查 → 测试" 多道关卡
- **流程自动化**：一条命令跑完整个流水线，无需人工介入
- **可定制**：用户可以自定义 stage 数量、顺序、agent 分配

## 2. 核心概念

### 2.1 Pipeline

一条流水线由多个有序的 Stage 组成。数据从第一个 Stage 流向最后一个 Stage。

### 2.2 Stage

流水线中的一个步骤。每个 Stage 包含：
- **agent**：执行该步骤的 AI CLI
- **prompt 模板**：该步骤的指令，可通过 `{{input}}` 引用上一步的产出
- **类型**：决定该 stage 的输入/输出如何处理

### 2.3 Stage 类型

| 类型 | 说明 | 输入 | 输出 |
|------|------|------|------|
| `generate` | 从零生成代码/内容 | 用户原始 prompt | agent stdout + 生成的文件 |
| `review` | 审查/优化上游代码 | 上游代码 | 审查意见 + 优化后的代码 |
| `test` | 为上游代码编写测试 | 上游代码 | 测试文件 |
| `execute` | 执行命令/测试 | 上游产出 | 执行结果 |
| `custom` | 自定义 | 上游 stdout | agent stdout |

## 3. 功能需求

### 3.1 核心流程

```
定义流水线 → 初始化工作区 → 启动 tmux → 逐 stage 执行 → 传递中间产物 → 生成报告
```

### 3.2 功能列表

#### F1: 流水线定义

- **F1.1** 内置默认流水线（generate → review → test → execute）
  ```bash
  pipeline "用 Python 实现一个 LRU Cache"
  ```
- **F1.2** 支持通过 `--stages` 参数自定义 stage 序列
  ```bash
  pipeline --stages "generate:codex,review:gemini,test:codex" "实现一个排序算法"
  ```
  格式：`stage_type:agent` 逗号分隔
- **F1.3** 支持通过配置文件定义复杂流水线
  ```bash
  pipeline --config pipelines/code-review.yaml "实现一个 REST API"
  ```
- **F1.4** 支持 `--file` 从文件读取原始 prompt

#### F2: Stage 执行

- **F2.1** 按顺序逐个执行 stage，前一个完成后再启动下一个
- **F2.2** 每个 stage 的 prompt 自动注入上游产出：
  - `generate` stage：直接使用用户 prompt
  - `review` stage：prompt = 审查指令 + 上游代码
  - `test` stage：prompt = 测试指令 + 上游代码
  - `execute` stage：自动运行测试命令
  - `custom` stage：prompt 模板中 `{{input}}` 被替换为上游 stdout
- **F2.3** 每个 stage 有独立超时（默认 180s）
- **F2.4** stage 失败时可配置行为：`stop`（默认）、`skip`、`continue`

#### F3: 中间产物管理

- **F3.1** 每个 stage 的工作目录独立
  ```
  pipeline-runs/
  └── 20260402_210000_lru-cache/
      ├── prompt.md
      ├── stage_1_generate_codex/
      │   ├── output.log        # 完整 stdout
      │   ├── code/             # 生成的代码文件
      │   └── .result.json      # stage 元数据
      ├── stage_2_review_gemini/
      │   ├── output.log
      │   ├── review.md         # 审查意见
      │   └── .result.json
      ├── stage_3_test_codex/
      │   ├── output.log
      │   ├── code/             # 测试文件
      │   └── .result.json
      ├── stage_4_execute/
      │   ├── output.log        # 测试执行结果
      │   └── .result.json
      └── report/
          └── report.md
  ```
- **F3.2** 上游的代码文件自动复制到下游的工作目录，确保下游 agent 能基于文件操作
- **F3.3** 每个 stage 记录：输入内容、输出内容、生成文件列表、耗时、exit code

#### F4: tmux 可视化

- **F4.1** tmux 布局：上方一个窄 pane 显示整体进度条，下方一个大 pane 显示当前正在执行的 stage
  ```
  ┌─────────────────────────────────────────────────────────────┐
  │ Pipeline: 实现 LRU Cache                                    │
  │ [■■■■■■■■■■░░░░░░░░░░] Stage 2/4: review (gemini) 45s      │
  ├─────────────────────────────────────────────────────────────┤
  │                                                             │
  │ === Stage 2: Review (Gemini) ===                            │
  │                                                             │
  │ Reviewing the following code...                             │
  │ > The LRU Cache implementation looks good overall.          │
  │ > Suggestions:                                              │
  │ > 1. Add type hints                                         │
  │ > 2. Consider thread safety                                 │
  │                                                             │
  └─────────────────────────────────────────────────────────────┘
  ```
- **F4.2** 已完成的 stage 在进度条上用颜色标识（绿 = 成功，红 = 失败，灰 = 待执行）
- **F4.3** 支持 `--no-tmux` 纯终端模式，顺序打印每个 stage 的输出

#### F5: 报告生成

- **F5.1** 终端 ASCII 报告：展示每个 stage 的执行摘要
  ```
  Pipeline Report: 实现一个 LRU Cache
  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

  Stage 1: generate (Codex)      ✔  22s   3 files   85 lines
  Stage 2: review   (Gemini)     ✔  45s   1 file    Review: 3 suggestions
  Stage 3: test     (Codex)      ✔  18s   1 file    42 lines
  Stage 4: execute               ✔   2s   Tests: 5/5 passed

  Total: 87s | Files: 5 | Lines: 127
  ```
- **F5.2** Markdown 报告：包含每个 stage 的完整输入输出、代码、审查意见
- **F5.3** 最终生成一个合并后的 `output/` 目录，包含流水线最终产出的所有文件

## 4. 内置流水线模板

### 4.1 代码生成 + 审查（code-review）

```
generate:codex → review:gemini
```

最简单的两步流水线。一个 agent 写代码，另一个审查。

### 4.2 完整代码生产线（full）

```
generate:codex → review:gemini → test:codex → execute
```

默认流水线。生成代码 → 审查优化 → 编写测试 → 运行测试。

### 4.3 测试驱动（tdd）

```
test:gemini → generate:codex → execute
```

先让一个 agent 写测试，再让另一个 agent 按测试实现代码，最后运行验证。

### 4.4 文档生成（docs）

```
generate:codex → review:gemini → custom:codex("为以下代码编写详细的 README 文档：{{input}}")
```

生成代码 → 审查 → 自动生成文档。

## 5. 命令行接口设计

```
pipeline - Multi-Agent AI Pipeline

用法:
  pipeline [OPTIONS] <PROMPT>
  pipeline [OPTIONS] --file <TASK_FILE>

参数:
  <PROMPT>                            任务描述

选项:
  -s, --stages <STAGES>               自定义 stage 序列
                                      格式: "type:agent,type:agent,..."
                                      type: generate, review, test, execute, custom
                                      agent: codex, gemini, claude, knot
  -c, --config <FILE>                 从配置文件加载流水线定义
  -t, --timeout <SECONDS>             每个 stage 的超时时间 (默认: 180)
  -f, --file <TASK_FILE>              从文件读取任务描述
      --on-fail <ACTION>              stage 失败时的行为: stop, skip, continue (默认: stop)
      --template <NAME>               使用内置模板: full, code-review, tdd, docs (默认: full)
      --no-tmux                       不使用 tmux，直接在终端运行
      --run-dir <DIR>                 自定义运行目录 (默认: ./pipeline-runs)
  -h, --help                          显示帮助
  -v, --version                       显示版本

示例:
  pipeline "用 Python 实现一个 LRU Cache"
  pipeline --template code-review "实现一个二分查找"
  pipeline --stages "generate:codex,review:gemini" "写一个 REST API"
  pipeline --template tdd --file tasks/lru-cache.md
```

## 6. 用户交互流程

```
$ pipeline --template full "用 Python 实现一个 LRU Cache，支持 get 和 put 操作"

🔗 Multi-Agent AI Pipeline v0.1.0
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

📋 Task: 用 Python 实现一个 LRU Cache，支持 get 和 put 操作
🔗 Template: full (4 stages)

🔍 Detecting agents...
  ✔ Codex      codex-internal v0.0.5
  ✔ Gemini     gemini-internal v1.9.0

📂 Run dir: pipeline-runs/20260402_210000_lru-cache/

▶ Stage 1/4: generate (Codex)
  Prompt: 用 Python 实现一个 LRU Cache，支持 get 和 put 操作
  ⏳ Running...
  ✔ Done (22s) → 1 file generated (lru_cache.py, 45 lines)

▶ Stage 2/4: review (Gemini)
  Prompt: 请审查以下 Python 代码并提出优化建议... [+45 lines of code]
  ⏳ Running...
  ✔ Done (38s) → 审查完成，3 条建议

▶ Stage 3/4: test (Codex)
  Prompt: 为以下代码编写单元测试... [+45 lines of code]
  ⏳ Running...
  ✔ Done (15s) → 1 file generated (test_lru_cache.py, 60 lines)

▶ Stage 4/4: execute
  Running: python -m pytest test_lru_cache.py
  ⏳ Running...
  ✔ Done (2s) → 5 tests passed

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

  Stage 1: generate (Codex)      ✔  22s   1 file    45 lines
  Stage 2: review   (Gemini)     ✔  38s   review    3 suggestions
  Stage 3: test     (Codex)      ✔  15s   1 file    60 lines
  Stage 4: execute               ✔   2s   5/5 passed

  Total: 77s | Files: 2 | Lines: 105

📄 Report: pipeline-runs/20260402_210000_lru-cache/report/report.md
📁 Output: pipeline-runs/20260402_210000_lru-cache/output/
```

## 7. 技术设计

### 7.1 Stage Prompt 构建

每种 stage 类型有默认的 prompt 模板：

```bash
# generate — 直接使用用户原始 prompt
"{user_prompt}"

# review — 注入上游代码
"请审查以下代码，指出问题并给出优化建议。如果你能直接给出优化后的完整代码，请直接输出代码。
以下是需要审查的代码：

{upstream_code}"

# test — 注入上游代码
"为以下代码编写完整的单元测试，使用 pytest 框架。请将测试代码保存到 test 文件中。
以下是需要测试的代码：

{upstream_code}"

# execute — 自动检测并运行测试
# 无 prompt，直接执行: python -m pytest / go test / npm test

# custom — 用户自定义模板，{{input}} 替换为上游 stdout
"{custom_template with {{input}} replaced}"
```

### 7.2 上游产出的传递

```
Stage N 完成
  ↓
收集 Stage N 工作目录中的新增文件 → 复制到 Stage N+1 工作目录
收集 Stage N 的 stdout → 作为 {{input}} 注入 Stage N+1 的 prompt
  ↓
Stage N+1 开始
```

### 7.3 与 Arena 共享基础设施

复用 `arena/lib/` 中的模块：
- `agents.sh`：agent 检测、命令构建（直接复用）
- `collector.sh`：结果收集（直接复用）
- `reporter.sh`：报告生成（需适配 stage 结构，可扩展）
- `tmux.sh`：tmux 管理（需适配流水线布局，可扩展）

## 8. 项目结构

```
multi-agents-tests/
├── arena/                      # 方案一（已实现）
├── pipeline/
│   ├── pipeline.sh             # 主入口脚本
│   └── lib/
│       ├── stages.sh           # Stage 定义、prompt 构建、串行执行
│       ├── templates.sh        # 内置流水线模板
│       ├── handoff.sh          # 上下游产物传递
│       └── pipeline-reporter.sh # 流水线专用报告
├── lib/                        # 共享库（从 arena/lib 提取）
│   ├── agents.sh               # agent 检测（共享）
│   └── collector.sh            # 结果收集（共享）
├── tasks/                      # 预设任务
├── docs/                       # 文档
└── pipeline-runs/              # 流水线运行记录
```

## 9. MVP 范围

| 优先级 | 功能 | 说明 |
|--------|------|------|
| P0 | F1.1 默认流水线 | 内置 full 模板 |
| P0 | F2.1 串行执行 | 逐 stage 执行 |
| P0 | F2.2 上游注入 | stdout + 文件传递到下游 |
| P0 | F3.1 + F3.2 工作目录 + 文件复制 | 独立目录，自动传递文件 |
| P0 | F4.3 终端模式 | 不依赖 tmux，先做纯顺序输出 |
| P0 | F5.1 ASCII 报告 | 终端内 stage 汇总 |
| P1 | F1.2 `--stages` 自定义 | 灵活定义流水线 |
| P1 | F2.3 超时 | 每 stage 独立超时 |
| P1 | F4.1 tmux 可视化 | 进度条 + 实时输出 |
| P1 | F5.2 Markdown 报告 | 完整报告文件 |
| P1 | F5.3 合并输出目录 | `output/` 最终产物 |
| P2 | F1.3 配置文件 | YAML 定义复杂流水线 |
| P2 | F2.4 失败策略 | stop/skip/continue |
| P2 | 内置模板 | code-review, tdd, docs |

## 10. 风险与约束

| 风险 | 影响 | 缓解措施 |
|------|------|----------|
| 上游 agent 未生成文件（如 Gemini -p） | 下游无代码可操作 | 从 stdout 提取代码块作为备选，保存为文件 |
| 上游 stdout 过长超出 prompt 限制 | 下游 prompt 被截断 | 设定最大注入长度，超出时只传文件路径 |
| execute stage 无法自动判断测试框架 | 无法自动运行测试 | 按语言约定检测（pytest/jest/go test），支持手动指定 |
| 流水线某一 stage 失败 | 后续 stage 无法继续 | 默认 stop，可选 skip/continue |
| 各 agent 代码风格不一致 | 下游 agent 理解上游代码困难 | prompt 中明确要求保持一致的风格 |
