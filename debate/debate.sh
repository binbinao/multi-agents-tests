#!/usr/bin/env bash
#
# debate.sh — Multi-Agent Debate
#
# Usage:
#   debate.sh [OPTIONS] <TOPIC>
#
# Compatible with bash 3.2+ (macOS default).

set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

source "$PROJECT_ROOT/lib/agents.sh"
source "$SCRIPT_DIR/lib/rounds.sh"
source "$SCRIPT_DIR/lib/debate-reporter.sh"

# ── Defaults ──────────────────────────────────────────
DEBATE_VERSION="0.1.0"
TIMEOUT=120
RUN_DIR="$PROJECT_ROOT/debate-runs"
TOPIC=""
TASK_FILE=""
PRO_POSITION=""
CON_POSITION=""
PRO_AGENT=""
CON_AGENT=""
JUDGE_AGENT=""
ROUNDS=2
LANG_OPT="zh"

# ── Usage ─────────────────────────────────────────────
usage() {
  cat <<EOF

  debate — Multi-Agent Debate v${DEBATE_VERSION}

  Usage:
    debate [OPTIONS] <TOPIC>

  Options:
    --pro <POSITION>            Pro-side position (default: auto from topic)
    --con <POSITION>            Con-side position (default: auto from topic)
    --pro-agent <AGENT>         Pro-side agent
    --con-agent <AGENT>         Con-side agent
    --judge-agent <AGENT>       Judge agent
    -r, --rounds <N>            Number of rounds (default: 2)
    -t, --timeout <SECONDS>     Per-speech timeout (default: 120)
    -f, --file <FILE>           Read topic from file
        --lang <LANG>           Debate language: zh, en (default: zh)
        --run-dir <DIR>         Custom run directory (default: ./debate-runs)
    -h, --help                  Show this help
    -v, --version               Show version

  Examples:
    debate "微服务 vs 单体架构"
    debate --rounds 3 "Rust vs Go for backend development"
    debate --pro-agent codex --con-agent gemini "SQL vs NoSQL"

EOF
  exit 0
}

# ── Argument Parsing ──────────────────────────────────
parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --pro)       PRO_POSITION="$2"; shift 2 ;;
      --con)       CON_POSITION="$2"; shift 2 ;;
      --pro-agent) PRO_AGENT="$2"; shift 2 ;;
      --con-agent) CON_AGENT="$2"; shift 2 ;;
      --judge-agent) JUDGE_AGENT="$2"; shift 2 ;;
      -r|--rounds) ROUNDS="$2"; shift 2 ;;
      -t|--timeout) TIMEOUT="$2"; shift 2 ;;
      -f|--file)   TASK_FILE="$2"; shift 2 ;;
      --lang)      LANG_OPT="$2"; shift 2 ;;
      --run-dir)   RUN_DIR="$2"; shift 2 ;;
      -h|--help)   usage ;;
      -v|--version) echo "debate v${DEBATE_VERSION}"; exit 0 ;;
      -*)          echo "Unknown option: $1"; usage ;;
      *)           TOPIC="$1"; shift ;;
    esac
  done

  if [ -n "$TASK_FILE" ]; then
    if [ ! -f "$TASK_FILE" ]; then
      echo "  ERROR: File not found: $TASK_FILE"
      exit 1
    fi
    TOPIC=$(cat "$TASK_FILE")
  fi

  if [ -z "$TOPIC" ]; then
    echo "  ERROR: No topic provided."
    usage
  fi
}

# ── Slug ──────────────────────────────────────────────
make_run_slug() {
  local topic="$1"
  local ts
  ts=$(date '+%Y%m%d_%H%M%S')
  local slug
  slug=$(echo "$topic" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9 ]//g' | awk '{for(i=1;i<=NF&&i<=5;i++) printf "%s-", $i}' | sed 's/-$//')
  [ -z "$slug" ] && slug="debate"
  echo "${ts}_${slug}"
}

# ── Helpers ───────────────────────────────────────────
_nth_word() {
  echo "$1" | awk -v n="$((${2}+1))" '{print $n}'
}

_word_count() {
  echo "$1" | wc -w | tr -d ' '
}

