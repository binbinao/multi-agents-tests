#!/usr/bin/env bash
# Agent definitions, availability checks, and command builders.
# Compatible with bash 3.2+ (no associative arrays).

KNOWN_AGENTS="claude codex gemini knot"

is_safe_bin_name() {
  case "$1" in
    ""|*[!A-Za-z0-9_./-]*) return 1 ;;
    *) return 0 ;;
  esac
}

agent_display_name() {
  case "$1" in
    claude) echo "Claude" ;;
    codex)  echo "Codex" ;;
    gemini) echo "Gemini" ;;
    knot)   echo "Knot" ;;
    *)      echo "$1" ;;
  esac
}

agent_check_cmd() {
  local bin=""
  case "$1" in
    claude) bin="${AGENT_CLAUDE_BIN:-claude-internal}" ;;
    codex)  bin="${AGENT_CODEX_BIN:-codex-internal}" ;;
    gemini) bin="${AGENT_GEMINI_BIN:-gemini-internal}" ;;
    knot)   bin="${AGENT_KNOT_BIN:-knot-cli}" ;;
    *) return 1 ;;
  esac
  if ! is_safe_bin_name "$bin"; then
    return 1
  fi
  echo "$bin"
}

agent_needs_git() {
  case "$1" in
    claude|codex) echo "true" ;;
    *)            echo "false" ;;
  esac
}

AVAILABLE_AGENTS=""
AGENT_VERSIONS=""

_set_agent_version() {
  AGENT_VERSIONS="${AGENT_VERSIONS}${1}=${2};"
}

get_agent_version() {
  echo "$AGENT_VERSIONS" | tr ';' '\n' | grep "^${1}=" | head -1 | cut -d= -f2
}

agent_check_one() {
  local agent="$1"
  local bin="$2"
  if [ -z "$bin" ]; then
    if ! bin=$(agent_check_cmd "$agent"); then
      return 1
    fi
  fi

  if ! command -v "$bin" >/dev/null 2>&1; then
    return 1
  fi

  local version_output
  version_output=$("$bin" --version 2>/dev/null | head -1)
  if [ -z "$version_output" ]; then
    return 1
  fi

  local version
  version=$(echo "$version_output" | grep -oE '[0-9]+\.[0-9]+[.0-9]*' | head -1)
  _set_agent_version "$agent" "${version:-unknown}"
  return 0
}

agents_detect() {
  local filter="$*"
  AVAILABLE_AGENTS=""

  echo ""
  echo "  Detecting agents..."

  for agent in $KNOWN_AGENTS; do
    # If filter is specified, skip agents not in the list
    if [ -n "$filter" ]; then
      local found=false
      for f in $filter; do
        if [ "$f" = "$agent" ]; then
          found=true
          break
        fi
      done
      if [ "$found" = "false" ]; then
        continue
      fi
    fi

    local name
    name=$(agent_display_name "$agent")
    local bin
    if ! bin=$(agent_check_cmd "$agent"); then
      printf "  \033[31m✘\033[0m %-10s invalid bin name in env\n" "$name"
      continue
    fi

    if agent_check_one "$agent" "$bin"; then
      if [ -z "$AVAILABLE_AGENTS" ]; then
        AVAILABLE_AGENTS="$agent"
      else
        AVAILABLE_AGENTS="$AVAILABLE_AGENTS $agent"
      fi
      local ver
      ver=$(get_agent_version "$agent")
      printf "  \033[32m✔\033[0m %-10s %s v%s\n" "$name" "$bin" "$ver"
    else
      printf "  \033[31m✘\033[0m %-10s not available\n" "$name"
    fi
  done

  echo ""

  local count=0
  for _ in $AVAILABLE_AGENTS; do count=$((count + 1)); done

  if [ "$count" -eq 0 ]; then
    echo "  ERROR: No agents available. Exiting."
    exit 1
  fi

  echo "  ${count} agent(s) ready."
}

agent_build_exec_cmd() {
  local agent="$1"
  local prompt="$2"
  local workdir="$3"
  local bin
  if ! bin=$(agent_check_cmd "$agent"); then
    return 1
  fi

  # Escape single quotes in prompt for safe embedding
  local escaped_prompt
  escaped_prompt=$(printf '%s' "$prompt" | sed "s/'/'\\\\''/g")

  case "$agent" in
    claude)
      echo "cd '$workdir' && $bin -p '${escaped_prompt}' --output-format text 2>&1 | tee output.log; echo \$? > exit_code"
      ;;
    codex)
      echo "cd '$workdir' && $bin exec --full-auto '${escaped_prompt}' 2>&1 | tee output.log; echo \$? > exit_code"
      ;;
    gemini)
      echo "cd '$workdir' && $bin -p '${escaped_prompt}' 2>&1 | tee output.log; echo \$? > exit_code"
      ;;
    knot)
      echo "cd '$workdir' && $bin -p '${escaped_prompt}' -w '$workdir' --output-format text 2>&1 | tee output.log; echo \$? > exit_code"
      ;;
  esac
}

agent_init_workdir() {
  local agent="$1"
  local workdir="$2"

  mkdir -p "$workdir"

  if [ "$(agent_needs_git "$agent")" = "true" ]; then
    (cd "$workdir" && git init -q && git commit --allow-empty -m "init" -q 2>/dev/null)
  fi
}
