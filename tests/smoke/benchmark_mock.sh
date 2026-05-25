#!/usr/bin/env bash

set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

make_mock_codex() {
  local bin_path="$1"
  local mode="$2"

  cat > "$bin_path" <<'EOF'
#!/usr/bin/env bash
set -eo pipefail

if [ "${1:-}" = "--version" ]; then
  echo "mock-codex 1.0.0"
  exit 0
fi

if [ "${1:-}" = "exec" ]; then
  shift
  if [ "${1:-}" = "--full-auto" ]; then
    shift
  fi

  mode="${MOCK_CODEX_MODE:-pass}"
  if [ "$mode" = "pass" ]; then
    cat <<'PYCODE'
```python
# filename: fizzbuzz.py
def fizzbuzz(n):
    out = []
    for i in range(1, n + 1):
        if i % 15 == 0:
            out.append("FizzBuzz")
        elif i % 3 == 0:
            out.append("Fizz")
        elif i % 5 == 0:
            out.append("Buzz")
        else:
            out.append(str(i))
    return out
```
PYCODE
  else
    cat <<'PYCODE'
```python
# filename: fizzbuzz.py
def fizzbuzz(n):
    return ["wrong"]
```
PYCODE
  fi
  exit 0
fi

echo "unsupported invocation: $*" >&2
exit 1
EOF

  chmod +x "$bin_path"
  export MOCK_CODEX_MODE="$mode"
}

assert_file_exists() {
  local file_path="$1"
  if [ ! -f "$file_path" ]; then
    echo "ASSERT FAIL: expected file to exist: $file_path"
    exit 1
  fi
}

assert_file_not_exists() {
  local file_path="$1"
  if [ -f "$file_path" ]; then
    echo "ASSERT FAIL: expected file to not exist: $file_path"
    exit 1
  fi
}

assert_file_contains() {
  local file_path="$1"
  local expected="$2"
  if ! grep -Fq "$expected" "$file_path"; then
    echo "ASSERT FAIL: expected '$expected' in $file_path"
    exit 1
  fi
}

latest_run_dir() {
  local root="$1"
  local latest_name=""
  local entry name
  for entry in "$root"/*; do
    [ -d "$entry" ] || continue
    name="${entry##*/}"
    if [ -z "$latest_name" ] || [ "$name" \> "$latest_name" ]; then
      latest_name="$name"
    fi
  done

  if [ -z "$latest_name" ]; then
    echo "ASSERT FAIL: no run directory found under $root"
    exit 1
  fi

  echo "$root/$latest_name"
}

run_pass_case() {
  local temp_root="$1"
  local mock_bin="$2"
  local run_root="$temp_root/pass-runs"

  make_mock_codex "$mock_bin" "pass"
  AGENT_CODEX_BIN="$mock_bin" "$PROJECT_ROOT/benchmark/benchmark.sh" \
    --agents codex \
    --suite fizzbuzz \
    --run-dir "$run_root" >/dev/null

  local run_dir
  run_dir=$(latest_run_dir "$run_root")

  assert_file_exists "$run_dir/manifest.json"
  assert_file_contains "$run_dir/manifest.json" "\"tool\": \"benchmark\""
  assert_file_contains "$run_dir/manifest.json" "\"run_slug\":"
  assert_file_contains "$run_dir/manifest.json" "\"problem_count\": 1"
  assert_file_contains "$run_dir/manifest.json" "\"id\": \"codex\""
  assert_file_contains "$run_dir/manifest.json" "\"version\": \"1.0.0\""
  assert_file_contains "$run_dir/report/results.csv" "fizzbuzz,codex,true"
  assert_file_not_exists "$run_dir/fizzbuzz_codex/test.log"
}

run_fail_case() {
  local temp_root="$1"
  local mock_bin="$2"
  local run_root="$temp_root/fail-runs"

  make_mock_codex "$mock_bin" "fail"
  AGENT_CODEX_BIN="$mock_bin" "$PROJECT_ROOT/benchmark/benchmark.sh" \
    --agents codex \
    --suite fizzbuzz \
    --run-dir "$run_root" >/dev/null

  local run_dir
  run_dir=$(latest_run_dir "$run_root")

  assert_file_contains "$run_dir/report/results.csv" "fizzbuzz,codex,false"
  assert_file_exists "$run_dir/fizzbuzz_codex/test.log"
}

main() {
  local temp_root
  temp_root=$(mktemp -d)
  local mock_bin="$temp_root/mock-codex"

  trap 'rm -rf "$temp_root"' EXIT

  run_pass_case "$temp_root" "$mock_bin"
  run_fail_case "$temp_root" "$mock_bin"

  echo "PASS: benchmark mock smoke tests"
}

main "$@"
