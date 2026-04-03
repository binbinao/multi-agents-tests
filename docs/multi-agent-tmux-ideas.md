# Multi-Agent + tmux 创意方案

> 基于 claude-cli、codex-cli、gemini-cli、knot-cli 四个 AI CLI 工具，结合 tmux 实现多智能体协作。

## CLI 现状

| CLI | 包名 | 版本 | 非交互命令 | 底层模型 |
|-----|------|------|-----------|---------|
| Claude CLI | `@tencent/claude-code-internal` | 1.1.2 | `claude-internal -p "prompt"` | Claude-4.5-Sonnet / GLM-4.7 |
| Codex CLI | `@tencent/codex-internal` | 0.0.5 | `codex-internal exec "prompt"` | gpt-5.x 系列 / GLM-4.7 / DeepSeek-v3.1 |
| Gemini CLI | `@tencent/gemini-cli-internal` | 1.9.0 | `gemini-internal -p "prompt"` | Gemini |
| Knot CLI | `knot-cli` (Go binary) | 0.8.3 | `knot-cli -p "prompt"` | 内部模型 |

## 方案一：Multi-Agent Coding Arena（多智能体编程擂台）

**目标**：同一编程任务，多个 AI 同时作答，实时对比速度和质量。

**实现思路**：
1. tmux 分 N 个 pane，每个 pane 运行一个 CLI
2. 主控脚本向所有 pane 同时发送相同的 prompt
3. 各 agent 独立完成任务，输出到各自的工作目录
4. 任务完成后自动运行 diff / 测试 / 评分脚本

**适用场景**：
- 算法题对比（LeetCode 风格）
- 代码重构对比
- 多模型能力评测

**示例命令**：

```bash
tmux new-session -d -s arena

# 分四个 pane
tmux split-window -h
tmux split-window -v
tmux select-pane -t 0
tmux split-window -v

# 分别在各 pane 中执行
tmux send-keys -t arena:0.0 'cd /tmp/arena/codex && codex-internal exec --full-auto "实现一个 LRU Cache"' Enter
tmux send-keys -t arena:0.1 'cd /tmp/arena/gemini && gemini-internal -p "实现一个 LRU Cache"' Enter
tmux send-keys -t arena:0.2 'cd /tmp/arena/claude && claude-internal -p "实现一个 LRU Cache"' Enter
tmux send-keys -t arena:0.3 'cd /tmp/arena/knot && knot-cli -p "实现一个 LRU Cache"' Enter
```

## 方案二：AI 流水线（Pipeline）

**目标**：多个 agent 串联协作，上一步的输出作为下一步的输入，形成自动化代码生产线。

**流程设计**：

```
[Gemini: 生成代码] → [Codex: Review & 优化] → [Claude: 编写测试] → [Knot: 执行测试 & 汇总]
```

**实现思路**：
1. tmux 4 个 pane 展示每个阶段的实时状态
2. 主控脚本按顺序调用各 CLI 的非交互模式
3. 每个阶段的输出写入中间文件，作为下一阶段的输入
4. 最终 pane 展示汇总报告

**示例流程**：

```bash
# Stage 1: Gemini 生成代码
gemini-internal -p "用 Python 实现一个 REST API 框架" > /tmp/pipeline/stage1_code.py

# Stage 2: Codex 审查优化
codex-internal exec "审查并优化以下代码：$(cat /tmp/pipeline/stage1_code.py)" > /tmp/pipeline/stage2_review.md

# Stage 3: Claude 生成测试
claude-internal -p "为以下代码编写单元测试：$(cat /tmp/pipeline/stage1_code.py)" > /tmp/pipeline/stage3_test.py

# Stage 4: Knot 执行测试
knot-cli -p "运行以下测试并生成报告：$(cat /tmp/pipeline/stage3_test.py)"
```

## 方案三：多智能体辩论赛

**目标**：让不同 AI 就技术方案展开多轮辩论，辅助技术决策。

**实现思路**：
1. tmux 左右分屏，各跑一个 CLI
2. 主控脚本给 A 方出正方观点，给 B 方出反方观点
3. 把 A 的观点喂给 B 反驳，再把 B 的反驳喂给 A，循环 N 轮
4. 最终由第三个 agent 做裁判总结

