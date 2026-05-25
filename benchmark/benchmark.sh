#!/usr/bin/env bash
#
# benchmark.sh — Multi-Agent Benchmark
#
# Usage:
#   benchmark.sh [OPTIONS]
#
# Compatible with bash 3.2+ (macOS default).

set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

source "$PROJECT_ROOT/lib/agents.sh"
source "$PROJECT_ROOT/lib/collector.sh"
source "$PROJECT_ROOT/pipeline/lib/handoff.sh"
source "$SCRIPT_DIR/lib/suite.sh"
source "$SCRIPT_DIR/lib/scorer.sh"
source "$SCRIPT_DIR/lib/dashboard.sh"

# ── Defaults ──────────────────────────────────────────
BENCH_VERSION="0.1.0"
TIMEOUT=120
RUN_DIR="$PROJECT_ROOT/bench-runs"
PROBLEMS_DIR="$PROJECT_ROOT/problems"
SUITE_FILTER=""
AGENT_FILTER=""
RUN_STARTED_AT=""

json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

write_run_manifest() {
  local run_dir="$1"
  local run_slug="$2"
  local agents="$3"
  local problem_count="$4"

  local manifest_file="$run_dir/manifest.json"
  local git_commit="unknown"
  if git -C "$PROJECT_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git_commit=$(git -C "$PROJECT_ROOT" rev-parse --short HEAD 2>/dev/null || echo "unknown")
  fi

  local suite_hash
  suite_hash=$(printf '%s' "$SUITE_FILTER" | shasum -a 256 | awk '{print $1}')

  local agent_total=0
  for _ in $agents; do
    agent_total=$((agent_total + 1))
  done

  {
    echo "{"
    echo "  \"tool\": \"benchmark\","
    echo "  \"tool_version\": \"$(json_escape "$BENCH_VERSION")\","
    echo "  \"git_commit\": \"$(json_escape "$git_commit")\","
    echo "  \"run_slug\": \"$(json_escape "$run_slug")\","
    echo "  \"run_dir\": \"$(json_escape "$run_dir")\","
    echo "  \"started_at\": \"$(json_escape "$RUN_STARTED_AT")\","
    echo "  \"timeout_seconds\": $TIMEOUT,"
    echo "  \"problems_dir\": \"$(json_escape "$PROBLEMS_DIR")\","
    echo "  \"suite_filter\": \"$(json_escape "$SUITE_FILTER")\","
    echo "  \"suite_filter_sha256\": \"$(json_escape "$suite_hash")\","
    echo "  \"problem_count\": $problem_count,"
    echo "  \"agents\": ["

    local idx=0
    for agent in $agents; do
      idx=$((idx + 1))
      local display_name version comma
      display_name=$(agent_display_name "$agent")
      version=$(get_agent_version "$agent")
      [ -z "$version" ] && version="unknown"
      comma=","
      if [ "$idx" -eq "$agent_total" ]; then
        comma=""
      fi
      echo "    {\"id\": \"$(json_escape "$agent")\", \"name\": \"$(json_escape "$display_name")\", \"version\": \"$(json_escape "$version")\"}$comma"
    done

    echo "  ]"
    echo "}"
  } > "$manifest_file"
}

# ── Usage ─────────────────────────────────────────────
usage() {
  cat <<EOF

  benchmark — Multi-Agent Benchmark v${BENCH_VERSION}

  Usage:
    benchmark [OPTIONS]

  Options:
    --agents <AGENT,...>         Agent filter (default: auto-detect)
    --problems <DIR>             Problems directory (default: ./problems)
    --suite <NAME,...>           Run specific problems (default: all)
    -t, --timeout <SECONDS>     Per-problem timeout (default: 120)
        --run-dir <DIR>          Run directory (default: ./bench-runs)
    -h, --help                   Show this help
    -v, --version                Show version

  Examples:
    benchmark
    benchmark --agents codex,gemini
    benchmark --suite fizzbuzz,fibonacci --timeout 60

EOF
  exit 0
}

# ── Argument parsing ──────────────────────────────────
parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --agents)   AGENT_FILTER=$(echo "$2" | tr ',' ' '); shift 2 ;;
      --problems) PROBLEMS_DIR="$2"; shift 2 ;;
      --suite)    SUITE_FILTER="$2"; shift 2 ;;
      -t|--timeout) TIMEOUT="$2"; shift 2 ;;
      --run-dir)  RUN_DIR="$2"; shift 2 ;;
      -h|--help)  usage ;;
      -v|--version) echo "benchmark v${BENCH_VERSION}"; exit 0 ;;
      -*) echo "  Unknown option: $1"; usage ;;
      *)  shift ;;
    esac
  done
}

