#!/usr/bin/env bash
#
# arena.sh — Multi-Agent Coding Arena
#
# Usage:
#   arena.sh [OPTIONS] <PROMPT>
#   arena.sh [OPTIONS] --file <TASK_FILE>
#
# Compatible with bash 3.2+ (macOS default).

set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

source "$PROJECT_ROOT/lib/agents.sh"
source "$PROJECT_ROOT/lib/collector.sh"
source "$SCRIPT_DIR/lib/tmux.sh"
source "$SCRIPT_DIR/lib/reporter.sh"

# ── Defaults ──────────────────────────────────────────
ARENA_VERSION="0.1.0"
TIMEOUT=300
LAYOUT="grid"
OUTPUT_FORMAT="text"
RUN_DIR="$PROJECT_ROOT/arena-runs"
USE_TMUX=true
PROMPT=""
TASK_FILE=""
SELECTED_AGENTS=""

# ── Usage ─────────────────────────────────────────────
usage() {
  cat <<EOF

  arena — Multi-Agent Coding Arena v${ARENA_VERSION}

  Usage:
    arena [OPTIONS] <PROMPT>
    arena [OPTIONS] --file <TASK_FILE>

  Options:
    -a, --agents <AGENTS>     Comma-separated agent list (default: all available)
    -t, --timeout <SECONDS>   Per-agent timeout (default: 300)
    -f, --file <TASK_FILE>    Read prompt from file
    -o, --output <FORMAT>     Report format: text, markdown (default: text)
        --layout <LAYOUT>     tmux layout: grid, horizontal, vertical (default: grid)
        --no-tmux             Run without tmux (background mode)
        --run-dir <DIR>       Custom run directory (default: ./arena-runs)
    -h, --help                Show this help
    -v, --version             Show version

  Examples:
    arena "implement a LRU cache in Python"
    arena --agents codex,gemini --timeout 120 "write a binary search"
    arena --file tasks/lru-cache.md

EOF
  exit 0
}

# ── Argument Parsing ──────────────────────────────────
parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      -a|--agents)
        SELECTED_AGENTS=$(echo "$2" | tr ',' ' ')
        shift 2
        ;;
      -t|--timeout)
        TIMEOUT="$2"
        shift 2
        ;;
      -f|--file)
        TASK_FILE="$2"
        shift 2
        ;;
      -o|--output)
        OUTPUT_FORMAT="$2"
        shift 2
        ;;
      --layout)
        LAYOUT="$2"
        shift 2
        ;;
      --no-tmux)
        USE_TMUX=false
        shift
        ;;
      --run-dir)
        RUN_DIR="$2"
        shift 2
        ;;
      -h|--help)
        usage
        ;;
      -v|--version)
        echo "arena v${ARENA_VERSION}"
        exit 0
        ;;
      -*)
        echo "Unknown option: $1"
        usage
        ;;
      *)
        PROMPT="$1"
        shift
        ;;
    esac
  done

  if [ -n "$TASK_FILE" ]; then
    if [ ! -f "$TASK_FILE" ]; then
      echo "  ERROR: Task file not found: $TASK_FILE"
      exit 1
    fi
    PROMPT=$(cat "$TASK_FILE")
  fi

  if [ -z "$PROMPT" ]; then
    echo "  ERROR: No prompt provided."
    echo ""
    usage
  fi
}

# ── Slug Generation ───────────────────────────────────
make_run_slug() {
  local prompt="$1"
  local timestamp
  timestamp=$(date '+%Y%m%d_%H%M%S')
  local slug
  slug=$(echo "$prompt" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9 ]//g' | awk '{for(i=1;i<=NF&&i<=5;i++) printf "%s-", $i}' | sed 's/-$//')
  [ -z "$slug" ] && slug="task"
  echo "${timestamp}_${slug}"
}

# ── nth helper (bash 3.2 compatible) ──────────────────
_nth_word() {
  local str="$1"
  local n="$2"
  echo "$str" | awk -v n="$((n+1))" '{print $n}'
}

_word_count() {
  local str="$1"
  echo "$str" | wc -w | tr -d ' '
}

