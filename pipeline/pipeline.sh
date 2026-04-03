#!/usr/bin/env bash
#
# pipeline.sh — Multi-Agent AI Pipeline
#
# Usage:
#   pipeline.sh [OPTIONS] <PROMPT>
#   pipeline.sh [OPTIONS] --file <TASK_FILE>
#
# Compatible with bash 3.2+ (macOS default).

set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Source shared libraries
source "$PROJECT_ROOT/lib/agents.sh"
source "$PROJECT_ROOT/lib/collector.sh"

# Source pipeline-specific libraries
source "$SCRIPT_DIR/lib/stages.sh"
source "$SCRIPT_DIR/lib/templates.sh"
source "$SCRIPT_DIR/lib/handoff.sh"
source "$SCRIPT_DIR/lib/pipeline-reporter.sh"

# ── Defaults ──────────────────────────────────────────
PIPELINE_VERSION="0.1.0"
TIMEOUT=180
RUN_DIR="$PROJECT_ROOT/pipeline-runs"
PROMPT=""
TASK_FILE=""
SELECTED_AGENTS=""
STAGES_ARG=""
TEMPLATE="full"
ON_FAIL="stop"
CUSTOM_PROMPT=""

# ── Usage ─────────────────────────────────────────────
usage() {
  cat <<EOF

  pipeline — Multi-Agent AI Pipeline v${PIPELINE_VERSION}

  Usage:
    pipeline [OPTIONS] <PROMPT>
    pipeline [OPTIONS] --file <TASK_FILE>

  Options:
    -a, --agents <AGENTS>        Comma-separated agent list (default: all available)
    -s, --stages <STAGES>        Custom stage sequence
                                 Format: "type:agent,type:agent,..."
                                 Types: generate, review, test, execute, custom
    -t, --timeout <SECONDS>      Per-stage timeout (default: 180)
    -f, --file <TASK_FILE>       Read prompt from file
        --template <NAME>        Built-in template: full, code-review, tdd, docs (default: full)
        --on-fail <ACTION>       On stage failure: stop, skip, continue (default: stop)
        --run-dir <DIR>          Custom run directory (default: ./pipeline-runs)
    -h, --help                   Show this help
    -v, --version                Show version

  Examples:
    pipeline "implement a LRU cache in Python"
    pipeline --template code-review "implement a binary search"
    pipeline --stages "generate:codex,review:gemini" "write a REST API"
    pipeline --file tasks/lru-cache.md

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
      -s|--stages)
        STAGES_ARG="$2"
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
      --template)
        TEMPLATE="$2"
        shift 2
        ;;
      --on-fail)
        ON_FAIL="$2"
        shift 2
        ;;
      --run-dir)
        RUN_DIR="$2"
        shift 2
        ;;
      -h|--help)
        usage
        ;;
      -v|--version)
        echo "pipeline v${PIPELINE_VERSION}"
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

