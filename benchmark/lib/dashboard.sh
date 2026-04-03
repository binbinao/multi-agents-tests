#!/usr/bin/env bash
# Benchmark dashboard: ASCII scorecard, Markdown report, CSV export.
# Compatible with bash 3.2+.

# ── ASCII Scorecard ───────────────────────────────────

dashboard_ascii() {
  local agents="$1"
  local problem_count="$2"

  echo ""
  printf "\033[1;33m  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m\n"
  printf "\033[1;33m                       BENCHMARK SCORECARD\033[0m\n"
  printf "\033[1;33m  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m\n"
  echo ""

  # Header row
  printf "  %-18s" "Problem"
  for agent in $agents; do
    local name
    name=$(agent_display_name "$agent")
    printf " %-14s" "$name"
  done
  echo ""

  # Separator
  printf "  %-18s" "──────────────────"
  for _ in $agents; do
    printf " %-14s" "──────────────"
  done
  echo ""

  # Problem rows
  local i=0
  while [ "$i" -lt "$problem_count" ]; do
    local pname
    pname=$(get_problem_name "$i")

    printf "  %-18s" "$pname"

    for agent in $agents; do
      local passed elapsed
      passed=$(get_score "$pname" "$agent" "passed")
      elapsed=$(get_score "$pname" "$agent" "elapsed")

      if [ "$passed" = "true" ]; then
        printf " \033[32m✅ %3ss\033[0m        " "$elapsed"
      elif [ "$elapsed" = "?" ]; then
        printf " \033[90m--\033[0m             "
      else
        printf " \033[31m❌ %3ss\033[0m        " "$elapsed"
      fi
    done
    echo ""

    i=$((i + 1))
  done

  # Separator
  printf "  %-18s" "──────────────────"
  for _ in $agents; do
    printf " %-14s" "──────────────"
  done
  echo ""

  # Summary rows
  # Pass Rate
  printf "  %-18s" "Pass Rate"
  for agent in $agents; do
    compute_agent_summary "$agent" "$problem_count"
    local pct=$((AGENT_PASS_COUNT * 100 / (AGENT_TOTAL > 0 ? AGENT_TOTAL : 1)))
    printf " %-14s" "${AGENT_PASS_COUNT}/${AGENT_TOTAL} ${pct}%"
  done
  echo ""

  # Avg Time
  printf "  %-18s" "Avg Time"
  for agent in $agents; do
    compute_agent_summary "$agent" "$problem_count"
    printf " %-14s" "${AGENT_AVG_TIME}s"
  done
  echo ""

  # Score (stars are 3 bytes each in UTF-8, so pad to 24 to get ~14 display cols)
  printf "  %-18s" "Score"
  for agent in $agents; do
    compute_agent_summary "$agent" "$problem_count"
    printf " %-24s" "$AGENT_STAR_RATING"
  done
  echo ""

  printf "\033[1;33m  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m\n"
}

# ── Markdown Report ───────────────────────────────────

dashboard_markdown() {
  local run_dir="$1"
  local agents="$2"
  local problem_count="$3"

  local report_dir="$run_dir/report"
  mkdir -p "$report_dir"
  local report_file="$report_dir/report.md"

  local timestamp
  timestamp=$(date '+%Y-%m-%d %H:%M:%S')

  {
    echo "# Benchmark Report"
    echo ""
    echo "- **Time**: $timestamp"
    echo "- **Problems**: $problem_count"
    echo "- **Agents**: $(echo $agents | tr ' ' ', ')"
    echo ""
    echo "---"
    echo ""

    # Scorecard table
    echo "## Scorecard"
    echo ""
    printf "| Problem |"
    for agent in $agents; do
      local name
      name=$(agent_display_name "$agent")
      printf " %s |" "$name"
    done
    echo ""
    printf '%s' "|---------|"
    for _ in $agents; do
      printf '%s' "--------|"
    done
    echo ""

    local i=0
    while [ "$i" -lt "$problem_count" ]; do
      local pname
      pname=$(get_problem_name "$i")
      printf "| %s |" "$pname"

      for agent in $agents; do
        local passed elapsed
        passed=$(get_score "$pname" "$agent" "passed")
        elapsed=$(get_score "$pname" "$agent" "elapsed")

        if [ "$passed" = "true" ]; then
          printf " ✅ %ss |" "$elapsed"
        else
          printf " ❌ %ss |" "$elapsed"
        fi
      done
      echo ""

      i=$((i + 1))
    done

    echo ""
    echo "## Summary"
    echo ""
    echo "| Agent | Pass Rate | Avg Time | Score |"
    echo "|-------|-----------|----------|-------|"

    for agent in $agents; do
      local name
      name=$(agent_display_name "$agent")
      compute_agent_summary "$agent" "$problem_count"
      local pct=$((AGENT_PASS_COUNT * 100 / (AGENT_TOTAL > 0 ? AGENT_TOTAL : 1)))
      echo "| $name | ${AGENT_PASS_COUNT}/${AGENT_TOTAL} (${pct}%) | ${AGENT_AVG_TIME}s | $AGENT_STAR_RATING |"
    done

  } > "$report_file"

  echo ""
  echo "  Report: $report_file"
}

# ── CSV Export ────────────────────────────────────────

dashboard_csv() {
  local run_dir="$1"
  local agents="$2"
  local problem_count="$3"

  local report_dir="$run_dir/report"
  mkdir -p "$report_dir"
  local csv_file="$report_dir/results.csv"

  {
    echo "problem,agent,passed,elapsed_s,file_count,total_lines"

    local i=0
    while [ "$i" -lt "$problem_count" ]; do
      local pname
      pname=$(get_problem_name "$i")

      for agent in $agents; do
        local passed elapsed file_count total_lines
        passed=$(get_score "$pname" "$agent" "passed")
        elapsed=$(get_score "$pname" "$agent" "elapsed")
        file_count=$(get_score "$pname" "$agent" "file_count")
        total_lines=$(get_score "$pname" "$agent" "total_lines")
        echo "$pname,$agent,$passed,$elapsed,$file_count,$total_lines"
      done

      i=$((i + 1))
    done
  } > "$csv_file"

  echo "  CSV:    $csv_file"
}
