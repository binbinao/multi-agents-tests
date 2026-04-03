# Multi-Agent Coding Arena — 需求文档

## 1. 项目概述

### 1.1 项目名称

Multi-Agent Coding Arena（多智能体编程擂台）

### 1.2 一句话描述

一个基于 tmux 的命令行工具，能够同时驱动多个 AI CLI（Claude、Codex、Gemini、Knot）完成相同的编程任务，并自动收集结果、运行测试、对比评分，形成一份可视化的竞技报告。

### 1.3 核心价值

- **横向对比**：同一任务、同一 prompt，直观看到不同 AI 的代码质量和速度差异
- **辅助选型**：帮助团队判断在特定场景下优先选用哪个 AI 编程助手
- **娱乐性**：实时分屏观战，像看比赛一样看 AI 写代码

## 2. 用户角色

| 角色 | 描述 |
|------|------|
| **运行者** | 在终端中执行 arena 命令，发起一场竞赛 |
| **观战者** | 通过 `tmux attach` 实时观看各 agent 的编码过程 |

## 3. 功能需求

### 3.1 核心流程

```
用户输入任务 → 初始化工作区 → 启动 tmux 会话 → 并行执行各 agent → 等待完成 → 收集结果 → 评分对比 → 输出报告
```

### 3.2 功能列表

#### F1: 任务输入

- **F1.1** 支持通过命令行参数直接传入 prompt
  ```bash
  arena "用 Python 实现一个 LRU Cache"
  ```
- **F1.2** 支持通过 `--file` 参数从文件读取 prompt（适用于复杂任务描述）
  ```bash
  arena --file tasks/lru-cache.md
  ```
- **F1.3** 支持指定编程语言
  ```bash
  arena --lang python "实现一个 LRU Cache"
  ```

#### F2: Agent 管理

- **F2.1** 默认启用所有已认证可用的 agent
- **F2.2** 支持通过 `--agents` 参数选择参赛 agent
  ```bash
  arena --agents codex,gemini "实现一个 LRU Cache"
  ```
- **F2.3** 启动前自动检测各 agent 的可用性（版本检查 + 认证状态），跳过不可用的 agent 并给出提示
- **F2.4** 支持配置文件定义各 agent 的调用方式和参数

#### F3: 工作区隔离

- **F3.1** 为每场竞赛创建独立的工作目录
  ```
  arena-runs/
  └── 2026-04-02_200000_lru-cache/
      ├── prompt.md          # 原始任务描述
      ├── claude/            # Claude 的工作目录（独立 git 仓库）
      ├── codex/             # Codex 的工作目录（独立 git 仓库）
      ├── gemini/            # Gemini 的工作目录
      ├── knot/              # Knot 的工作目录
      └── report/            # 最终评测报告
  ```
- **F3.2** 每个 agent 的工作目录初始化为独立 git 仓库（Codex 强制要求）
- **F3.3** 竞赛结束后保留所有中间产物，支持事后审查

#### F4: tmux 可视化

- **F4.1** 自动创建 tmux session，每个 agent 分配一个 pane
- **F4.2** pane 布局支持：
  - `grid`：2x2 网格（默认，4 个 agent）
  - `horizontal`：横向并排
  - `vertical`：纵向堆叠
- **F4.3** 每个 pane 顶部显示 agent 名称和状态标识
- **F4.4** 支持额外的 dashboard pane 展示实时汇总状态
- **F4.5** 支持 `--no-tmux` 参数，以纯后台模式运行（不创建 tmux，只输出最终报告）

#### F5: 并行执行

- **F5.1** 所有 agent 同时启动，互不阻塞
- **F5.2** 为每个 agent 设置超时时间（默认 5 分钟，可通过 `--timeout` 配置）
- **F5.3** 超时的 agent 标记为 `TIMEOUT`，不影响其他 agent
- **F5.4** 实时监控各 agent 进程状态（运行中 / 已完成 / 超时 / 失败）

#### F6: 结果收集

- **F6.1** agent 完成后，从其工作目录收集所有新增/修改的文件
- **F6.2** 记录每个 agent 的执行时间（精确到秒）
- **F6.3** 捕获每个 agent 的完整 stdout/stderr 输出
- **F6.4** 如果 agent 有 token 用量输出（如 Codex 的 `tokens used`），提取并记录

#### F7: 自动评测

