# Shared by the Termux sync worker and the read-only status command.
: "${OBSIDIAN_DIR_PATH:?No Obsidian directory configured}"
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/obsidian-sync"
sync_lock="$HOME/sync-vaults.flock"

vault_repos() {
  local dir root
  for dir in "$OBSIDIAN_DIR_PATH"/*; do
    [[ -d "$dir" ]] || continue
    root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || continue
    [[ "$root" == "$(cd -P "$dir" && pwd)" ]] && printf '%s\0' "$dir"
  done
}

status_path() {
  local key
  key=$(printf '%s' "$1" | sha256sum) || return
  printf '%s/%s.status\n' "$state_dir" "${key%% *}"
}

read_status() {
  local path
  path=$(status_path "$1") || return
  last_attempt=0 last_success=0 last_fetch=0 result=unknown
  if [[ -r "$path" ]]; then
    read -r last_attempt last_success last_fetch result < "$path"
  fi
}

write_status() {
  local path temp
  path=$(status_path "$1") || return
  temp=$(mktemp "$state_dir/.status.XXXXXXXX") || return
  if ! printf '%s %s %s %s\n' "$last_attempt" "$last_success" "$last_fetch" "$result" > "$temp" ||
     ! mv -f -- "$temp" "$path"; then
    rm -f -- "$temp"
    return 1
  fi
}

encoded() {
  printf '%s' "$1" | base64 | tr -d '\n'
}
