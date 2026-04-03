# Task Dispatcher（并行任务分发器）— 需求文档

## 1. 项目概述

### 1.1 一句话描述

一个命令行工具，读取任务清单文件，将各子任务分配给不同 AI agent 并行执行，最后汇总所有产出物到统一输出目录，并生成执行报告。

### 1.2 与其他方案的关系

| 维度 | Arena | Pipeline | Debate | Dispatcher |
|------|-------|----------|--------|------------|
| 模式 | 并行竞赛 | 串行流水线 | 交替对抗 | 并行协作 |
| 任务 | 相同 | 相同（逐阶段加工） | 相同（辩题） | **不同子任务** |
| 数据流 | 无 | 单向传递 | 双向交叉 | **独立 → 合并** |
| 核心价值 | 对比评测 | 协作生产 | 辅助决策 | **分工提效** |

### 1.3 核心价值

- **分工协作**：将大型项目拆解成子任务，多 agent 并行完成
- **灵活分配**：可指定每个子任务使用哪个 agent，或自动轮询分配
- **产出合并**：所有子任务结果自动汇聚到统一目录

## 2. 核心概念

- **任务文件（Taskfile）**：描述项目名称、全局上下文和子任务列表的纯文本文件
- **子任务（Task）**：一个独立的工作项，包含 prompt、指定 agent（可选）、输出目录
- **分派（Dispatch）**：主控脚本将子任务分配给可用 agent 并行执行
- **合并（Merge）**：执行完成后将各子任务产出物复制到统一输出目录

## 3. 任务文件格式

采用简单的纯文本格式（不依赖 YAML/JSON 解析器），易于手写：

```
# 项目名称
project: Todo App

# 全局上下文（可选，注入到每个子任务 prompt 前）
context: 技术栈使用 TypeScript，代码风格遵循 ESLint recommended

# 子任务列表
---
agent: codex
output: backend/
task: 用 Express.js + TypeScript 实现 REST API，包含 Todo 的 CRUD 操作，端口 3001
---
agent: gemini
output: frontend/
task: 用 React + TypeScript 实现前端界面，包含任务列表展示和新增表单
---
output: docs/
task: 编写项目 README，包含项目说明、安装步骤、API 文档
---
output: tests/
task: 为 Todo REST API 编写 Jest 集成测试
```

规则：
- `project:` 项目名称（必需）
- `context:` 全局上下文（可选），自动注入每个子任务
- `---` 分隔子任务
- 每个子任务支持字段：`agent:`（可选）、`output:`（必需）、`task:`（必需）
- 未指定 agent 的子任务自动轮询分配可用 agent

## 4. 功能需求

### F1: 任务文件解析

- **F1.1** 解析上述纯文本格式
- **F1.2** 校验必需字段（project、至少一个 task）
- **F1.3** 全局 context 自动注入每个子任务 prompt

### F2: Agent 分配

- **F2.1** 优先使用子任务指定的 agent
- **F2.2** 未指定 agent 的子任务自动轮询可用 agent
- **F2.3** 如果指定的 agent 不可用，自动回退到其他可用 agent

### F3: 并行执行

- **F3.1** 所有子任务并行启动
- **F3.2** 每个子任务独立工作目录
- **F3.3** 支持全局超时 `--timeout`

### F4: 产出合并

- **F4.1** 每个子任务按 `output:` 目录合并到统一输出
- **F4.2** 输出目录结构与 taskfile 定义一致

### F5: 报告

- **F5.1** 终端实时显示各子任务状态
- **F5.2** ASCII 汇总表格
- **F5.3** Markdown 详细报告

## 5. 命令行接口

```
dispatcher — Parallel Task Dispatcher

用法:
  dispatcher [OPTIONS] <TASKFILE>

选项:
  --agents <AGENT,...>         可用 agent 列表 (默认: 自动检测)
  -t, --timeout <SECONDS>     全局超时 (默认: 180)
      --run-dir <DIR>          运行目录 (默认: ./dispatch-runs)
  -o, --output <DIR>           最终合并输出目录 (默认: <run-dir>/output)
  -h, --help                   显示帮助
  -v, --version                显示版本

示例:
  dispatcher tasks/todo-app.tasks
  dispatcher --agents codex,gemini --timeout 300 tasks/fullstack.tasks
```

## 6. 用户交互流程

```
$ dispatcher tasks/todo-app.tasks

📦  Task Dispatcher v0.1.0
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

📋 Project: Todo App
📝 Tasks:   4
🤖 Agents:  Codex, Gemini

  #1 [Codex]  backend/   用 Express.js 实现 REST API...
  #2 [Gemini] frontend/  用 React 实现前端界面...
  #3 [Codex]  docs/      编写项目 README...
  #4 [Gemini] tests/     编写 Jest 集成测试...

━━ Dispatching ━━━━━━━━━━━━━━━

  ⏳ #1 [Codex]  backend/   running...
  ⏳ #2 [Gemini] frontend/  running...
  ⏳ #3 [Codex]  docs/      running...
  ⏳ #4 [Gemini] tests/     running...

  ✅ #3 [Codex]  docs/      done (12s, 1 file)
  ✅ #1 [Codex]  backend/   done (45s, 6 files)
  ✅ #2 [Gemini] frontend/  done (38s, 5 files)
  ✅ #4 [Gemini] tests/     done (28s, 3 files)

━━ Summary ━━━━━━━━━━━━━━━━━━━

  #  Agent   Output      Time   Files  Lines
  1  Codex   backend/    45s    6      280
  2  Gemini  frontend/   38s    5      210
  3  Codex   docs/       12s    1      45
  4  Gemini  tests/      28s    3      120

  Total: 4 tasks, 15 files, 655 lines, 45s (wall)

  Output merged to: dispatch-runs/xxx/output/
```

## 7. MVP 范围

| 优先级 | 功能 |
|--------|------|
| P0 | 任务文件解析（纯文本格式） |
| P0 | 自动检测 agent + 轮询分配 |
| P0 | 并行执行 + 超时 |
| P0 | 产出合并到统一输出目录 |
| P0 | ASCII 汇总 + Markdown 报告 |
| P1 | 全局 context 注入 |
| P1 | 指定 agent 不可用时自动回退 |
| P2 | 任务间依赖 |
