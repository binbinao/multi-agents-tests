#!/usr/bin/env bash
# Multi-round debate logic and prompt builders.
# Compatible with bash 3.2+.

# ── Prompt builders ───────────────────────────────────

# Round 1: Opening statement — state your position
prompt_opening() {
  local side="$1"       # "pro" or "con"
  local topic="$2"
  local position="$3"   # e.g. "Rust" or "Go"
  local lang="$4"       # "zh" or "en"

  if [ "$lang" = "zh" ]; then
    cat <<EOF
你正在参加一场技术辩论赛。

辩题：${topic}
你的立场：支持「${position}」
你的角色：${side}方

请做开场陈述，阐述你支持「${position}」的核心理由。
要求：
- 300字以内
- 列出 3-5 个核心论点
- 论据充分，有实际案例支撑
- 只输出你的发言内容，不要输出任何其他内容
EOF
  else
    cat <<EOF
You are participating in a tech debate.

Topic: ${topic}
Your position: Support "${position}"
Your role: ${side}

Please make your opening statement explaining why you support "${position}".
Requirements:
- Under 300 words
- List 3-5 core arguments
- Provide concrete evidence and real-world examples
- Only output your speech, nothing else
EOF
  fi
}

# Round N (N>1): Rebuttal — counter the opponent's argument
prompt_rebuttal() {
  local side="$1"
  local topic="$2"
  local position="$3"
  local opponent_position="$4"
  local opponent_speech="$5"
  local round_num="$6"
  local lang="$7"

  if [ "$lang" = "zh" ]; then
    cat <<EOF
你正在参加一场技术辩论赛，现在是第 ${round_num} 轮。

辩题：${topic}
你的立场：支持「${position}」
对方立场：支持「${opponent_position}」

对方刚才的发言：
---
${opponent_speech}
---

请针对对方的观点进行反驳，同时补充你的新论据。
要求：
- 300字以内
- 先反驳对方最薄弱的论点
- 再补充 1-2 个新论据
- 语气坚定但理性
- 只输出你的发言内容，不要输出任何其他内容
EOF
  else
    cat <<EOF
You are in round ${round_num} of a tech debate.

Topic: ${topic}
Your position: Support "${position}"
Opponent's position: Support "${opponent_position}"

Opponent's last speech:
---
${opponent_speech}
---

Please rebut the opponent's arguments and add new evidence for your side.
Requirements:
- Under 300 words
- First counter their weakest argument
- Then add 1-2 new supporting points
- Be firm but rational
- Only output your speech, nothing else
EOF
  fi
}

# Judge: Final verdict
prompt_judge() {
  local topic="$1"
  local pro_position="$2"
  local con_position="$3"
  local full_transcript="$4"
  local lang="$5"

  if [ "$lang" = "zh" ]; then
    cat <<EOF
你是一场技术辩论赛的裁判。

辩题：${topic}
正方立场：${pro_position}
反方立场：${con_position}

以下是完整的辩论记录：
---
${full_transcript}
---

请做裁判总结：
1. 分别总结正方和反方的核心论点（各 2-3 句）
2. 指出双方各自的优势和不足
3. 给出你的最终判定和推荐建议
4. 总字数 300 字以内
5. 只输出裁判总结，不要输出任何其他内容
EOF
  else
    cat <<EOF
You are the judge of a tech debate.

Topic: ${topic}
Pro position: ${pro_position}
Con position: ${con_position}

Full debate transcript:
---
${full_transcript}
---

Please provide your verdict:
1. Summarize each side's core arguments (2-3 sentences each)
2. Point out strengths and weaknesses of each side
3. Give your final ruling and recommendation
4. Under 300 words total
5. Only output the verdict, nothing else
EOF
  fi
}

# ── Parse "A vs B" topic ──────────────────────────────