# ── Main ──────────────────────────────────────────────
main() {
  parse_args "$@"

  local prompt_display="${PROMPT:0:80}"
  [ ${#PROMPT} -gt 80 ] && prompt_display="${prompt_display}..."

  echo ""
  printf "\033[1;35m  ╔══════════════════════════════════════════════════╗\033[0m\n"
  printf "\033[1;35m  ║       Multi-Agent AI Pipeline v%-17s║\033[0m\n" "$PIPELINE_VERSION"
  printf "\033[1;35m  ╚══════════════════════════════════════════════════╝\033[0m\n"
  echo ""
  echo "  Task:    $prompt_display"
  echo "  Timeout: ${TIMEOUT}s per stage"

  # ── Step 1: Detect agents ──
  agents_detect $SELECTED_AGENTS

  local agents="$AVAILABLE_AGENTS"

  # ── Step 2: Resolve stages ──
  local stages=""
  if [ -n "$STAGES_ARG" ]; then
    stages=$(parse_stages_arg "$STAGES_ARG")
  else
    stages=$(get_template "$TEMPLATE" "$agents")
  fi

  local stage_count=0
  for _ in $stages; do stage_count=$((stage_count + 1)); done

  echo ""
  echo "  Pipeline: $TEMPLATE ($stage_count stages)"
  local sidx=1
  for spec in $stages; do
    parse_stage_spec "$spec"
    local agent_label=""
    if [ -n "$STAGE_AGENT" ]; then
      agent_label=$(agent_display_name "$STAGE_AGENT")
    else
      agent_label="auto"
    fi
    printf "    %d. %-10s → %s\n" "$sidx" "$STAGE_TYPE" "$agent_label"
    sidx=$((sidx + 1))
  done

  # ── Step 3: Create run directory ──
  local run_slug
  run_slug=$(make_run_slug "$PROMPT")
  local run_dir="$RUN_DIR/$run_slug"
  mkdir -p "$run_dir"

  echo "$PROMPT" > "$run_dir/prompt.md"

  echo ""
  echo "  Run dir: $run_dir"

  # ── Step 4: Execute stages sequentially ──
  local stage_idx=1
  local prev_stage_dir=""
  local pipeline_failed=false

  for spec in $stages; do
    parse_stage_spec "$spec"
    local stype="$STAGE_TYPE"
    local sagent="$STAGE_AGENT"

    local stage_dir="$run_dir/stage_${stage_idx}_${stype}"
    [ -n "$sagent" ] && stage_dir="${stage_dir}_${sagent}"
    mkdir -p "$stage_dir"

    # Hand off files from previous stage
    if [ -n "$prev_stage_dir" ] && [ -d "$prev_stage_dir" ]; then
      handoff_files "$prev_stage_dir" "$stage_dir"
    fi

    # Build prompt based on stage type
    local stage_prompt=""
    case "$stype" in
      generate)
        stage_prompt=$(stage_prompt_generate "$PROMPT")
        ;;
      review)
        local upstream_code=""
        if [ -n "$prev_stage_dir" ]; then
          upstream_code=$(read_upstream_code "$prev_stage_dir")
        fi
        stage_prompt=$(stage_prompt_review "$upstream_code")
        ;;
      test)
        local upstream_code=""
        if [ -n "$prev_stage_dir" ]; then
          upstream_code=$(read_upstream_code "$prev_stage_dir")
        fi
        stage_prompt=$(stage_prompt_test "$upstream_code")
        ;;
      execute)
        # Execute stage: run tests directly, no AI agent needed
        if [ -n "$prev_stage_dir" ]; then
          # Copy test files if not already handed off
          handoff_files "$prev_stage_dir" "$stage_dir" 2>/dev/null
        fi
        stage_execute_tests "$stage_idx" "$stage_dir" "$TIMEOUT"

        local exec_exit
        exec_exit=$(cat "$stage_dir/exit_code" 2>/dev/null || echo "?")
        if [ "$exec_exit" != "0" ] && [ "$ON_FAIL" = "stop" ]; then
          printf "\n  \033[31mPipeline stopped: execute stage failed.\033[0m\n"
          pipeline_failed=true
        fi

        prev_stage_dir="$stage_dir"
        stage_idx=$((stage_idx + 1))

        if [ "$pipeline_failed" = "true" ]; then
          break
        fi
        continue
        ;;
      custom)
        local upstream_input=""
        if [ -n "$prev_stage_dir" ] && [ -f "$prev_stage_dir/output.log" ]; then
          upstream_input=$(cat "$prev_stage_dir/output.log")
        fi
        stage_prompt=$(stage_prompt_custom "Based on the previous output, please write detailed documentation including README and API docs. Input: {{input}}" "$upstream_input")
        ;;
    esac

    # Execute the AI stage
    stage_execute "$stage_idx" "$stype" "$sagent" "$stage_dir" "$stage_prompt" "$TIMEOUT"

    # Extract code from stdout if agent didn't create files
    extract_code_from_stdout "$stage_dir"

    # Check for failure
    local stage_exit
    stage_exit=$(cat "$stage_dir/exit_code" 2>/dev/null || echo "?")
    if [ "$stage_exit" != "0" ] && [ "$stage_exit" != "?" ]; then
      case "$ON_FAIL" in
        stop)
          printf "\n  \033[31mPipeline stopped at stage %s (%s failed).\033[0m\n" "$stage_idx" "$stype"
          pipeline_failed=true
          ;;
        skip)
          printf "\n  \033[33mStage %s failed, skipping to next...\033[0m\n" "$stage_idx"
          ;;
        continue)
          printf "\n  \033[33mStage %s failed, continuing...\033[0m\n" "$stage_idx"
          ;;
      esac
    fi

    prev_stage_dir="$stage_dir"
    stage_idx=$((stage_idx + 1))

    if [ "$pipeline_failed" = "true" ]; then
      break
    fi
  done

  # ── Step 5: Collect results for all stages ──
  echo ""
  echo "  Collecting results..."

  stage_idx=1
  for spec in $stages; do
    parse_stage_spec "$spec"
    local stype="$STAGE_TYPE"
    local sagent="$STAGE_AGENT"
    local stage_dir="$run_dir/stage_${stage_idx}_${stype}"
    [ -n "$sagent" ] && stage_dir="${stage_dir}_${sagent}"

    if [ -d "$stage_dir" ]; then
      collect_results "${sagent:-execute}" "$stage_dir"
    fi
    stage_idx=$((stage_idx + 1))
  done

  # ── Step 6: Generate reports ──
  pipeline_report_ascii "$run_dir" "$PROMPT" "$stages"
  pipeline_merge_output "$run_dir" "$stages"
  pipeline_report_markdown "$run_dir" "$PROMPT" "$stages"

  echo ""
  if [ "$pipeline_failed" = "true" ]; then
    printf "\033[1;31m  Pipeline finished with errors.\033[0m\n"
  else
    printf "\033[1;32m  Pipeline completed successfully!\033[0m\n"
  fi
  echo ""
}

main "$@"