- **F7.1** **语法检查**：根据语言运行对应 linter（pylint / eslint / go vet 等），统计错误和警告数
- **F7.2** **测试执行**：如果 agent 生成了测试文件，自动运行测试并记录通过率
- **F7.3** **代码行数统计**：统计生成的代码行数（去除空行和注释）
- **F7.4** **文件结构分析**：列出 agent 生成的文件树
- **F7.5**（可选）**交叉测试**：用 A agent 的测试去跑 B agent 的代码，检验接口兼容性

#### F8: 报告生成

- **F8.1** 在终端输出 ASCII 格式的对比报告
  ```
  ╔══════════════════════════════════════════════════════╗
  ║         Arena Report: 实现一个 LRU Cache              ║
  ╠═══════════╦══════════╦════════╦═══════╦═════════════╣
  ║  Agent    ║   Time   ║ Lines  ║ Lint  ║   Status    ║
  ╠═══════════╬══════════╬════════╬═══════╬═════════════╣
  ║  Codex    ║   7.1s   ║   45   ║  0    ║  ✅ PASS    ║
  ║  Gemini   ║   8.4s   ║   52   ║  2    ║  ✅ PASS    ║
  ║  Claude   ║  12.3s   ║   38   ║  0    ║  ✅ PASS    ║
  ║  Knot     ║   SKIP   ║   -    ║  -    ║  ⏭️  SKIP   ║
  ╚═══════════╩══════════╩════════╩═══════╩═════════════╝
  ```
- **F8.2** 同时生成 Markdown 格式报告文件，保存到 `report/` 目录
- **F8.3** 报告内容包含：
  - 任务描述
  - 参赛 agent 列表及版本
  - 各 agent 的执行时间、代码行数、lint 结果、测试结果
  - 各 agent 生成的代码全文（可折叠）
  - diff 对比（两两对比代码差异）
- **F8.4** 支持 `--output json` 输出机器可读的 JSON 格式

## 4. 非功能需求

### 4.1 易用性

- 一条命令即可发起竞赛，零配置启动
- 首次运行时自动检测环境并给出安装/配置引导

### 4.2 可扩展性

- 新增 agent 只需添加配置，无需修改主逻辑
- agent 配置格式：
  ```yaml
  agents:
    codex:
      name: "Codex"
      check_cmd: "codex-internal --version"
      exec_cmd: "codex-internal exec --full-auto '{prompt}'"
      needs_git: true
      timeout: 300

    gemini:
      name: "Gemini"
      check_cmd: "gemini-internal --version"
      exec_cmd: "gemini-internal -p '{prompt}'"
      needs_git: false
      timeout: 300
  ```

### 4.3 健壮性

- 单个 agent 崩溃不影响整体流程
- 网络超时有重试机制（可选）
- 所有中间状态可恢复

### 4.4 兼容性

- macOS (ARM/Intel) + Linux
- tmux 3.x+
- Bash 5+ / Zsh 5+

## 5. 技术选型

| 组件 | 选型 | 理由 |
|------|------|------|
| 主控脚本 | **Bash** | 与 tmux 天然集成，无额外依赖 |
| 配置格式 | **YAML**（可选，初期用环境变量） | 可读性好，方便扩展 agent |
| tmux 编排 | **tmux CLI API** | `new-session`/`split-window`/`send-keys` |
| 结果收集 | **文件系统** | 每个 agent 写入独立目录 |
| 报告渲染 | **Bash printf + column** | 无依赖的 ASCII 表格 |

## 6. 项目结构

```
multi-agents-tests/
├── docs/
│   ├── multi-agent-tmux-ideas.md     # 创意方案总览
│   └── arena-requirements.md         # 本文档
├── arena/
│   ├── arena.sh                      # 主入口脚本
│   ├── lib/
│   │   ├── agents.sh                 # agent 检测与执行
│   │   ├── tmux.sh                   # tmux 会话管理
│   │   ├── collector.sh              # 结果收集
│   │   ├── evaluator.sh              # 自动评测
│   │   └── reporter.sh               # 报告生成
│   ├── config/
│   │   └── agents.yaml               # agent 配置
│   └── templates/
│       └── report.md                 # 报告模板
├── tasks/                            # 预设任务库
│   ├── lru-cache.md
│   ├── rest-api.md
│   └── sorting-algorithm.md
└── arena-runs/                       # 竞赛运行记录（gitignore）
```

## 7. 命令行接口设计