**辩题示例**：
- "微服务 vs 单体架构"
- "SQL vs NoSQL"
- "Rust vs Go 做后端"
- "Monorepo vs Polyrepo"

**伪代码**：

```bash
TOPIC="微服务 vs 单体架构"

# Round 1
A_OPINION=$(gemini-internal -p "请论述微服务架构的优势，200字以内")
B_OPINION=$(codex-internal exec "请论述单体架构的优势，200字以内")

# Round 2: 交叉反驳
A_REBUTTAL=$(gemini-internal -p "对方认为：${B_OPINION}。请反驳，200字以内")
B_REBUTTAL=$(codex-internal exec "对方认为：${A_OPINION}。请反驳，200字以内")

# 裁判总结
claude-internal -p "以下是关于 ${TOPIC} 的辩论，请做裁判总结：
正方：${A_OPINION} / ${A_REBUTTAL}
反方：${B_OPINION} / ${B_REBUTTAL}"
```

## 方案四：并行任务分发器（Task Dispatcher）

**目标**：将大型项目拆解为子任务，分发给不同 agent 并行执行，最后汇总。

**实现思路**：
1. 定义任务清单（JSON/YAML）
2. 主控脚本读取任务清单，按 agent 能力分配
3. tmux 多 pane 并行执行，每个 pane 展示一个 agent 的进度
4. 所有任务完成后，合并产出物

**任务分配示例**：

```yaml
project: "Todo App"
tasks:
  - agent: codex
    task: "用 Express.js 实现 REST API，包含 CRUD 操作"
    output: backend/

  - agent: gemini
    task: "用 React 实现前端界面，包含任务列表和表单"
    output: frontend/

  - agent: claude
    task: "编写项目 README 和 API 文档"
    output: docs/

  - agent: knot
    task: "编写 E2E 测试和 CI/CD 配置"
    output: tests/
```

## 方案五：实时 Benchmark Dashboard

**目标**：持续对比各 CLI 的性能指标，形成可视化看板。

**监控维度**：
- 响应时间（首 token / 总耗时）
- Token 消耗
- 代码正确性（自动运行测试）
- 代码质量（lint 评分）

**实现思路**：
1. tmux 顶部 pane 显示实时统计表格
2. 下方 pane 轮询执行 benchmark 任务
3. 结果写入 CSV/SQLite，用脚本渲染 ASCII 图表

**仪表盘布局**：

```
┌─────────────────────────────────────────────────────────┐
│              Multi-Agent Benchmark Dashboard             │
│  ┌────────────┬──────────┬────────┬────────┬──────────┐ │
│  │   Agent    │ Avg Time │ Tokens │ Pass % │  Score   │ │
│  ├────────────┼──────────┼────────┼────────┼──────────┤ │
│  │ Claude     │  12.3s   │  4.2k  │  92%   │  ★★★★☆  │ │
│  │ Codex      │   7.1s   │  4.9k  │  88%   │  ★★★★☆  │ │
│  │ Gemini     │   8.4s   │  3.8k  │  90%   │  ★★★★☆  │ │
│  │ Knot       │   5.2s   │  2.1k  │  85%   │  ★★★☆☆  │ │
│  └────────────┴──────────┴────────┴────────┴──────────┘ │
├─────────────┬─────────────┬─────────────┬───────────────┤
│  [Claude]   │  [Codex]    │  [Gemini]   │   [Knot]      │
│  Running... │  Done ✓     │  Running... │   Done ✓      │
│             │             │             │               │
└─────────────┴─────────────┴─────────────┴───────────────┘
```

## 快速开始

### 前置条件

```bash
# 确认工具已安装
claude-internal --version   # 需要工蜂 OAuth 或 CODEBUDDY_API_KEY
codex-internal --version    # 需要在 git 仓库中运行
gemini-internal --version   # 开箱即用
knot-cli --version          # 需要 knot-cli doctor --fix 修复认证
tmux -V                     # 需要 tmux 3.x+
```

### 各 CLI 注意事项

- **Claude CLI**：`-p` 模式需要 `CODEBUDDY_API_KEY` 环境变量，仅支持非交互模式
- **Codex CLI**：必须在 git 仓库目录下运行，推荐加 `--full-auto` 参数
- **Gemini CLI**：`-p` 模式直接可用，最为简单
- **Knot CLI**：需要先通过 `knot-cli doctor --fix` 完成认证配置
