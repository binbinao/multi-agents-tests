#!/usr/bin/env bash
#
# dispatcher.sh — Parallel Task Dispatcher
#
# Usage:
#   dispatcher.sh [OPTIONS] <TASKFILE>
#
# Compatible with bash 3.2+ (macOS default).

set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

source "$PROJECT_ROOT/lib/agents.sh"
source "$PROJECT_ROOT/lib/collector.sh"
source "$PROJECT_ROOT/pipeline/lib/handoff.sh"
source "$SCRIPT_DIR/lib/taskfile.sh"
source "$SCRIPT_DIR/lib/dispatcher-reporter.sh"

# ── Defaults ──────────────────────────────────────────
DISP_VERSION="0.1.0"
TIMEOUT=180
RUN_DIR="$PROJECT_ROOT/dispatch-runs"
OUTPUT_DIR=""
TASKFILE=""
AGENT_FILTER=""

# ── Usage ─────────────────────────────────────────────
usage() {
  cat <<EOF

  dispatcher — Parallel Task Dispatcher v${DISP_VERSION}

  Usage:
    dispatcher [OPTIONS] <TASKFILE>

  Options:
    --agents <AGENT,...>         Agent filter (default: auto-detect all)
    -t, --timeout <SECONDS>     Per-task timeout (default: 180)
        --run-dir <DIR>          Run directory (default: ./dispatch-runs)
    -o, --output <DIR>           Merged output directory
    -h, --help                   Show this help
    -v, --version                Show version

  Examples:
    dispatcher tasks/todo-app.tasks
    dispatcher --agents codex,gemini --timeout 300 tasks/fullstack.tasks

EOF
  exit 0
}

# ── Argument parsing ──────────────────────────────────
parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --agents)  AGENT_FILTER=$(echo "$2" | tr ',' ' '); shift 2 ;;
      -t|--timeout) TIMEOUT="$2"; shift 2 ;;
      --run-dir) RUN_DIR="$2"; shift 2 ;;
      -o|--output) OUTPUT_DIR="$2"; shift 2 ;;
      -h|--help) usage ;;
      -v|--version) echo "dispatcher v${DISP_VERSION}"; exit 0 ;;
      -*) echo "  Unknown option: $1"; usage ;;
      *)  TASKFILE="$1"; shift ;;
    esac
  done

  if [ -z "$TASKFILE" ]; then
    echo "  ERROR: No taskfile provided."
    usage
  fi
}

# ── Slug ──────────────────────────────────────────────
make_run_slug() {
  local project="$1"
  local ts
  ts=$(date '+%Y%m%d_%H%M%S')
  local slug
  slug=$(echo "$project" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9 ]//g' | awk '{for(i=1;i<=NF&&i<=4;i++) printf "%s-", $i}' | sed 's/-$//')
  [ -z "$slug" ] && slug="dispatch"
  echo "${ts}_${slug}"
}

# ── Execute a single task ─────────────────────────────
execute_task() {
  local agent="$1"
  local prompt="$2"
  local workdir="$3"
  local timeout="$4"

  agent_init_workdir "$agent" "$workdir"

  local exec_cmd
  exec_cmd=$(agent_build_exec_cmd "$agent" "$prompt" "$workdir")

  date +%s > "$workdir/.start_time"

  # Run with timeout
  (
    eval "$exec_cmd" >/dev/null 2>&1 &
    local cmd_pid=$!
    echo "$cmd_pid" > "$workdir/.pid"

    local elapsed=0
    while kill -0 "$cmd_pid" 2>/dev/null; do
      sleep 2
      elapsed=$((elapsed + 2))
      if [ "$elapsed" -ge "$timeout" ]; then
        kill "$cmd_pid" 2>/dev/null || true
        echo "timeout" > "$workdir/exit_code"
        break
      fi
    done
    wait "$cmd_pid" 2>/dev/null || true
  )

  date +%s > "$workdir/.end_time"
}

