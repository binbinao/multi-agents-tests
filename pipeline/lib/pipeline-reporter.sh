#!/usr/bin/env bash
# Pipeline-specific report generation.
# Compatible with bash 3.2+.

pipeline_report_ascii() {
  local run_dir="$1"
  local prompt="$2"
  local stages="$3"

  local prompt_short="${prompt:0:55}"
  [ ${#prompt} -gt 55 ] && prompt_short="${prompt_short}..."

  echo ""
  printf "\033[1;33m  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m\n"
  printf "\033[1;33m  Pipeline Report\033[0m\n"
  printf "\033[1;33m  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m\n"
  echo "  Task: $prompt_short"
  echo ""

  local stage_idx=1
  local total_elapsed=0
  local total_files=0
  local total_lines=0

  for spec in $stages; do
    parse_stage_spec "$spec"
    local stype="$STAGE_TYPE"
    local sagent="$STAGE_AGENT"

    local stage_dir="$run_dir/stage_${stage_idx}_${stype}"
    [ -n "$sagent" ] && stage_dir="${stage_dir}_${sagent}"

    local elapsed files lines exit_code status_icon status_text agent_label

    if [ -n "$sagent" ]; then
      agent_label=$(agent_display_name "$sagent")
    else
      agent_label="auto"
    fi

    # Collect results for this stage dir
    if [ -d "$stage_dir" ]; then
      collect_results "${sagent:-execute}" "$stage_dir"
      elapsed=$(get_result_field "$stage_dir" "elapsed_seconds")
      files=$(get_result_field "$stage_dir" "file_count")
      lines=$(get_result_field "$stage_dir" "total_lines")
      exit_code=$(get_result_field "$stage_dir" "exit_code")
    else
      elapsed="?"
      files="0"
      lines="0"
      exit_code="?"
    fi

    if [ "$exit_code" = "TIMEOUT" ]; then
      status_icon="\033[33m⏱\033[0m"
      status_text="TIMEOUT"
    elif [ "$exit_code" = "0" ]; then
      status_icon="\033[32m✔\033[0m"
      status_text="OK"
    elif [ "$exit_code" = "?" ]; then
      status_icon="\033[90m-\033[0m"
      status_text="SKIP"
    else
      status_icon="\033[31m✘\033[0m"
      status_text="FAIL"
    fi

    [ "$elapsed" != "?" ] && total_elapsed=$((total_elapsed + elapsed))
    [ "$files" != "?" ] && total_files=$((total_files + files))
    [ "$lines" != "?" ] && total_lines=$((total_lines + lines))

    local time_display="$elapsed"
    [ "$time_display" != "?" ] && time_display="${time_display}s"

    printf "  %b Stage %d: %-10s (%-8s)  %5s  %2s files  %4s lines\n" \
      "$status_icon" "$stage_idx" "$stype" "$agent_label" \
      "$time_display" "$files" "$lines"

    stage_idx=$((stage_idx + 1))
  done

  echo ""
  printf "  \033[1mTotal: %ss | Files: %s | Lines: %s\033[0m\n" \
    "$total_elapsed" "$total_files" "$total_lines"
  printf "\033[1;33m  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m\n"
}

pipeline_report_markdown() {
  local run_dir="$1"
  local prompt="$2"
  local stages="$3"

  local report_dir="$run_dir/report"
  mkdir -p "$report_dir"
  local report_file="$report_dir/report.md"
  local timestamp
  timestamp=$(date '+%Y-%m-%d %H:%M:%S')

  {
    echo "# Pipeline Report"
    echo ""
    echo "- **Time**: $timestamp"
    echo "- **Task**: $prompt"
    echo "- **Stages**: $stages"
    echo ""
    echo "## Stage Summary"
    echo ""
    echo "| # | Type | Agent | Time | Files | Lines | Status |"
    echo "|---|------|-------|------|-------|-------|--------|"

    local stage_idx=1
    for spec in $stages; do
      parse_stage_spec "$spec"
      local stype="$STAGE_TYPE"
      local sagent="$STAGE_AGENT"

      local stage_dir="$run_dir/stage_${stage_idx}_${stype}"
      [ -n "$sagent" ] && stage_dir="${stage_dir}_${sagent}"

      local agent_label elapsed files lines exit_code status

      if [ -n "$sagent" ]; then
        agent_label=$(agent_display_name "$sagent")
      else
        agent_label="auto"
      fi

      if [ -d "$stage_dir" ]; then
        elapsed=$(get_result_field "$stage_dir" "elapsed_seconds")
        files=$(get_result_field "$stage_dir" "file_count")
        lines=$(get_result_field "$stage_dir" "total_lines")
        exit_code=$(get_result_field "$stage_dir" "exit_code")
      else
        elapsed="?"; files="0"; lines="0"; exit_code="?"
      fi

      if [ "$exit_code" = "0" ]; then
        status="OK"
      elif [ "$exit_code" = "TIMEOUT" ]; then
        status="TIMEOUT"
      elif [ "$exit_code" = "?" ]; then
        status="SKIP"
      else
        status="FAIL (exit=$exit_code)"
      fi

      [ "$elapsed" != "?" ] && elapsed="${elapsed}s"

      echo "| $stage_idx | $stype | $agent_label | $elapsed | $files | $lines | $status |"
      stage_idx=$((stage_idx + 1))
    done

    echo ""
    echo "## Stage Details"

    stage_idx=1
    for spec in $stages; do
      parse_stage_spec "$spec"
      local stype="$STAGE_TYPE"
      local sagent="$STAGE_AGENT"

      local stage_dir="$run_dir/stage_${stage_idx}_${stype}"
      [ -n "$sagent" ] && stage_dir="${stage_dir}_${sagent}"

      local agent_label
      if [ -n "$sagent" ]; then
        agent_label=$(agent_display_name "$sagent")
      else
        agent_label="auto"
      fi

      echo ""
      echo "### Stage $stage_idx: $stype ($agent_label)"
      echo ""

      # List generated files with content
      if [ -d "$stage_dir" ]; then
        while IFS= read -r file; do
          [ -z "$file" ] && continue
          case "$file" in
            .git/*|__pycache__/*|*.pyc|output.log|exit_code|.start_time|.end_time|.result.json|.wrapper.sh|.pid)
              continue ;;
          esac
          local ext="${file##*.}"
          local lang=""
          case "$ext" in
            py) lang="python" ;; js) lang="javascript" ;; ts) lang="typescript" ;;
            go) lang="go" ;; sh) lang="bash" ;; *) lang="" ;;
          esac
          echo "<details>"
          echo "<summary>$file</summary>"
          echo ""
          echo "\`\`\`${lang}"
          cat "$stage_dir/$file" 2>/dev/null
          echo ""
          echo "\`\`\`"
          echo "</details>"
          echo ""
        done <<EOF
$(cd "$stage_dir" 2>/dev/null && find . -type f | sed 's|^\./||' | sort)
EOF

        # Output log
        echo "<details>"
        echo "<summary>Output log</summary>"
        echo ""
        echo "\`\`\`"
        [ -f "$stage_dir/output.log" ] && cat "$stage_dir/output.log"
        echo "\`\`\`"
        echo "</details>"
      fi

      stage_idx=$((stage_idx + 1))
    done
  } > "$report_file"

  echo ""
  echo "  Report saved: $report_file"
}

# ── Merge final output ────────────────────────────────
# Copies all source files from all stages into a single output/ directory.

pipeline_merge_output() {
  local run_dir="$1"
  local stages="$2"

  local output_dir="$run_dir/output"
  mkdir -p "$output_dir"

  local stage_idx=1
  for spec in $stages; do
    parse_stage_spec "$spec"
    local stype="$STAGE_TYPE"
    local sagent="$STAGE_AGENT"

    local stage_dir="$run_dir/stage_${stage_idx}_${stype}"
    [ -n "$sagent" ] && stage_dir="${stage_dir}_${sagent}"

    if [ -d "$stage_dir" ]; then
      while IFS= read -r f; do
        [ -z "$f" ] && continue
        local rel="${f#$stage_dir/}"
        case "$rel" in
          .git/*|__pycache__/*|*.pyc|output.log|exit_code|.start_time|.end_time|.result.json|.wrapper.sh|.pid)
            continue ;;
        esac
        local dst="$output_dir/$rel"
        local dst_dir
        dst_dir=$(dirname "$dst")
        mkdir -p "$dst_dir"
        cp "$f" "$dst"
      done <<EOF
$(find "$stage_dir" -type f 2>/dev/null)
EOF
    fi

    stage_idx=$((stage_idx + 1))
  done

  local file_count=0
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    file_count=$((file_count + 1))
  done <<EOF
$(find "$output_dir" -type f 2>/dev/null)
EOF

  echo "  Output dir: $output_dir ($file_count files)"
}
