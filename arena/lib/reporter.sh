#!/usr/bin/env bash
# Report generation: ASCII terminal report and Markdown file.
# Compatible with bash 3.2+.

report_ascii() {
  local run_dir="$1"
  local prompt="$2"
  shift 2
  local agents="$*"

  local prompt_short="${prompt:0:55}"
  [ ${#prompt} -gt 55 ] && prompt_short="${prompt_short}..."

  echo ""
  echo ""
  printf "\033[1;33m  ╔══════════════════════════════════════════════════════════════╗\033[0m\n"
  printf "\033[1;33m  ║              Arena Report                                   ║\033[0m\n"
  printf "\033[1;33m  ╠══════════════════════════════════════════════════════════════╣\033[0m\n"
  printf "\033[1;33m  ║\033[0m  Task: %-54s \033[1;33m║\033[0m\n" "$prompt_short"
  printf "\033[1;33m  ╠═══════════╦══════════╦════════╦════════╦═══════════════════╣\033[0m\n"
  printf "\033[1;33m  ║\033[0m  \033[1mAgent\033[0m    \033[1;33m║\033[0m  \033[1mTime\033[0m    \033[1;33m║\033[0m \033[1mFiles\033[0m  \033[1;33m║\033[0m \033[1mLines\033[0m  \033[1;33m║\033[0m  \033[1mStatus\033[0m            \033[1;33m║\033[0m\n"
  printf "\033[1;33m  ╠═══════════╬══════════╬════════╬════════╬═══════════════════╣\033[0m\n"

  for agent in $agents; do
    local workdir="$run_dir/$agent"
    local name elapsed files lines exit_code status_icon status_text

    name=$(agent_display_name "$agent")
    elapsed=$(get_result_field "$workdir" "elapsed_seconds")
    files=$(get_result_field "$workdir" "file_count")
    lines=$(get_result_field "$workdir" "total_lines")
    exit_code=$(get_result_field "$workdir" "exit_code")

    if [ "$exit_code" = "TIMEOUT" ]; then
      status_icon="\033[33m⏱\033[0m"
      status_text="TIMEOUT"
      elapsed="--"
    elif [ "$exit_code" = "0" ]; then
      status_icon="\033[32m✔\033[0m"
      status_text="DONE"
    elif [ "$exit_code" = "?" ]; then
      status_icon="\033[31m?\033[0m"
      status_text="UNKNOWN"
    else
      status_icon="\033[31m✘\033[0m"
      status_text="FAIL (exit=$exit_code)"
    fi

    [ "$elapsed" != "--" ] && [ "$elapsed" != "?" ] && elapsed="${elapsed}s"

    printf "\033[1;33m  ║\033[0m  %-8s \033[1;33m║\033[0m  %6s  \033[1;33m║\033[0m  %4s  \033[1;33m║\033[0m  %4s  \033[1;33m║\033[0m  %b %-15s \033[1;33m║\033[0m\n" \
      "$name" "$elapsed" "$files" "$lines" "$status_icon" "$status_text"
  done

  printf "\033[1;33m  ╚═══════════╩══════════╩════════╩════════╩═══════════════════╝\033[0m\n"
  echo ""

  # Show generated files per agent
  echo "  Generated files:"
  for agent in $agents; do
    local workdir="$run_dir/$agent"
    local exit_code
    exit_code=$(get_result_field "$workdir" "exit_code")
    [ "$exit_code" = "TIMEOUT" ] || [ "$exit_code" = "?" ] && continue

    local name
    name=$(agent_display_name "$agent")
    printf "\n  \033[1;36m[%s]\033[0m\n" "$name"

    while IFS= read -r file; do
      [ -z "$file" ] && continue
      case "$file" in
        .git/*|__pycache__/*|*.pyc|output.log|exit_code|.start_time|.end_time|.result.json|.wrapper.sh|.pid)
          continue ;;
      esac
      printf "    %s\n" "$file"
    done <<EOF
$(cd "$workdir" 2>/dev/null && find . -type f | sed 's|^\./||' | sort)
EOF
  done
  echo ""
}

report_markdown() {
  local run_dir="$1"
  local prompt="$2"
  shift 2
  local agents="$*"

  local report_dir="$run_dir/report"
  mkdir -p "$report_dir"
  local report_file="$report_dir/report.md"
  local timestamp
  timestamp=$(date '+%Y-%m-%d %H:%M:%S')

  {
    echo "# Arena Report"
    echo ""
    echo "- **Time**: $timestamp"
    echo "- **Task**: $prompt"
    echo "- **Agents**: $agents"
    echo ""
    echo "## Results"
    echo ""
    echo "| Agent | Time | Files | Lines | Status |"
    echo "|-------|------|-------|-------|--------|"

    for agent in $agents; do
      local workdir="$run_dir/$agent"
      local name elapsed files lines exit_code status

      name=$(agent_display_name "$agent")
      elapsed=$(get_result_field "$workdir" "elapsed_seconds")
      files=$(get_result_field "$workdir" "file_count")
      lines=$(get_result_field "$workdir" "total_lines")
      exit_code=$(get_result_field "$workdir" "exit_code")

      if [ "$exit_code" = "TIMEOUT" ]; then
        status="TIMEOUT"
        elapsed="--"
      elif [ "$exit_code" = "0" ]; then
        status="DONE"
      else
        status="FAIL (exit=$exit_code)"
      fi

      [ "$elapsed" != "--" ] && [ "$elapsed" != "?" ] && elapsed="${elapsed}s"

      echo "| $name | $elapsed | $files | $lines | $status |"
    done

    echo ""
    echo "## Generated Code"

    for agent in $agents; do
      local workdir="$run_dir/$agent"
      local exit_code
      exit_code=$(get_result_field "$workdir" "exit_code")
      [ "$exit_code" = "TIMEOUT" ] || [ "$exit_code" = "?" ] && continue

      local name
      name=$(agent_display_name "$agent")
      echo ""
      echo "### $name"
      echo ""

      while IFS= read -r file; do
        [ -z "$file" ] && continue
        case "$file" in
          .git/*|__pycache__/*|*.pyc|output.log|exit_code|.start_time|.end_time|.result.json|.wrapper.sh|.pid)
            continue ;;
        esac

        echo "<details>"
        echo "<summary>$file</summary>"
        echo ""

        local ext="${file##*.}"
        local lang=""
        case "$ext" in
          py) lang="python" ;; js) lang="javascript" ;; ts) lang="typescript" ;;
          go) lang="go" ;; rs) lang="rust" ;; java) lang="java" ;;
          sh|bash) lang="bash" ;; rb) lang="ruby" ;; *) lang="" ;;
        esac

        echo "\`\`\`${lang}"
        cat "$workdir/$file" 2>/dev/null
        echo ""
        echo "\`\`\`"
        echo ""
        echo "</details>"
      done <<EOF
$(cd "$workdir" 2>/dev/null && find . -type f | sed 's|^\./||' | sort)
EOF
    done

    echo ""
    echo "## Agent Output Logs"

    for agent in $agents; do
      local workdir="$run_dir/$agent"
      local name
      name=$(agent_display_name "$agent")
      echo ""
      echo "### $name"
      echo ""
      echo "<details>"
      echo "<summary>Full output</summary>"
      echo ""
      echo "\`\`\`"
      [ -f "$workdir/output.log" ] && cat "$workdir/output.log"
      echo "\`\`\`"
      echo ""
      echo "</details>"
    done

  } > "$report_file"

  echo "  Report saved: $report_file"
}
