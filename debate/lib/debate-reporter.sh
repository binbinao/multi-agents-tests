#!/usr/bin/env bash
# Debate report generation: terminal display and Markdown file.
# Compatible with bash 3.2+.

# ── Terminal display helpers ──────────────────────────

print_section_header() {
  local title="$1"
  echo ""
  printf "\033[1;33m  ━━ %s ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m\n" "$title"
  echo ""
}

print_speech() {
  local side_icon="$1"   # 🔴 or 🔵
  local side_label="$2"  # [Codex/正方]
  local prefix="$3"      # "" or "反驳反方:"
  local content="$4"

  printf "  %s \033[1m%s\033[0m %s\n" "$side_icon" "$side_label" "$prefix"
  echo ""
  # Indent each line
  echo "$content" | while IFS= read -r line; do
    echo "    $line"
  done
  echo ""
}

print_judge_verdict() {
  local judge_label="$1"
  local content="$2"

  print_section_header "裁判总结"
  printf "  🏛  \033[1m%s\033[0m\n\n" "$judge_label"
  echo "$content" | while IFS= read -r line; do
    echo "    $line"
  done
  echo ""
}

# ── ASCII summary ─────────────────────────────────────

debate_report_ascii() {
  local run_dir="$1"
  local topic="$2"
  local pro_agent="$3"
  local con_agent="$4"
  local judge_agent="$5"
  local rounds="$6"

  local pro_name con_name judge_name
  pro_name=$(agent_display_name "$pro_agent")
  con_name=$(agent_display_name "$con_agent")
  judge_name=$(agent_display_name "$judge_agent")

  echo ""
  printf "\033[1;33m  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m\n"
  printf "\033[1;33m  Debate Summary\033[0m\n"
  printf "\033[1;33m  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m\n"
  echo "  Topic:  $topic"
  printf "  Pro:    \033[31m%s\033[0m | Con: \033[34m%s\033[0m | Judge: %s\n" "$pro_name" "$con_name" "$judge_name"
  echo "  Rounds: $rounds"
  echo ""

  # Timing summary
  local total_time=0
  local r=1
  while [ "$r" -le "$rounds" ]; do
    for side in pro con; do
      local speech_dir="$run_dir/round_${r}_${side}"
      if [ -f "$speech_dir/.start_time" ] && [ -f "$speech_dir/.end_time" ]; then
        local st et
        st=$(cat "$speech_dir/.start_time")
        et=$(cat "$speech_dir/.end_time")
        total_time=$((total_time + et - st))
      fi
    done
    r=$((r + 1))
  done

  local judge_dir="$run_dir/judge"
  if [ -f "$judge_dir/.start_time" ] && [ -f "$judge_dir/.end_time" ]; then
    local st et
    st=$(cat "$judge_dir/.start_time")
    et=$(cat "$judge_dir/.end_time")
    total_time=$((total_time + et - st))
  fi

  echo "  Total time: ${total_time}s"
  printf "\033[1;33m  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m\n"
}

# ── Markdown report ───────────────────────────────────

debate_report_markdown() {
  local run_dir="$1"
  local topic="$2"
  local pro_agent="$3"
  local con_agent="$4"
  local judge_agent="$5"
  local pro_position="$6"
  local con_position="$7"
  local rounds="$8"

  local report_dir="$run_dir/report"
  mkdir -p "$report_dir"
  local report_file="$report_dir/report.md"

  local pro_name con_name judge_name
  pro_name=$(agent_display_name "$pro_agent")
  con_name=$(agent_display_name "$con_agent")
  judge_name=$(agent_display_name "$judge_agent")

  local timestamp
  timestamp=$(date '+%Y-%m-%d %H:%M:%S')

  {
    echo "# Debate Report"
    echo ""
    echo "- **Time**: $timestamp"
    echo "- **Topic**: $topic"
    echo "- **Pro**: $pro_name — $pro_position"
    echo "- **Con**: $con_name — $con_position"
    echo "- **Judge**: $judge_name"
    echo "- **Rounds**: $rounds"
    echo ""
    echo "---"

    local r=1
    while [ "$r" -le "$rounds" ]; do
      echo ""
      if [ "$r" = "1" ]; then
        echo "## Round $r: Opening Statement"
      else
        echo "## Round $r: Rebuttal"
      fi

      for side in pro con; do
        local speech_file="$run_dir/round_${r}_${side}/speech.txt"
        local label agent_name position
        if [ "$side" = "pro" ]; then
          label="🔴 Pro"
          agent_name="$pro_name"
          position="$pro_position"
        else
          label="🔵 Con"
          agent_name="$con_name"
          position="$con_position"
        fi

        echo ""
        echo "### $label ($agent_name) — $position"
        echo ""
        if [ -f "$speech_file" ]; then
          cat "$speech_file"
        else
          echo "*No response*"
        fi
      done

      r=$((r + 1))
    done

    echo ""
    echo "---"
    echo ""
    echo "## Judge Verdict ($judge_name)"
    echo ""
    local verdict_file="$run_dir/judge/speech.txt"
    if [ -f "$verdict_file" ]; then
      cat "$verdict_file"
    else
      echo "*No verdict*"
    fi

  } > "$report_file"

  echo ""
  echo "  Report saved: $report_file"
}
