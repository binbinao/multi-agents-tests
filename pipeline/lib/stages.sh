#!/usr/bin/env bash
# Stage definitions, prompt building, and serial execution.
# Compatible with bash 3.2+.

# ── Stage prompt templates ────────────────────────────

stage_prompt_generate() {
  local user_prompt="$1"
  echo "$user_prompt"
}

stage_prompt_review() {
  local upstream_code="$1"
  cat <<PROMPT_EOF
Please review the following code. Point out bugs, style issues, and suggest improvements.
If possible, output the improved complete code directly.

--- Code to review ---
$upstream_code
PROMPT_EOF
}

stage_prompt_test() {
  local upstream_code="$1"
  cat <<PROMPT_EOF
Write comprehensive unit tests for the following code using the appropriate test framework
(pytest for Python, jest for JavaScript, go test for Go).
Save the test file with a proper name (e.g. test_xxx.py, xxx.test.js).

--- Code to test ---
$upstream_code
PROMPT_EOF
}

stage_prompt_custom() {
  local template="$1"
  local input="$2"
  echo "$template" | sed "s|{{input}}|$input|g"
}

# ── Execute a single stage ────────────────────────────

stage_execute() {
  local stage_idx="$1"
  local stage_type="$2"
  local agent="$3"
  local workdir="$4"
  local prompt="$5"
  local timeout="$6"

  local name
  name=$(agent_display_name "$agent")

  printf "\n  \033[1;36m▶ Stage %s: %s (%s)\033[0m\n" "$stage_idx" "$stage_type" "$name"

  local prompt_preview="${prompt:0:100}"
  [ ${#prompt} -gt 100 ] && prompt_preview="${prompt_preview}..."
  echo "    Prompt: $prompt_preview"

  # Init workdir
  agent_init_workdir "$agent" "$workdir"

  # Build and execute
  local exec_cmd
  exec_cmd=$(agent_build_exec_cmd "$agent" "$prompt" "$workdir")

  cat > "$workdir/.wrapper.sh" <<WRAPPER_EOF
#!/usr/bin/env bash
echo \$\$ > "$workdir/.pid"
date +%s > "$workdir/.start_time"
$exec_cmd
date +%s > "$workdir/.end_time"
WRAPPER_EOF
  chmod +x "$workdir/.wrapper.sh"

  echo "    Running..."
  bash "$workdir/.wrapper.sh" 2>/dev/null &
  local pid=$!

  # Wait with timeout
  local start_wait=$SECONDS
  while kill -0 "$pid" 2>/dev/null; do
    local elapsed=$(( SECONDS - start_wait ))
    if [ "$elapsed" -ge "$timeout" ]; then
      kill "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
      echo "TIMEOUT" > "$workdir/exit_code"
      date +%s > "$workdir/.end_time"
      printf "    \033[33m⏱ Timed out (%ss)\033[0m\n" "$timeout"
      return 1
    fi
    sleep 2
  done
  wait "$pid" 2>/dev/null || true

  # Read result
  local exit_code="?"
  [ -f "$workdir/exit_code" ] && exit_code=$(cat "$workdir/exit_code")

  local elapsed="?"
  if [ -f "$workdir/.start_time" ] && [ -f "$workdir/.end_time" ]; then
    local st et
    st=$(cat "$workdir/.start_time")
    et=$(cat "$workdir/.end_time")
    elapsed=$(( et - st ))
  fi

  if [ "$exit_code" = "0" ]; then
    printf "    \033[32m✔ Done (%ss)\033[0m\n" "$elapsed"
  else
    printf "    \033[31m✘ Failed (%ss, exit=%s)\033[0m\n" "$elapsed" "$exit_code"
  fi

  return 0
}

# ── Execute stage: detect test framework and run ──────

stage_execute_tests() {
  local stage_idx="$1"
  local workdir="$2"
  local timeout="$3"

  printf "\n  \033[1;36m▶ Stage %s: execute (auto-detect)\033[0m\n" "$stage_idx"

  mkdir -p "$workdir"
  date +%s > "$workdir/.start_time"

  local test_cmd=""
  local found_framework=""

  # Detect test framework by examining files
  if ls "$workdir"/test_*.py "$workdir"/*_test.py 2>/dev/null | head -1 >/dev/null 2>&1; then
    test_cmd="cd '$workdir' && python -m pytest -v 2>&1"
    found_framework="pytest"
  elif ls "$workdir"/*.test.js "$workdir"/*.spec.js 2>/dev/null | head -1 >/dev/null 2>&1; then
    test_cmd="cd '$workdir' && npx jest --verbose 2>&1"
    found_framework="jest"
  elif ls "$workdir"/*_test.go 2>/dev/null | head -1 >/dev/null 2>&1; then
    test_cmd="cd '$workdir' && go test -v ./... 2>&1"
    found_framework="go test"
  elif [ -f "$workdir/Makefile" ]; then
    test_cmd="cd '$workdir' && make test 2>&1"
    found_framework="make test"
  fi

  if [ -z "$test_cmd" ]; then
    echo "    No test framework detected. Skipping."
    echo "0" > "$workdir/exit_code"
    date +%s > "$workdir/.end_time"
    echo "No test files detected" > "$workdir/output.log"
    return 0
  fi

  echo "    Detected: $found_framework"
  echo "    Running tests..."

  eval "$test_cmd" | tee "$workdir/output.log"
  local test_exit=${PIPESTATUS[0]:-$?}
  echo "$test_exit" > "$workdir/exit_code"
  date +%s > "$workdir/.end_time"

  local elapsed="?"
  if [ -f "$workdir/.start_time" ] && [ -f "$workdir/.end_time" ]; then
    local st et
    st=$(cat "$workdir/.start_time")
    et=$(cat "$workdir/.end_time")
    elapsed=$(( et - st ))
  fi

  if [ "$test_exit" = "0" ]; then
    printf "    \033[32m✔ Tests passed (%ss)\033[0m\n" "$elapsed"
  else
    printf "    \033[31m✘ Tests failed (%ss, exit=%s)\033[0m\n" "$elapsed" "$test_exit"
  fi

  return 0
}