# ── Main ──────────────────────────────────────────────
main() {
  parse_args "$@"
  RUN_STARTED_AT=$(date '+%Y-%m-%dT%H:%M:%S%z')

  echo ""
  printf "\033[1;35m  ╔══════════════════════════════════════════════════╗\033[0m\n"
  printf "\033[1;35m  ║      Multi-Agent Benchmark v%-20s║\033[0m\n" "$BENCH_VERSION"
  printf "\033[1;35m  ╚══════════════════════════════════════════════════╝\033[0m\n"

  # ── Step 1: Discover problems ──
  discover_problems "$PROBLEMS_DIR" "$SUITE_FILTER"
  echo ""
  printf "  Problems: %d (" "$PROBLEM_COUNT"
  local i=0
  while [ "$i" -lt "$PROBLEM_COUNT" ]; do
    [ "$i" -gt 0 ] && printf ", "
    printf "%s" "$(get_problem_name "$i")"
    i=$((i + 1))
  done
  echo ")"

  # ── Step 2: Detect agents ──
  agents_detect $AGENT_FILTER

  local agents="$AVAILABLE_AGENTS"

  # ── Step 3: Create run directory ──
  local run_slug
  run_slug=$(date '+%Y%m%d_%H%M%S')
  local run_dir="$RUN_DIR/$run_slug"
  mkdir -p "$run_dir"
  init_scores "$run_dir"
  write_run_manifest "$run_dir" "$run_slug" "$agents" "$PROBLEM_COUNT"

  echo ""
  echo "  Run dir: $run_dir"
  echo "  Timeout: ${TIMEOUT}s per problem"

  # ── Step 4: Execute each problem ──
  local pi=0
  while [ "$pi" -lt "$PROBLEM_COUNT" ]; do
    local pname pdir prompt
    pname=$(get_problem_name "$pi")
    pdir=$(get_problem_dir "$pi")
    prompt=$(get_problem_prompt "$pi")

    echo ""
    printf "\033[1;33m  ━━ %s ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m\n" "$pname"

    # Run all agents in parallel for this problem
    local pids=""
    for agent in $agents; do
      local name
      name=$(agent_display_name "$agent")
      local workdir="$run_dir/${pname}_${agent}"

      printf "  ⏳ %-8s ..." "$name"
      echo ""

      run_agent_problem "$agent" "$prompt" "$workdir" "$TIMEOUT" &
      local pid=$!

      if [ -z "$pids" ]; then
        pids="$pid"
      else
        pids="$pids $pid"
      fi
    done

    # Wait for all agents to finish this problem
    for pid in $pids; do
      wait "$pid" 2>/dev/null || true
    done

    # Verify and score each agent
    for agent in $agents; do
      local name
      name=$(agent_display_name "$agent")
      local workdir="$run_dir/${pname}_${agent}"

      # Extract code from stdout if no files generated
      extract_code_from_stdout "$workdir"

      # Collect result stats
      collect_results "$agent" "$workdir"
      local elapsed file_count total_lines
      elapsed=$(get_result_field "$workdir" "elapsed_seconds")
      file_count=$(get_result_field "$workdir" "file_count")
      total_lines=$(get_result_field "$workdir" "total_lines")

      # Run test
      local passed="false"
      if run_test "$pdir" "$workdir"; then
        passed="true"
        printf "  \033[32m✅ %-8s PASS  (%ss, %s files)\033[0m\n" "$name" "$elapsed" "$file_count"
      else
        printf "  \033[31m❌ %-8s FAIL  (%ss)\033[0m\n" "$name" "$elapsed"
        if [ -f "$workdir/test.log" ]; then
          echo "     ↳ test log: $workdir/test.log"
        fi
      fi

      record_score "$pname" "$agent" "$passed" "$elapsed" "$file_count" "$total_lines"
    done

    pi=$((pi + 1))
  done

  # ── Step 5: Dashboard + Reports ──
  dashboard_ascii "$agents" "$PROBLEM_COUNT"
  dashboard_markdown "$run_dir" "$agents" "$PROBLEM_COUNT"
  dashboard_csv "$run_dir" "$agents" "$PROBLEM_COUNT"

  echo ""
  printf "\033[1;32m  Benchmark complete!\033[0m\n"
  echo ""
}

main "$@"
