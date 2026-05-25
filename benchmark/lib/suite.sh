#!/usr/bin/env bash
# Benchmark suite: problem discovery, parsing, and test verification.
# Compatible with bash 3.2+.

# After discover_problems(), these globals are set:
#   PROBLEM_COUNT         — number of problems
#   PROBLEM_NAME_<n>      — problem name (dir basename)
#   PROBLEM_DIR_<n>       — full path to problem dir
#   PROBLEM_PROMPT_<n>    — prompt text
#   PROBLEM_LANG_<n>      — language
#   PROBLEM_DIFF_<n>      — difficulty
#   PROBLEM_EXPECT_<n>    — expected filename

discover_problems() {
  local problems_dir="$1"
  local filter="$2"  # comma-separated list or empty for all

  PROBLEM_COUNT=0

  if [ ! -d "$problems_dir" ]; then
    echo "  ERROR: Problems directory not found: $problems_dir"
    exit 1
  fi

  local filter_list=""
  if [ -n "$filter" ]; then
    filter_list=$(echo "$filter" | tr ',' ' ')
  fi

  for pdir in "$problems_dir"/*/; do
    [ ! -d "$pdir" ] && continue
    local name
    name=$(basename "$pdir")

    # Apply filter
    if [ -n "$filter_list" ]; then
      local found=false
      for f in $filter_list; do
        if [ "$f" = "$name" ]; then
          found=true
          break
        fi
      done
      if [ "$found" = "false" ]; then
        continue
      fi
    fi

    # Validate required files
    if [ ! -f "$pdir/prompt.txt" ] || [ ! -f "$pdir/test.sh" ]; then
      printf "  \033[33m⚠\033[0m  Skipping %s (missing prompt.txt or test.sh)\n" "$name"
      continue
    fi

    local prompt lang diff expect
    prompt=$(cat "$pdir/prompt.txt")
    lang="python"
    diff="easy"
    expect=""

    if [ -f "$pdir/meta.txt" ]; then
      lang=$(grep '^language:' "$pdir/meta.txt" 2>/dev/null | sed 's/^language:[[:space:]]*//' || echo "python")
      diff=$(grep '^difficulty:' "$pdir/meta.txt" 2>/dev/null | sed 's/^difficulty:[[:space:]]*//' || echo "easy")
      expect=$(grep '^expected_file:' "$pdir/meta.txt" 2>/dev/null | sed 's/^expected_file:[[:space:]]*//' || echo "")
    fi

    eval "PROBLEM_NAME_${PROBLEM_COUNT}='${name}'"
    eval "PROBLEM_DIR_${PROBLEM_COUNT}='${pdir%/}'"
    eval "PROBLEM_PROMPT_${PROBLEM_COUNT}='$(echo "$prompt" | sed "s/'/'\\''/g")'"
    eval "PROBLEM_LANG_${PROBLEM_COUNT}='${lang}'"
    eval "PROBLEM_DIFF_${PROBLEM_COUNT}='${diff}'"
    eval "PROBLEM_EXPECT_${PROBLEM_COUNT}='${expect}'"
    PROBLEM_COUNT=$((PROBLEM_COUNT + 1))
  done

  if [ "$PROBLEM_COUNT" -eq 0 ]; then
    echo "  ERROR: No valid problems found in $problems_dir"
    exit 1
  fi
}

get_problem_name()   { eval echo "\$PROBLEM_NAME_${1}"; }
get_problem_dir()    { eval echo "\$PROBLEM_DIR_${1}"; }
get_problem_prompt() { eval echo "\$PROBLEM_PROMPT_${1}"; }
get_problem_lang()   { eval echo "\$PROBLEM_LANG_${1}"; }
get_problem_diff()   { eval echo "\$PROBLEM_DIFF_${1}"; }
get_problem_expect() { eval echo "\$PROBLEM_EXPECT_${1}"; }

# Run the test script for a problem against an agent's workdir.
# Returns 0 on PASS, 1 on FAIL.
run_test() {
  local problem_dir="$1"
  local workdir="$2"
  local log_file="$workdir/test.log"

  local test_script="$problem_dir/test.sh"
  if [ ! -f "$test_script" ]; then
    echo "Missing test script: $test_script" > "$log_file"
    return 1
  fi

  bash "$test_script" "$workdir" >"$log_file" 2>&1
  local status=$?
  if [ "$status" -eq 0 ]; then
    rm -f "$log_file"
  fi
  return "$status"
}

# Execute one agent on one problem.
run_agent_problem() {
  local agent="$1"
  local prompt="$2"
  local workdir="$3"
  local timeout="$4"

  agent_init_workdir "$agent" "$workdir"

  local exec_cmd
  exec_cmd=$(agent_build_exec_cmd "$agent" "$prompt" "$workdir")

  date +%s > "$workdir/.start_time"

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