# ── Main ──────────────────────────────────────────────
main() {
  parse_args "$@"

  echo ""
  printf "\033[1;35m  ╔══════════════════════════════════════════════════╗\033[0m\n"
  printf "\033[1;35m  ║       Multi-Agent Debate v%-22s║\033[0m\n" "$DEBATE_VERSION"
  printf "\033[1;35m  ╚══════════════════════════════════════════════════╝\033[0m\n"
  echo ""
  echo "  Topic:   $TOPIC"
  echo "  Rounds:  $ROUNDS"
  echo "  Timeout: ${TIMEOUT}s per speech"

  # ── Step 1: Detect agents ──
  local agent_filter=""
  [ -n "$PRO_AGENT" ] && agent_filter="$PRO_AGENT"
  [ -n "$CON_AGENT" ] && agent_filter="$agent_filter $CON_AGENT"
  [ -n "$JUDGE_AGENT" ] && agent_filter="$agent_filter $JUDGE_AGENT"

  agents_detect $agent_filter

  local agents="$AVAILABLE_AGENTS"
  local agent_count
  agent_count=$(_word_count "$agents")

  if [ "$agent_count" -lt 2 ] && [ -z "$PRO_AGENT" ]; then
    echo "  ERROR: Need at least 2 agents for a debate."
    exit 1
  fi

  # ── Step 2: Assign roles ──
  if [ -z "$PRO_AGENT" ]; then
    PRO_AGENT=$(_nth_word "$agents" 0)
  fi
  if [ -z "$CON_AGENT" ]; then
    CON_AGENT=$(_nth_word "$agents" 1)
  fi
  if [ -z "$JUDGE_AGENT" ]; then
    if [ "$agent_count" -ge 3 ]; then
      JUDGE_AGENT=$(_nth_word "$agents" 2)
    else
      JUDGE_AGENT="$PRO_AGENT"
    fi
  fi

  # ── Step 3: Parse topic sides ──
  if [ -z "$PRO_POSITION" ] || [ -z "$CON_POSITION" ]; then
    parse_topic_sides "$TOPIC"
    [ -z "$PRO_POSITION" ] && PRO_POSITION="$TOPIC_PRO"
    [ -z "$CON_POSITION" ] && CON_POSITION="$TOPIC_CON"
  fi

  local pro_name con_name judge_name
  pro_name=$(agent_display_name "$PRO_AGENT")
  con_name=$(agent_display_name "$CON_AGENT")
  judge_name=$(agent_display_name "$JUDGE_AGENT")

  echo ""
  printf "  \033[31m🔴 Pro:   %s — %s\033[0m\n" "$pro_name" "$PRO_POSITION"
  printf "  \033[34m🔵 Con:   %s — %s\033[0m\n" "$con_name" "$CON_POSITION"
  printf "  🏛  Judge: %s\n" "$judge_name"

  # ── Step 4: Create run directory ──
  local run_slug
  run_slug=$(make_run_slug "$TOPIC")
  local run_dir="$RUN_DIR/$run_slug"
  mkdir -p "$run_dir"
  echo "$TOPIC" > "$run_dir/topic.txt"

  echo ""
  echo "  Run dir: $run_dir"

  # ── Step 5: Run debate rounds ──
  local pro_last_speech=""
  local con_last_speech=""
  local full_transcript=""

  local round=1
  while [ "$round" -le "$ROUNDS" ]; do
    if [ "$round" = "1" ]; then
      print_section_header "Round $round: 开场陈述"

      # Round 1: both sides give opening statements in parallel
      local pro_prompt con_prompt
      pro_prompt=$(prompt_opening "pro" "$TOPIC" "$PRO_POSITION" "$LANG_OPT")
      con_prompt=$(prompt_opening "con" "$TOPIC" "$CON_POSITION" "$LANG_OPT")

      local pro_dir="$run_dir/round_${round}_pro"
      local con_dir="$run_dir/round_${round}_con"

      # Run in parallel
      execute_speech "$PRO_AGENT" "$pro_prompt" "$pro_dir" "$TIMEOUT" > "$pro_dir.tmp" 2>/dev/null &
      local pro_pid=$!
      execute_speech "$CON_AGENT" "$con_prompt" "$con_dir" "$TIMEOUT" > "$con_dir.tmp" 2>/dev/null &
      local con_pid=$!

      wait "$pro_pid" 2>/dev/null || true
      wait "$con_pid" 2>/dev/null || true

      pro_last_speech=$(cat "$pro_dir.tmp" 2>/dev/null)
      con_last_speech=$(cat "$con_dir.tmp" 2>/dev/null)
      rm -f "$pro_dir.tmp" "$con_dir.tmp"

      # Save speeches
      echo "$pro_last_speech" > "$pro_dir/speech.txt"
      echo "$con_last_speech" > "$con_dir/speech.txt"

      # Display
      print_speech "🔴" "[$pro_name/正方]" "" "$pro_last_speech"
      print_speech "🔵" "[$con_name/反方]" "" "$con_last_speech"

      # Build transcript
      full_transcript="=== Round 1: 开场陈述 ===

[正方/$pro_name - $PRO_POSITION]:
$pro_last_speech

[反方/$con_name - $CON_POSITION]:
$con_last_speech"

    else
      print_section_header "Round $round: 交叉反驳"

      # Rebuttal round: each side counters the other's previous speech
      # Run in parallel: pro rebuts con's last, con rebuts pro's last
      local pro_prompt con_prompt
      pro_prompt=$(prompt_rebuttal "pro" "$TOPIC" "$PRO_POSITION" "$CON_POSITION" "$con_last_speech" "$round" "$LANG_OPT")
      con_prompt=$(prompt_rebuttal "con" "$TOPIC" "$CON_POSITION" "$PRO_POSITION" "$pro_last_speech" "$round" "$LANG_OPT")

      local pro_dir="$run_dir/round_${round}_pro"
      local con_dir="$run_dir/round_${round}_con"

      execute_speech "$PRO_AGENT" "$pro_prompt" "$pro_dir" "$TIMEOUT" > "$pro_dir.tmp" 2>/dev/null &
      local pro_pid=$!
      execute_speech "$CON_AGENT" "$con_prompt" "$con_dir" "$TIMEOUT" > "$con_dir.tmp" 2>/dev/null &
      local con_pid=$!

      wait "$pro_pid" 2>/dev/null || true
      wait "$con_pid" 2>/dev/null || true

      pro_last_speech=$(cat "$pro_dir.tmp" 2>/dev/null)
      con_last_speech=$(cat "$con_dir.tmp" 2>/dev/null)
      rm -f "$pro_dir.tmp" "$con_dir.tmp"

      echo "$pro_last_speech" > "$pro_dir/speech.txt"
      echo "$con_last_speech" > "$con_dir/speech.txt"

      print_speech "🔴" "[$pro_name/正方]" "反驳反方:" "$pro_last_speech"
      print_speech "🔵" "[$con_name/反方]" "反驳正方:" "$con_last_speech"

      full_transcript="$full_transcript

=== Round $round: 交叉反驳 ===

[正方/$pro_name - $PRO_POSITION]:
$pro_last_speech

[反方/$con_name - $CON_POSITION]:
$con_last_speech"
    fi

    round=$((round + 1))
  done

  # ── Step 6: Judge verdict ──
  local judge_prompt
  judge_prompt=$(prompt_judge "$TOPIC" "$PRO_POSITION" "$CON_POSITION" "$full_transcript" "$LANG_OPT")

  local judge_dir="$run_dir/judge"
  local verdict
  verdict=$(execute_speech "$JUDGE_AGENT" "$judge_prompt" "$judge_dir" "$TIMEOUT" 2>/dev/null)
  echo "$verdict" > "$judge_dir/speech.txt"

  print_judge_verdict "[$judge_name/裁判]" "$verdict"

  # ── Step 7: Reports ──
  debate_report_ascii "$run_dir" "$TOPIC" "$PRO_AGENT" "$CON_AGENT" "$JUDGE_AGENT" "$ROUNDS"
  debate_report_markdown "$run_dir" "$TOPIC" "$PRO_AGENT" "$CON_AGENT" "$JUDGE_AGENT" "$PRO_POSITION" "$CON_POSITION" "$ROUNDS"

  echo ""
  printf "\033[1;32m  Debate finished!\033[0m\n"
  echo ""
}

main "$@"