# ── Main ──────────────────────────────────────────────
main() {
  parse_args "$@"

  local prompt_display="${PROMPT:0:80}"
  [ ${#PROMPT} -gt 80 ] && prompt_display="${prompt_display}..."

  echo ""
  printf "\033[1;36m  ╔══════════════════════════════════════════════════╗\033[0m\n"
  printf "\033[1;36m  ║       Multi-Agent Coding Arena v%-17s║\033[0m\n" "$ARENA_VERSION"
  printf "\033[1;36m  ╚══════════════════════════════════════════════════╝\033[0m\n"
  echo ""
  echo "  Task:    $prompt_display"
  echo "  Timeout: ${TIMEOUT}s"

  # ── Step 1: Detect agents ──
  agents_detect $SELECTED_AGENTS

  local agents="$AVAILABLE_AGENTS"
  local num_agents
  num_agents=$(_word_count "$agents")

  # ── Step 2: Create run directory ──
  local run_slug
  run_slug=$(make_run_slug "$PROMPT")
  local run_dir="$RUN_DIR/$run_slug"
  mkdir -p "$run_dir"

  echo "$PROMPT" > "$run_dir/prompt.md"

  echo ""
  echo "  Run dir: $run_dir"
  echo ""

  # ── Step 3: Initialize workdirs ──
  local workdirs=""
  for agent in $agents; do
    local workdir="$run_dir/$agent"
    agent_init_workdir "$agent" "$workdir"
    if [ -z "$workdirs" ]; then
      workdirs="$workdir"
    else
      workdirs="$workdirs $workdir"
    fi
  done

  # ── Step 4: Build wrapper scripts ──
  local i=0
  for agent in $agents; do
    local workdir
    workdir=$(_nth_word "$workdirs" "$i")
    local exec_cmd
    exec_cmd=$(agent_build_exec_cmd "$agent" "$PROMPT" "$workdir")

    cat > "$workdir/.wrapper.sh" <<WRAPPER_EOF
#!/usr/bin/env bash
echo \$\$ > "$workdir/.pid"
date +%s > "$workdir/.start_time"
$exec_cmd
date +%s > "$workdir/.end_time"
WRAPPER_EOF
    chmod +x "$workdir/.wrapper.sh"
    i=$((i + 1))
  done

  # ── Step 5: Launch ──
  if [ "$USE_TMUX" = "true" ]; then
    local session_name="arena-$(date +%H%M%S)"

    echo "  Launching tmux session: $session_name"
    echo "  (Attach with: tmux attach -t $session_name)"
    echo ""

    tmux_create_session "$session_name" "$num_agents" "$LAYOUT"
    tmux_set_pane_border_format "$session_name"

    i=0
    for agent in $agents; do
      local workdir
      workdir=$(_nth_word "$workdirs" "$i")
      local name
      name=$(agent_display_name "$agent")
      tmux_set_pane_title "$session_name" "$i" "$name"
      tmux_send_command "$session_name" "$i" "bash '$workdir/.wrapper.sh'"
      i=$((i + 1))
    done

    # ── Step 6: Wait for completion ──
    tmux_wait_for_panes "$session_name" "$TIMEOUT" "$agents" "$workdirs"
  else
    echo "  Running agents in background..."
    local pids=""
    i=0
    for agent in $agents; do
      local workdir
      workdir=$(_nth_word "$workdirs" "$i")
      bash "$workdir/.wrapper.sh" &
      local pid=$!
      if [ -z "$pids" ]; then
        pids="$pid"
      else
        pids="$pids $pid"
      fi
      local name
      name=$(agent_display_name "$agent")
      printf "  Started %-10s (pid %s)\n" "$name" "$pid"
      i=$((i + 1))
    done

    # Wait for all background processes
    echo ""
    echo "  Waiting for agents to finish (timeout: ${TIMEOUT}s)..."
    local start_time=$SECONDS
    i=0
    for pid in $pids; do
      wait "$pid" 2>/dev/null || true
      local agent
      agent=$(_nth_word "$agents" "$i")
      local name
      name=$(agent_display_name "$agent")
      local workdir
      workdir=$(_nth_word "$workdirs" "$i")
      local elapsed="?"
      if [ -f "$workdir/.start_time" ] && [ -f "$workdir/.end_time" ]; then
        local st et
        st=$(cat "$workdir/.start_time")
        et=$(cat "$workdir/.end_time")
        elapsed=$(( et - st ))
      fi
      printf "  \033[32m✔\033[0m %-10s finished (%ss)\n" "$name" "$elapsed"
      i=$((i + 1))
    done
  fi

  # ── Step 7: Collect results ──
  echo ""
  echo "  Collecting results..."
  collect_all_results "$run_dir" $agents

  # ── Step 8: Generate report ──
  report_ascii "$run_dir" "$PROMPT" $agents
  report_markdown "$run_dir" "$PROMPT" $agents

  echo ""
  printf "\033[1;32m  Done!\033[0m\n"
  echo ""
}

main "$@"