```
arena - Multi-Agent Coding Arena

用法:
  arena [OPTIONS] <PROMPT>
  arena [OPTIONS] --file <TASK_FILE>

参数:
  <PROMPT>                          编程任务描述

选项:
  -a, --agents <AGENTS>             参赛 agent，逗号分隔 (默认: 所有可用)
  -l, --lang <LANGUAGE>             指定编程语言 (默认: 不限)
  -t, --timeout <SECONDS>           单个 agent 超时时间 (默认: 300)
  -f, --file <TASK_FILE>            从文件读取任务描述
  -o, --output <FORMAT>             报告格式: text, markdown, json (默认: text)
      --layout <LAYOUT>             tmux 布局: grid, horizontal, vertical (默认: grid)
      --no-tmux                     不创建 tmux 会话，后台运行
      --no-eval                     跳过自动评测，只收集原始输出
      --run-dir <DIR>               指定运行目录 (默认: ./arena-runs)
  -h, --help                        显示帮助
  -v, --version                     显示版本
```

## 8. 用户交互流程

```
$ arena --agents codex,gemini --lang python "实现一个 LRU Cache，支持 get 和 put 操作"

🏟️  Multi-Agent Coding Arena
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

📋 任务: 实现一个 LRU Cache，支持 get 和 put 操作
🔤 语言: Python
⏱️  超时: 300s

🔍 检测 Agent 可用性...
  ✅ Codex    codex-internal v0.0.5
  ✅ Gemini   gemini-internal v1.9.0

📂 工作区: arena-runs/2026-04-02_200000_lru-cache/

🚀 启动竞赛! tmux session: arena-20260402

┌─────────────────────┬─────────────────────┐
│  🤖 Codex           │  🤖 Gemini          │
│  ⏳ Running...      │  ⏳ Running...      │
│                     │                     │
│  > Thinking...      │  > Generating...    │
│  > Writing code...  │  > class LRUCache:  │
│                     │                     │
└─────────────────────┴─────────────────────┘

⏱️  Codex 完成 (7.1s) | Gemini 完成 (8.4s)

📊 评测中...
  ▸ 语法检查...
  ▸ 运行测试...
  ▸ 统计代码...

╔══════════════════════════════════════════════╗
║              🏆 竞赛报告                      ║
╠═════════╦════════╦═══════╦═══════╦══════════╣
║  Agent  ║  Time  ║ Lines ║ Lint  ║  Tests   ║
╠═════════╬════════╬═══════╬═══════╬══════════╣
║  Codex  ║  7.1s  ║  45   ║  0    ║  5/5 ✅  ║
║  Gemini ║  8.4s  ║  52   ║  2W   ║  5/5 ✅  ║
╚═════════╩════════╩═══════╩═══════╩══════════╝

📄 完整报告: arena-runs/2026-04-02_200000_lru-cache/report/report.md
```

## 9. MVP 范围（第一版）

以最小可用为目标，第一版只实现核心功能：

| 优先级 | 功能 | 说明 |
|--------|------|------|
| P0 | F1.1 命令行 prompt | 最基础的任务输入 |
| P0 | F2.1 + F2.3 agent 自动检测 | 跳过不可用的 agent |
| P0 | F3.1 + F3.2 工作区隔离 | 每个 agent 独立 git 目录 |
| P0 | F4.1 + F4.2 tmux grid 布局 | 四宫格可视化 |
| P0 | F5.1 + F5.2 并行执行 + 超时 | 核心竞赛逻辑 |
| P0 | F6.1 + F6.2 + F6.3 结果收集 | 收集文件、耗时、输出 |
| P0 | F8.1 ASCII 报告 | 终端内对比表格 |
| P1 | F2.2 选择 agent | `--agents` 参数 |
| P1 | F7.1 语法检查 | lint 评分 |
| P1 | F8.2 Markdown 报告 | 持久化报告文件 |
| P2 | F1.2 文件输入 | `--file` 参数 |
| P2 | F1.3 语言指定 | `--lang` 参数 |
| P2 | F7.2 测试执行 | 自动跑测试 |
| P2 | F4.5 无 tmux 模式 | `--no-tmux` |
| P3 | F7.5 交叉测试 | 高级评测 |
| P3 | F8.4 JSON 输出 | 机器可读格式 |

## 10. 风险与约束

| 风险 | 影响 | 缓解措施 |
|------|------|----------|
| Agent 认证失效 | 某些 agent 无法参赛 | 启动前检测，跳过不可用的 agent |
| API 限流 / 排队 | 响应时间不稳定 | 记录时间但不作为唯一评判标准 |
| 各 CLI 输出格式不统一 | 结果收集困难 | 以文件系统为主要收集途径，stdout 为辅 |
| Codex 必须在 git 仓库中运行 | 工作区初始化复杂度增加 | 为每个 agent 自动 `git init` |
| prompt 过长超出 CLI 参数限制 | 任务传递失败 | 支持 `--file` 模式，通过文件传递 |
