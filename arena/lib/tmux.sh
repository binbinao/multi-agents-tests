#!/usr/bin/env bash
# tmux session creation and pane layout management.
# Compatible with bash 3.2+.

ARENA_TMUX_SESSION=""

tmux_create_session() {
  local session_name="$1"
  local num_agents="$2"
  local layout="${3:-grid}"

  ARENA_TMUX_SESSION="$session_name"

  # Kill existing session with the same name
  tmux kill-session -t "$session_name" 2>/dev/null || true

  # Create session with first pane
  tmux new-session -d -s "$session_name" -x 200 -y 50

  # Create additional panes
  local i=1
  while [ "$i" -lt "$num_agents" ]; do
    case "$layout" in
      grid)
        _tmux_split_grid "$session_name" "$i" "$num_agents"
        ;;
      horizontal)
        tmux split-window -h -t "${session_name}"
        ;;
      vertical)
        tmux split-window -v -t "${session_name}"
        ;;
    esac
    i=$((i + 1))
  done

  # Apply even layout
  case "$layout" in
    grid)
      tmux select-layout -t "$session_name" tiled
      ;;
    horizontal)
      tmux select-layout -t "$session_name" even-horizontal
      ;;
    vertical)
      tmux select-layout -t "$session_name" even-vertical
      ;;
  esac
}

_tmux_split_grid() {
  local session="$1"
  local idx="$2"
  local total="$3"

  if [ "$total" -le 2 ]; then
    tmux split-window -h -t "${session}"
  elif [ "$total" -le 4 ]; then
    case "$idx" in
      1) tmux split-window -h -t "${session}:0.0" ;;
      2) tmux split-window -v -t "${session}:0.0" ;;
      3) tmux split-window -v -t "${session}:0.1" ;;
    esac
  else
    tmux split-window -v -t "${session}"
  fi
}

tmux_send_command() {
  local session="$1"
  local pane_idx="$2"
  local cmd="$3"

  tmux send-keys -t "${session}:0.${pane_idx}" "$cmd" Enter
}

tmux_set_pane_title() {
  local session="$1"
  local pane_idx="$2"
  local title="$3"

  tmux select-pane -t "${session}:0.${pane_idx}" -T "$title" 2>/dev/null || true
  tmux send-keys -t "${session}:0.${pane_idx}" \
    "printf '\\n\\033[1;36m=== %s ===\\033[0m\\n\\n' '$title'" Enter
}

tmux_set_pane_border_format() {
  local session="$1"
  tmux set-option -t "$session" pane-border-format \
    " #{pane_index}: #{pane_title} " 2>/dev/null || true
  tmux set-option -t "$session" pane-border-status top 2>/dev/null || true
}

tmux_wait_for_panes() {
  local session="$1"
  local timeout="$2"
  # $3 = space-separated agents list
  # $4 = space-separated workdirs list
  local agents_str="$3"
  local workdirs_str="$4"

  # Convert to indexed arrays
  local agents_arr=()
  local workdirs_arr=()
  for a in $agents_str; do agents_arr[${#agents_arr[@]}]="$a"; done
  for w in $workdirs_str; do workdirs_arr[${#workdirs_arr[@]}]="$w"; done

  local num_agents=${#agents_arr[@]}
  local start_time=$SECONDS
  local done_list=""

  echo ""
  echo "  Waiting for agents to finish (timeout: ${timeout}s)..."

  while true; do
    local elapsed=$(( SECONDS - start_time ))
    local all_done=true

    local i=0
    while [ "$i" -lt "$num_agents" ]; do
      local agent="${agents_arr[$i]}"
      local workdir="${workdirs_arr[$i]}"

      # Check if already marked done
      if echo "$done_list" | grep -q "$agent"; then
        i=$((i + 1))
        continue
      fi

      if [ -f "$workdir/exit_code" ]; then
        local exit_code
        exit_code=$(cat "$workdir/exit_code" 2>/dev/null)
        local agent_time="?"
        if [ -f "$workdir/.start_time" ] && [ -f "$workdir/.end_time" ]; then
          local st et
          st=$(cat "$workdir/.start_time")
          et=$(cat "$workdir/.end_time")
          agent_time=$(( et - st ))
        fi
        done_list="${done_list} ${agent}"
        local name
        name=$(agent_display_name "$agent")
        printf "  \033[32m✔\033[0m %-10s finished (%ss) exit_code=%s\n" "$name" "$agent_time" "$exit_code"
      else
        all_done=false
      fi

      i=$((i + 1))
    done

    if [ "$all_done" = "true" ]; then
      echo "  All agents finished."
      return 0
    fi

    if [ "$elapsed" -ge "$timeout" ]; then
      echo ""
      echo "  Timeout reached (${timeout}s). Killing remaining agents..."
      i=0
      while [ "$i" -lt "$num_agents" ]; do
        local agent="${agents_arr[$i]}"
        local workdir="${workdirs_arr[$i]}"
        if ! echo "$done_list" | grep -q "$agent"; then
          echo "TIMEOUT" > "$workdir/exit_code"
          tmux send-keys -t "${session}:0.${i}" C-c 2>/dev/null || true
          local name
          name=$(agent_display_name "$agent")
          printf "  \033[33m⏱\033[0m %-10s timed out\n" "$name"
        fi
        i=$((i + 1))
      done
      return 1
    fi

    sleep 3
  done
}
