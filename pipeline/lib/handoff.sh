#!/usr/bin/env bash
# Upstream-to-downstream artifact handoff and code extraction from stdout.
# Compatible with bash 3.2+.

METADATA_PATTERN='.git/*|__pycache__/*|*.pyc|output.log|exit_code|.start_time|.end_time|.result.json|.wrapper.sh|.pid'

# ── Extract code blocks from stdout ───────────────────
# Parses markdown-style ```lang ... ``` fenced code blocks from output.log
# and saves each to a file with an auto-detected filename.

extract_code_from_stdout() {
  local workdir="$1"
  local output_file="$workdir/output.log"

  [ ! -f "$output_file" ] && return 0

  # Check if there are already generated source files
  local has_source_files=false
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    local rel="${f#$workdir/}"
    case "$rel" in
      .git/*|__pycache__/*|*.pyc|output.log|exit_code|.start_time|.end_time|.result.json|.wrapper.sh|.pid)
        continue ;;
    esac
    has_source_files=true
    break
  done <<EOF
$(find "$workdir" -type f 2>/dev/null)
EOF

  # If agent already created files, skip extraction
  if [ "$has_source_files" = "true" ]; then
    return 0
  fi

  echo "    Extracting code blocks from stdout..."

  local in_code_block=false
  local lang=""
  local block_content=""
  local block_count=0

  while IFS= read -r line; do
    if [ "$in_code_block" = "false" ]; then
      # Detect opening ```lang
      case "$line" in
        '```'*)
          in_code_block=true
          lang=$(echo "$line" | sed 's/^```//' | tr -d '[:space:]')
          block_content=""
          ;;
      esac
    else
      # Detect closing ```
      case "$line" in
        '```')
          in_code_block=false
          block_count=$((block_count + 1))

          if [ -n "$block_content" ]; then
            local filename
            filename=$(_infer_filename "$lang" "$block_content" "$block_count")
            printf '%s\n' "$block_content" > "$workdir/$filename"
            echo "    Extracted: $filename ($lang)"
          fi
          ;;
        *)
          if [ -z "$block_content" ]; then
            block_content="$line"
          else
            block_content="$block_content
$line"
          fi
          ;;
      esac
    fi
  done < "$output_file"
}

_infer_filename() {
  local lang="$1"
  local content="$2"
  local idx="$3"

  # Try to find filename hints in content (e.g. "# filename: xxx.py")
  local hint
  hint=$(echo "$content" | grep -iE '(filename|file name|save.*to|# .*\.py|# .*\.js|# .*\.go)' | head -1 \
    | grep -oE '[a-zA-Z0-9_-]+\.[a-z]+' | head -1)

  if [ -n "$hint" ]; then
    echo "$hint"
    return
  fi

  # Try to detect class/function names for smarter naming
  local detected_name=""
  case "$lang" in
    python|py)
      detected_name=$(echo "$content" | grep -oE '^(class|def) [a-zA-Z_]+' | head -1 | awk '{print $2}' | tr '[:upper:]' '[:lower:]')
      ;;
    javascript|js|typescript|ts)
      detected_name=$(echo "$content" | grep -oE '(class|function) [a-zA-Z_]+' | head -1 | awk '{print $2}' | tr '[:upper:]' '[:lower:]')
      ;;
  esac

  local ext
  case "$lang" in
    python|py)   ext="py" ;;
    javascript|js) ext="js" ;;
    typescript|ts) ext="ts" ;;
    go|golang)   ext="go" ;;
    rust|rs)     ext="rs" ;;
    java)        ext="java" ;;
    bash|sh|shell) ext="sh" ;;
    ruby|rb)     ext="rb" ;;
    "")          ext="txt" ;;
    *)           ext="$lang" ;;
  esac

  if [ -n "$detected_name" ]; then
    echo "${detected_name}.${ext}"
  else
    if [ "$idx" = "1" ]; then
      echo "main.${ext}"
    else
      echo "code_${idx}.${ext}"
    fi
  fi
}

# ── Copy source files from upstream to downstream ─────

handoff_files() {
  local src_workdir="$1"
  local dst_workdir="$2"

  mkdir -p "$dst_workdir"

  local copied=0
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    local rel="${f#$src_workdir/}"
    case "$rel" in
      .git/*|__pycache__/*|*.pyc|output.log|exit_code|.start_time|.end_time|.result.json|.wrapper.sh|.pid)
        continue ;;
    esac
    local dst_path="$dst_workdir/$rel"
    local dst_dir
    dst_dir=$(dirname "$dst_path")
    mkdir -p "$dst_dir"
    cp "$f" "$dst_path"
    copied=$((copied + 1))
  done <<EOF
$(find "$src_workdir" -type f 2>/dev/null)
EOF

  if [ "$copied" -gt 0 ]; then
    echo "    Handed off $copied file(s) to next stage."
  fi
}

# ── Read upstream code as a string ────────────────────
# Concatenates all source files from a workdir into one string.

read_upstream_code() {
  local workdir="$1"
  local result=""

  while IFS= read -r f; do
    [ -z "$f" ] && continue
    local rel="${f#$workdir/}"
    case "$rel" in
      .git/*|__pycache__/*|*.pyc|output.log|exit_code|.start_time|.end_time|.result.json|.wrapper.sh|.pid)
        continue ;;
    esac
    if [ -n "$result" ]; then
      result="$result

--- $rel ---
$(cat "$f")"
    else
      result="--- $rel ---
$(cat "$f")"
    fi
  done <<EOF
$(find "$workdir" -type f 2>/dev/null | sort)
EOF

  # Fallback: if no files, use stdout
  if [ -z "$result" ] && [ -f "$workdir/output.log" ]; then
    result=$(cat "$workdir/output.log")
  fi

  echo "$result"
}
