#!/usr/bin/env bash
# Taskfile parser — reads the plain-text task definition format.
# Compatible with bash 3.2+.
#
# After parse_taskfile(), these globals are set:
#   TASK_PROJECT       — project name
#   TASK_CONTEXT       — global context string (may be empty)
#   TASK_COUNT         — number of tasks
#   TASK_AGENT_<n>     — agent for task n (0-based, may be empty)
#   TASK_OUTPUT_<n>    — output dir for task n
#   TASK_PROMPT_<n>    — prompt for task n

parse_taskfile() {
  local file="$1"

  if [ ! -f "$file" ]; then
    echo "  ERROR: Taskfile not found: $file"
    exit 1
  fi

  TASK_PROJECT=""
  TASK_CONTEXT=""
  TASK_COUNT=0

  local in_task=false
  local cur_agent=""
  local cur_output=""
  local cur_prompt=""

  _save_current_task() {
    if [ -n "$cur_prompt" ] && [ -n "$cur_output" ]; then
      eval "TASK_AGENT_${TASK_COUNT}='${cur_agent}'"
      eval "TASK_OUTPUT_${TASK_COUNT}='${cur_output}'"
      eval "TASK_PROMPT_${TASK_COUNT}='$(echo "$cur_prompt" | sed "s/'/'\\''/g")'"
      TASK_COUNT=$((TASK_COUNT + 1))
    fi
    cur_agent=""
    cur_output=""
    cur_prompt=""
  }

  while IFS= read -r line || [ -n "$line" ]; do
    # Skip comments and empty lines before first task
    case "$line" in
      \#*) continue ;;
    esac

    # Strip leading/trailing whitespace
    local stripped
    stripped=$(echo "$line" | sed 's/^[[:space:]]*//' | sed 's/[[:space:]]*$//')
    [ -z "$stripped" ] && continue

    # Task separator
    if [ "$stripped" = "---" ]; then
      if [ "$in_task" = "true" ]; then
        _save_current_task
      fi
      in_task=true
      continue
    fi

    # Global fields (before first ---)
    if [ "$in_task" = "false" ]; then
      case "$stripped" in
        project:*)
          TASK_PROJECT=$(echo "$stripped" | sed 's/^project:[[:space:]]*//')
          ;;
        context:*)
          TASK_CONTEXT=$(echo "$stripped" | sed 's/^context:[[:space:]]*//')
          ;;
      esac
      continue
    fi

    # Task fields
    case "$stripped" in
      agent:*)
        cur_agent=$(echo "$stripped" | sed 's/^agent:[[:space:]]*//')
        ;;
      output:*)
        cur_output=$(echo "$stripped" | sed 's/^output:[[:space:]]*//')
        ;;
      task:*)
        cur_prompt=$(echo "$stripped" | sed 's/^task:[[:space:]]*//')
        ;;
    esac

  done < "$file"

  # Save the last task
  if [ "$in_task" = "true" ]; then
    _save_current_task
  fi

  # Validate
  if [ -z "$TASK_PROJECT" ]; then
    echo "  ERROR: Taskfile missing 'project:' field."
    exit 1
  fi
  if [ "$TASK_COUNT" -eq 0 ]; then
    echo "  ERROR: Taskfile has no tasks."
    exit 1
  fi
}

# Get a task field value by index
get_task_agent()  { eval echo "\$TASK_AGENT_${1}"; }
get_task_output() { eval echo "\$TASK_OUTPUT_${1}"; }
get_task_prompt() { eval echo "\$TASK_PROMPT_${1}"; }

# Build the full prompt with context injected
build_task_prompt() {
  local idx="$1"
  local prompt
  prompt=$(get_task_prompt "$idx")

  if [ -n "$TASK_CONTEXT" ]; then
    echo "${TASK_CONTEXT}

${prompt}"
  else
    echo "$prompt"
  fi
}

# Assign agents to tasks using round-robin for unspecified ones
assign_agents() {
  local available="$1"

  local avail_count=0
  for _ in $available; do avail_count=$((avail_count + 1)); done

  local rr_idx=0
  local i=0
  while [ "$i" -lt "$TASK_COUNT" ]; do
    local specified
    specified=$(get_task_agent "$i")

    if [ -n "$specified" ]; then
      # Check if specified agent is available
      local found=false
      for a in $available; do
        if [ "$a" = "$specified" ]; then
          found=true
          break
        fi
      done
      if [ "$found" = "false" ]; then
        # Fallback: use round-robin
        local fallback
        fallback=$(_nth_available "$available" "$rr_idx" "$avail_count")
        printf "  ⚠  Task #%d: %s unavailable, using %s\n" "$((i+1))" "$specified" "$fallback"
        eval "TASK_AGENT_${i}='${fallback}'"
        rr_idx=$(( (rr_idx + 1) % avail_count ))
      fi
    else
      # Auto-assign via round-robin
      local assigned
      assigned=$(_nth_available "$available" "$rr_idx" "$avail_count")
      eval "TASK_AGENT_${i}='${assigned}'"
      rr_idx=$(( (rr_idx + 1) % avail_count ))
    fi

    i=$((i + 1))
  done
}

_nth_available() {
  local list="$1"
  local idx="$2"
  local count="$3"
  local real_idx=$((idx % count))
  local j=0
  for item in $list; do
    if [ "$j" -eq "$real_idx" ]; then
      echo "$item"
      return
    fi
    j=$((j + 1))
  done
}
