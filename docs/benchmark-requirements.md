# Benchmark Dashboard（实时 Benchmark 看板）— 需求文档

## 1. 项目概述

### 1.1 一句话描述

一个命令行工具，对各 AI CLI 执行一系列标准化编程题，自动验证正确性并评分，最终生成多维度对比看板。

### 1.2 与其他方案的关系

| 维度 | Arena | Pipeline | Debate | Dispatcher | Benchmark |
|------|-------|----------|--------|------------|-----------|
| 模式 | 并行竞赛 | 串行流水线 | 交替对抗 | 并行协作 | **系统评测** |
| 任务 | 相同 | 相同 | 相同 | 不同子任务 | **标准题库** |
| 核心价值 | 对比评测 | 协作生产 | 辅助决策 | 分工提效 | **量化能力** |

### 1.3 核心价值

- **量化对比**：不靠主观感觉，用数据说话
- **自动验证**：每道题有预设测试，机器判定对错
- **多维评分**：耗时、正确性、代码行数综合评价
- **可复现**：相同题库、相同环境，随时重跑

## 2. 核心概念

- **题目（Problem）**：一道标准化编程题，包含 prompt、预期文件名、测试脚本
- **题库（Suite）**：一组题目的集合
- **Run**：一次完整的 benchmark 执行（所有 agent × 所有题目）
- **评分卡（Scorecard）**：每个 agent 在每道题上的成绩

## 3. 题目格式

每道题目是一个目录，包含固定文件结构：

```
problems/
  fizzbuzz/
    prompt.txt          # 给 agent 的 prompt
    test.sh             # 验证脚本，exit 0 = pass
    meta.txt            # 元信息：difficulty, expected_file, language
  fibonacci/
    prompt.txt
    test.sh
    meta.txt
```

### prompt.txt

```
编写一个 Python 函数 fizzbuzz(n)，返回从 1 到 n 的 FizzBuzz 列表。
- 能被 3 整除输出 "Fizz"
- 能被 5 整除输出 "Buzz"
- 能被 3 和 5 整除输出 "FizzBuzz"
- 其他输出数字字符串
将代码保存到 fizzbuzz.py 文件。
```

### test.sh

```bash
#!/usr/bin/env bash
# 在 agent 工作目录中执行
cd "$1"
python3 -c "
from fizzbuzz import fizzbuzz
result = fizzbuzz(15)
assert result[2] == 'Fizz'
assert result[4] == 'Buzz'
assert result[14] == 'FizzBuzz'
assert result[0] == '1'
print('PASS')
"
```

### meta.txt

```
difficulty: easy
language: python
expected_file: fizzbuzz.py
```

## 4. 功能需求

### F1: 题库管理

- **F1.1** 从 `problems/` 目录自动发现题目
- **F1.2** 解析 meta.txt 获取题目元信息
- **F1.3** 支持 `--problems` 指定子集

### F2: 执行引擎

- **F2.1** 每道题 × 每个 agent = 一个独立任务
- **F2.2** 同一道题的各 agent 并行执行
- **F2.3** 不同题目顺序执行（避免资源争抢）
- **F2.4** 每个任务有独立超时

### F3: 自动验证

- **F3.1** agent 完成后自动运行 test.sh
- **F3.2** 如果 agent 未生成文件，先尝试从 stdout 提取代码
- **F3.3** test.sh exit 0 = PASS，否则 = FAIL

### F4: 评分

- **F4.1** 正确性：PASS = 1, FAIL = 0
- **F4.2** 耗时：秒数
- **F4.3** 代码量：生成文件的总行数
- **F4.4** 综合得分：加权计算

### F5: 看板

- **F5.1** ASCII 表格看板，显示每个 agent × 每道题的成绩
- **F5.2** 汇总行：平均耗时、通过率、总分
- **F5.3** Markdown 详细报告
- **F5.4** CSV 数据导出（方便后续分析）

## 5. 命令行接口

```
benchmark — Multi-Agent Benchmark

用法:
  benchmark [OPTIONS]

选项:
  --agents <AGENT,...>         Agent 列表 (默认: 自动检测)
  --problems <DIR>             题库目录 (默认: ./problems)
  --suite <NAME,...>           运行指定题目 (默认: all)
  -t, --timeout <SECONDS>     每题超时 (默认: 120)
      --run-dir <DIR>          运行目录 (默认: ./bench-runs)
  -h, --help                   显示帮助
```

## 6. 输出示例

```
$ benchmark --agents codex,gemini

📊  Multi-Agent Benchmark v0.1.0
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

  Problems: 3 (fizzbuzz, fibonacci, reverse_string)
  Agents:   Codex, Gemini

━━ Running: fizzbuzz ━━━━━━━━━━━━━━━━
  ⏳ Codex  ...  ✅ PASS  (8s)
  ⏳ Gemini ...  ✅ PASS  (5s)

━━ Running: fibonacci ━━━━━━━━━━━━━━━
  ⏳ Codex  ...  ✅ PASS  (12s)
  ⏳ Gemini ...  ❌ FAIL  (6s)

━━ Running: reverse_string ━━━━━━━━━━
  ⏳ Codex  ...  ✅ PASS  (7s)
  ⏳ Gemini ...  ✅ PASS  (4s)

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
          BENCHMARK SCORECARD
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

  Problem          Codex        Gemini
  ───────────────  ───────────  ───────────
  fizzbuzz         ✅  8s       ✅  5s
  fibonacci        ✅ 12s       ❌  6s
  reverse_string   ✅  7s       ✅  4s
  ───────────────  ───────────  ───────────
  Pass Rate        3/3 100%     2/3  67%
  Avg Time         9.0s         5.0s
  Score            ★★★★★        ★★★☆☆
```

## 7. MVP 范围

| 优先级 | 功能 |
|--------|------|
| P0 | 题目目录结构 + 自动发现 |
| P0 | 每题各 agent 并行执行 |
| P0 | test.sh 自动验证 |
| P0 | stdout 代码提取（兼容 Gemini） |
| P0 | ASCII 评分卡看板 |
| P0 | Markdown 报告 + CSV 导出 |
| P1 | 综合加权评分 |
| P1 | 题目难度分级 |
| P2 | 历史对比（跨 run 趋势） |
