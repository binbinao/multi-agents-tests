#!/usr/bin/env bash
# Dispatcher report generation: terminal progress, ASCII summary, Markdown report.
# Compatible with bash 3.2+.

# ── Live progress display ─────────────────────────────

print_task_running() {
  local idx="$1"
  local agent="$2"
  local output="$3"
  local prompt="$4"

  local name
  name=$(agent_display_name "$agent")
  local short_prompt
  short_prompt=$(echo "$prompt" | cut -c1-40)
  [ ${#prompt} -gt 40 ] && short_prompt="${short_prompt}..."

  printf "  ⏳ #%-2d [%-7s] %-12s %s\n" "$((idx+1))" "$name" "$output" "$short_prompt"
}

print_task_done() {
  local idx="$1"
  local agent="$2"
  local output="$3"
  local elapsed="$4"
  local file_count="$5"

  local name
  name=$(agent_display_name "$agent")
  printf "  \033[32m✅\033[0m #%-2d [%-7s] %-12s done (%ss, %s files)\n" "$((idx+1))" "$name" "$output" "$elapsed" "$file_count"
}

print_task_failed() {
  local idx="$1"
  local agent="$2"
  local output="$3"
  local elapsed="$4"

  local name
  name=$(agent_display_name "$agent")
  printf "  \033[31m❌\033[0m #%-2d [%-7s] %-12s failed (%ss)\n" "$((idx+1))" "$name" "$output" "$elapsed"
}

# ── ASCII summary ─────────────────────────────────────

dispatcher_report_ascii() {
  local run_dir="$1"
  local task_count="$2"
  local wall_time="$3"

  echo ""
  printf "\033[1;33m  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m\n"
  printf "\033[1;33m  Task Summary\033[0m\n"
  printf "\033[1;33m  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m\n"
  echo ""

  printf "  %-4s %-8s %-14s %-8s %-6s %-6s\n" "#" "Agent" "Output" "Time" "Files" "Lines"
  printf "  %-4s %-8s %-14s %-8s %-6s %-6s\n" "----" "--------" "--------------" "--------" "------" "------"

  local total_files=0
  local total_lines=0

  local i=0
  while [ "$i" -lt "$task_count" ]; do
    local agent output workdir
    agent=$(get_task_agent "$i")
    output=$(get_task_output "$i")
    workdir="$run_dir/task_${i}"

    local name
    name=$(agent_display_name "$agent")

    local elapsed file_count lines
    elapsed=$(get_result_field "$workdir" "elapsed_seconds")
    file_count=$(get_result_field "$workdir" "file_count")
    lines=$(get_result_field "$workdir" "total_lines")

    printf "  %-4s %-8s %-14s %-8s %-6s %-6s\n" "$((i+1))" "$name" "$output" "${elapsed}s" "$file_count" "$lines"

    [ "$file_count" != "?" ] && total_files=$((total_files + file_count))
    [ "$lines" != "?" ] && total_lines=$((total_lines + lines))

    i=$((i + 1))
  done

  echo ""
  echo "  Total: ${task_count} tasks, ${total_files} files, ${total_lines} lines, ${wall_time}s (wall)"
  printf "\033[1;33m  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m\n"
}

# ── Markdown report ───────────────────────────────────

dispatcher_report_markdown() {
  local run_dir="$1"
  local project="$2"
  local task_count="$3"
  local wall_time="$4"

  local report_dir="$run_dir/report"
  mkdir -p "$report_dir"
  local report_file="$report_dir/report.md"

  local timestamp
  timestamp=$(date '+%Y-%m-%d %H:%M:%S')

  {
    echo "# Dispatch Report"
    echo ""
    echo "- **Time**: $timestamp"
    echo "- **Project**: $project"
    echo "- **Tasks**: $task_count"
    echo "- **Wall time**: ${wall_time}s"
    echo ""
    echo "---"
    echo ""
    echo "## Task Results"
    echo ""
    echo "| # | Agent | Output | Time | Files | Lines | Status |"
    echo "|---|-------|--------|------|-------|-------|--------|"

    local i=0
    while [ "$i" -lt "$task_count" ]; do
      local agent output workdir
      agent=$(get_task_agent "$i")
      output=$(get_task_output "$i")
      workdir="$run_dir/task_${i}"

      local name
      name=$(agent_display_name "$agent")

      local elapsed file_count lines exit_code status
      elapsed=$(get_result_field "$workdir" "elapsed_seconds")
      file_count=$(get_result_field "$workdir" "file_count")
      lines=$(get_result_field "$workdir" "total_lines")
      exit_code=$(get_result_field "$workdir" "exit_code")

      if [ "$exit_code" = "0" ]; then
        status="✅"
      else
        status="❌"
      fi

      echo "| $((i+1)) | $name | \`$output\` | ${elapsed}s | $file_count | $lines | $status |"

      i=$((i + 1))
    done

    echo ""
    echo "---"
    echo ""
    echo "## Task Details"

    local i=0
    while [ "$i" -lt "$task_count" ]; do
      local agent output prompt workdir
      agent=$(get_task_agent "$i")
      output=$(get_task_output "$i")
      prompt=$(get_task_prompt "$i")
      workdir="$run_dir/task_${i}"

      local name
      name=$(agent_display_name "$agent")

      echo ""
      echo "### Task #$((i+1)): $output ($name)"
      echo ""
      echo "**Prompt**: $prompt"
      echo ""

      # List generated files
      local files
      files=$(get_result_field "$workdir" "files")
      if [ -n "$files" ] && [ "$files" != "?" ]; then
        echo "**Generated files**: $files"
      else
        echo "**Generated files**: none"
      fi

      i=$((i + 1))
    done

  } > "$report_file"

  echo ""
  echo "  Report: $report_file"
}

# ── Merge output ──────────────────────────────────────

dispatcher_merge_output() {
  local run_dir="$1"
  local output_dir="$2"
  local task_count="$3"

  mkdir -p "$output_dir"

  local i=0
  while [ "$i" -lt "$task_count" ]; do
    local output workdir
    output=$(get_task_output "$i")
    workdir="$run_dir/task_${i}"

    local target_dir="$output_dir/$output"
    mkdir -p "$target_dir"

    # Copy generated files (skip metadata)
    if [ -d "$workdir" ]; then
      local file
      while IFS= read -r file; do
        [ -z "$file" ] && continue
        local relpath="${file#$workdir/}"
        case "$relpath" in
          .git/*|__pycache__/*|*.pyc|output.log|exit_code|.start_time|.end_time|.result.json|.wrapper.sh|.pid)
            continue ;;
        esac
        local dest="$target_dir/$relpath"
        mkdir -p "$(dirname "$dest")"
        cp "$file" "$dest" 2>/dev/null
      done <<EOF
$(find "$workdir" -type f 2>/dev/null)
EOF
    fi

    i=$((i + 1))
  done

  echo "  Output: $output_dir"
}