parse_topic_sides() {
  local topic="$1"
  # Extract "A vs B" from topic, stripping trailing description.
  # Handles: "Rust vs Go 做后端开发", "SQL vs NoSQL", "微服务 vs 单体架构：xxx"
  local core
  core=$(echo "$topic" | sed -E 's/[：:，,].*//')

  TOPIC_PRO=$(echo "$core" | sed -E 's/[[:space:]]+(vs\.?|VS\.?|versus|还是|对比)[[:space:]]+.*//' | sed 's/^[[:space:]]*//' | sed 's/[[:space:]]*$//')
  TOPIC_CON=$(echo "$core" | sed -E 's/.*[[:space:]]+(vs\.?|VS\.?|versus|还是|对比)[[:space:]]+//' | sed 's/^[[:space:]]*//' | sed 's/[[:space:]]*$//')

  # Strip trailing description from con side (e.g. "Go 做后端开发" -> "Go")
  # If con starts with ASCII/alphanumeric followed by Chinese, keep only the leading part
  local con_trimmed
  con_trimmed=$(echo "$TOPIC_CON" | sed -E 's/^([A-Za-z0-9]+)[[:space:]]+.*/\1/')
  if [ "$con_trimmed" != "$TOPIC_CON" ] && [ -n "$con_trimmed" ]; then
    TOPIC_CON="$con_trimmed"
  fi
  # Also try trimming pro side
  local pro_trimmed
  pro_trimmed=$(echo "$TOPIC_PRO" | sed -E 's/^([A-Za-z0-9]+)[[:space:]]+.*/\1/')
  if [ "$pro_trimmed" != "$TOPIC_PRO" ] && [ -n "$pro_trimmed" ]; then
    TOPIC_PRO="$pro_trimmed"
  fi

  # Fallback if no "vs" found
  if [ "$TOPIC_PRO" = "$core" ] || [ -z "$TOPIC_CON" ]; then
    TOPIC_PRO="正方"
    TOPIC_CON="反方"
  fi
}

# ── Execute one side's speech ─────────────────────────

execute_speech() {
  local agent="$1"
  local prompt="$2"
  local workdir="$3"
  local timeout="$4"

  mkdir -p "$workdir"

  if [ "$(agent_needs_git "$agent")" = "true" ]; then
    if [ ! -d "$workdir/.git" ]; then
      (cd "$workdir" && git init -q && git commit --allow-empty -m "init" -q 2>/dev/null)
    fi
  fi

  local exec_cmd
  exec_cmd=$(agent_build_exec_cmd "$agent" "$prompt" "$workdir")

  date +%s > "$workdir/.start_time"
  eval "$exec_cmd" >/dev/null 2>&1
  date +%s > "$workdir/.end_time"

  # Return the output (strip agent metadata noise)
  if [ -f "$workdir/output.log" ]; then
    _clean_agent_output "$workdir/output.log"
  fi
}

# Extract the meaningful speech from agent output.
# For Codex: the response appears after "codex\n" and before "tokens used".
#   It is then repeated after "tokens used\n<number>". We take the first copy.
# For Gemini: the response follows after MCP warnings.
_clean_agent_output() {
  local logfile="$1"
  local content
  content=$(cat "$logfile")

  # Detect if this is Codex output
  if echo "$content" | grep -q '^OpenAI Codex'; then
    # Extract text between the first "codex" label and "tokens used"
    local speech
    speech=$(echo "$content" | awk '
      /^codex$/ { found=1; next }
      /^tokens used/ { if (found) exit }
      found { print }
    ')
    if [ -n "$speech" ]; then
      echo "$speech" | sed '/^[[:space:]]*$/d'
      return
    fi
  fi

  # Detect if this is Gemini output (MCP warnings may be on same line as content)
  if echo "$content" | grep -q 'MCP issues detected\|Skill conflict detected'; then
    echo "$content" \
      | sed 's/MCP issues detected\. Run \/mcp list for status\.//' \
      | sed 's/Skill conflict detected: "[^"]*" from "[^"]*" is overriding the same skill from "[^"]*"\.//' \
      | sed '/^[[:space:]]*$/d'
    return
  fi

  # Fallback: return as-is, stripped of blank lines
  echo "$content" | sed '/^[[:space:]]*$/d'
}
