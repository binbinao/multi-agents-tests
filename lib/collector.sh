#!/usr/bin/env bash
# Result collection: files, timing, stdout/stderr output.
# Compatible with bash 3.2+.

collect_results() {
  local agent="$1"
  local workdir="$2"

  local result_file="$workdir/.result.json"

  local exit_code="?"
  [ -f "$workdir/exit_code" ] && exit_code=$(cat "$workdir/exit_code")

  local elapsed="?"
  if [ -f "$workdir/.start_time" ]; then
    local start_ts end_ts
    start_ts=$(cat "$workdir/.start_time")
    if [ -f "$workdir/.end_time" ]; then
      end_ts=$(cat "$workdir/.end_time")
    else
      end_ts=$(date +%s)
    fi
    elapsed=$(( end_ts - start_ts ))
  fi

  local output_size=0
  [ -f "$workdir/output.log" ] && output_size=$(wc -c < "$workdir/output.log" | tr -d ' ')

  # Collect generated files (exclude arena metadata)
  local file_count=0
  local total_lines=0
  local file_list=""

  while IFS= read -r file; do
    [ -z "$file" ] && continue
    local relpath="${file#$workdir/}"
    case "$relpath" in
      .git/*|__pycache__/*|*.pyc|output.log|exit_code|.start_time|.end_time|.result.json|.wrapper.sh|.pid)
        continue ;;
    esac
    file_count=$((file_count + 1))
    local lines
    lines=$(wc -l < "$file" 2>/dev/null | tr -d ' ')
    total_lines=$((total_lines + lines))
    if [ -z "$file_list" ]; then
      file_list="\"$relpath\""
    else
      file_list="${file_list}, \"$relpath\""
    fi
  done <<EOF
$(find "$workdir" -type f 2>/dev/null)
EOF

  cat > "$result_file" <<RESULT_EOF
{
  "agent": "$agent",
  "exit_code": "$exit_code",
  "elapsed_seconds": $elapsed,
  "output_bytes": $output_size,
  "file_count": $file_count,
  "total_lines": $total_lines,
  "files": [$file_list]
}
RESULT_EOF
}

collect_all_results() {
  local run_dir="$1"
  shift
  local agents="$*"

  for agent in $agents; do
    local workdir="$run_dir/$agent"
    if [ -d "$workdir" ]; then
      collect_results "$agent" "$workdir"
    fi
  done
}

get_result_field() {
  local workdir="$1"
  local field="$2"

  local result_file="$workdir/.result.json"
  if [ ! -f "$result_file" ]; then
    echo "?"
    return
  fi

  grep -o "\"$field\":[[:space:]]*[^,}]*" "$result_file" | head -1 | sed 's/.*:[[:space:]]*//' | tr -d '"'
}
