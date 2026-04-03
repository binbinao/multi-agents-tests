#!/usr/bin/env bash
# Built-in pipeline templates.
# Compatible with bash 3.2+.
#
# Stage format: "type:agent" separated by spaces.
# The "execute" type has no agent (runs tests directly).

template_full() {
  # Default 4-stage pipeline: generate → review → test → execute
  local agents="$1"
  local first second
  first=$(_pick_agent "$agents" 1)
  second=$(_pick_agent "$agents" 2)

  echo "generate:${first} review:${second} test:${first} execute"
}

template_code_review() {
  local agents="$1"
  local first second
  first=$(_pick_agent "$agents" 1)
  second=$(_pick_agent "$agents" 2)

  echo "generate:${first} review:${second}"
}

template_tdd() {
  # Test-driven: write tests first, then implement, then run
  local agents="$1"
  local first second
  first=$(_pick_agent "$agents" 1)
  second=$(_pick_agent "$agents" 2)

  echo "test:${first} generate:${second} execute"
}

template_docs() {
  local agents="$1"
  local first second
  first=$(_pick_agent "$agents" 1)
  second=$(_pick_agent "$agents" 2)

  echo "generate:${first} review:${second} custom:${first}"
}

get_template() {
  local name="$1"
  local agents="$2"

  case "$name" in
    full)        template_full "$agents" ;;
    code-review) template_code_review "$agents" ;;
    tdd)         template_tdd "$agents" ;;
    docs)        template_docs "$agents" ;;
    *)
      echo "  ERROR: Unknown template '$name'. Available: full, code-review, tdd, docs" >&2
      exit 1
      ;;
  esac
}

# Pick the Nth available agent (1-indexed), wrapping around if needed
_pick_agent() {
  local agents="$1"
  local n="$2"

  local count=0
  for _ in $agents; do count=$((count + 1)); done

  # Wrap around using modulo
  local idx=$(( (n - 1) % count ))
  local i=0
  for a in $agents; do
    if [ "$i" = "$idx" ]; then
      echo "$a"
      return
    fi
    i=$((i + 1))
  done
}

# Parse a stage spec string into type and agent
# Input: "generate:codex" → sets STAGE_TYPE=generate, STAGE_AGENT=codex
# Input: "execute" → sets STAGE_TYPE=execute, STAGE_AGENT=""
parse_stage_spec() {
  local spec="$1"
  STAGE_TYPE="${spec%%:*}"
  if echo "$spec" | grep -q ':'; then
    STAGE_AGENT="${spec#*:}"
  else
    STAGE_AGENT=""
  fi
}

# Parse user --stages string (comma-separated) into space-separated
parse_stages_arg() {
  echo "$1" | tr ',' ' '
}