# ── Wait for background tasks and report completion ───
wait_and_report() {
  local run_dir="$1"
  local task_count="$2"
  local pids="$3"

  # pids is space-separated: "pid0 pid1 pid2 ..."
  local j=0
  for pid in $pids; do
    wait "$pid" 2>/dev/null || true
    j=$((j + 1))
  done

  # Report completion of each task
  echo ""
  local i=0
  while [ "$i" -lt "$task_count" ]; do
    local agent output workdir
    agent=$(get_task_agent "$i")
    output=$(get_task_output "$i")
    workdir="$run_dir/task_${i}"

    # Extract code blocks from stdout if agent didn't write files
    extract_code_from_stdout "$workdir"

    collect_results "$agent" "$workdir"

    local elapsed file_count exit_code
    elapsed=$(get_result_field "$workdir" "elapsed_seconds")
    file_count=$(get_result_field "$workdir" "file_count")
    exit_code=$(get_result_field "$workdir" "exit_code")

    if [ "$exit_code" = "0" ]; then
      print_task_done "$i" "$agent" "$output" "$elapsed" "$file_count"
    else
      print_task_failed "$i" "$agent" "$output" "$elapsed"
    fi

    i=$((i + 1))
  done
}

# ── Main ──────────────────────────────────────────────
main() {
  parse_args "$@"

  echo ""
  printf "\033[1;36m  ╔══════════════════════════════════════════════════╗\033[0m\n"
  printf "\033[1;36m  ║     Parallel Task Dispatcher v%-19s║\033[0m\n" "$DISP_VERSION"
  printf "\033[1;36m  ╚══════════════════════════════════════════════════╝\033[0m\n"

  # ── Step 1: Parse taskfile ──
  parse_taskfile "$TASKFILE"
  echo ""
  echo "  Project: $TASK_PROJECT"
  echo "  Tasks:   $TASK_COUNT"

  # ── Step 2: Detect agents ──
  agents_detect $AGENT_FILTER

  # ── Step 3: Assign agents ──
  assign_agents "$AVAILABLE_AGENTS"

  # ── Step 4: Create run directory ──
  local run_slug
  run_slug=$(make_run_slug "$TASK_PROJECT")
  local run_dir="$RUN_DIR/$run_slug"
  mkdir -p "$run_dir"

  if [ -z "$OUTPUT_DIR" ]; then
    OUTPUT_DIR="$run_dir/output"
  fi

  echo ""
  echo "  Run dir: $run_dir"

  # ── Step 5: Show task assignments ──
  echo ""
  local i=0
  while [ "$i" -lt "$TASK_COUNT" ]; do
    local agent output prompt
    agent=$(get_task_agent "$i")
    output=$(get_task_output "$i")
    prompt=$(get_task_prompt "$i")

    local name
    name=$(agent_display_name "$agent")
    local short_prompt
    short_prompt=$(echo "$prompt" | cut -c1-45)
    [ ${#prompt} -gt 45 ] && short_prompt="${short_prompt}..."

    printf "  #%-2d [%-7s] %-12s %s\n" "$((i+1))" "$name" "$output" "$short_prompt"
    i=$((i + 1))
  done

  # ── Step 6: Dispatch all tasks in parallel ──
  echo ""
  printf "\033[1;33m  ━━ Dispatching ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m\n"
  echo ""

  local wall_start
  wall_start=$(date +%s)

  local pids=""
  i=0
  while [ "$i" -lt "$TASK_COUNT" ]; do
    local agent output
    agent=$(get_task_agent "$i")
    output=$(get_task_output "$i")

    local full_prompt
    full_prompt=$(build_task_prompt "$i")

    local workdir="$run_dir/task_${i}"

    print_task_running "$i" "$agent" "$output" "$(get_task_prompt "$i")"

    execute_task "$agent" "$full_prompt" "$workdir" "$TIMEOUT" &
    local task_pid=$!

    if [ -z "$pids" ]; then
      pids="$task_pid"
    else
      pids="$pids $task_pid"
    fi

    i=$((i + 1))
  done

  # ── Step 7: Wait for all tasks ──
  wait_and_report "$run_dir" "$TASK_COUNT" "$pids"

  local wall_end
  wall_end=$(date +%s)
  local wall_time=$((wall_end - wall_start))

  # ── Step 8: Merge output ──
  echo ""
  printf "\033[1;33m  ━━ Merging output ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m\n"
  echo ""
  dispatcher_merge_output "$run_dir" "$OUTPUT_DIR" "$TASK_COUNT"

  # ── Step 9: Reports ──
  dispatcher_report_ascii "$run_dir" "$TASK_COUNT" "$wall_time"
  dispatcher_report_markdown "$run_dir" "$TASK_PROJECT" "$TASK_COUNT" "$wall_time"

  echo ""
  printf "\033[1;32m  All tasks completed!\033[0m\n"
  echo ""
}

main "$@"
