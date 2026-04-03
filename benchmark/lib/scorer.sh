#!/usr/bin/env bash
# Scoring system for benchmark results.
# Compatible with bash 3.2+.
#
# Score data is stored as flat files:
#   <run_dir>/scores/<problem>_<agent>.score
# Each .score file contains key=value lines.

SCORE_DIR=""

init_scores() {
  SCORE_DIR="$1/scores"
  mkdir -p "$SCORE_DIR"
}

# Record a score for agent+problem
record_score() {
  local problem="$1"
  local agent="$2"
  local passed="$3"        # "true" or "false"
  local elapsed="$4"       # seconds
  local file_count="$5"
  local total_lines="$6"

  local score_file="$SCORE_DIR/${problem}_${agent}.score"

  cat > "$score_file" <<EOF
problem=$problem
agent=$agent
passed=$passed
elapsed=$elapsed
file_count=$file_count
total_lines=$total_lines
EOF
}

# Read a score field
get_score() {
  local problem="$1"
  local agent="$2"
  local field="$3"

  local score_file="$SCORE_DIR/${problem}_${agent}.score"
  if [ ! -f "$score_file" ]; then
    echo "?"
    return
  fi
  grep "^${field}=" "$score_file" | head -1 | cut -d= -f2
}

# Compute summary stats for an agent across all problems.
# Sets: AGENT_PASS_COUNT, AGENT_TOTAL, AGENT_AVG_TIME, AGENT_STAR_RATING
compute_agent_summary() {
  local agent="$1"
  local problem_count="$2"

  AGENT_PASS_COUNT=0
  AGENT_TOTAL="$problem_count"
  local total_time=0

  local i=0
  while [ "$i" -lt "$problem_count" ]; do
    local pname
    pname=$(get_problem_name "$i")

    local passed elapsed
    passed=$(get_score "$pname" "$agent" "passed")
    elapsed=$(get_score "$pname" "$agent" "elapsed")

    if [ "$passed" = "true" ]; then
      AGENT_PASS_COUNT=$((AGENT_PASS_COUNT + 1))
    fi
    if [ "$elapsed" != "?" ]; then
      total_time=$((total_time + elapsed))
    fi

    i=$((i + 1))
  done

  if [ "$problem_count" -gt 0 ]; then
    AGENT_AVG_TIME=$((total_time / problem_count))
  else
    AGENT_AVG_TIME=0
  fi

  # Star rating based on pass rate
  if [ "$AGENT_TOTAL" -gt 0 ]; then
    local pct=$((AGENT_PASS_COUNT * 100 / AGENT_TOTAL))
    if [ "$pct" -ge 90 ]; then
      AGENT_STAR_RATING="★★★★★"
    elif [ "$pct" -ge 70 ]; then
      AGENT_STAR_RATING="★★★★☆"
    elif [ "$pct" -ge 50 ]; then
      AGENT_STAR_RATING="★★★☆☆"
    elif [ "$pct" -ge 30 ]; then
      AGENT_STAR_RATING="★★☆☆☆"
    else
      AGENT_STAR_RATING="★☆☆☆☆"
    fi
  else
    AGENT_STAR_RATING="-----"
  fi
}
