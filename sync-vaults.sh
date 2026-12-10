#!/data/data/com.termux/files/usr/bin/bash

termux_rc="${PREFIX:-/data/data/com.termux/files/usr}/etc/bash.bashrc"
[[ ! -r "$termux_rc" ]] || source "$termux_rc"
source "$HOME/status-storage.sh" || exit 1
source "$HOME/log_helper.sh" || exit 1

umask 077
mkdir -p "$state_dir" || exit 1
exec 9>"$sync_lock" || exit 1
if ! flock -x 9; then
  echo "Could not acquire the Obsidian sync lock." >&2
  exit 1
fi

case "$#" in
  0|1) ;;
  *) echo "Usage: sync-vaults.sh [--skip-pause | vault-name]" >&2; exit 2 ;;
esac

repos=()
while IFS= read -r -d '' repo; do
  if [[ -z "$1" || "$1" == --skip-pause || "${repo##*/}" == "$1" ]]; then
    repos+=("$repo")
  fi
done < <(vault_repos)

if (( ${#repos[@]} == 0 )); then
  echo "No matching Obsidian Git vaults found." >&2
  exit 1
fi

log_file="$HOME/sync.log"
setup_logging "$log_file"
temp_dir=$(mktemp -d "$state_dir/run.XXXXXXXX") || exit 1
trap 'rm -rf -- "$temp_dir"' EXIT

sync_one() (
  cd -- "$1" || exit 1
  read_status "$1" || exit 1
  last_attempt=$(date +%s)
  result=running
  write_status "$1" || exit 1
  printf '\n\033[0;34m%s\033[0m\n' "${1##*/}"
  MODS_FETCH_MARKER="$2.fetch" "$HOME/git-sync" -ns
  code=$?
  if [[ -s "$2.fetch" ]]; then
    read -r last_fetch < "$2.fetch"
  fi
  if (( code == 0 )); then
    last_success=$(date +%s)
    result=ok
  else
    result="failed:$code"
  fi
  write_status "$1" || exit 1
  exit "$code"
)

pids=()
for repo in "${repos[@]}"; do
  worker="$temp_dir/${#pids[@]}"
  sync_one "$repo" "$worker" > "$worker.log" 2>&1 &
  pids+=("$!")
done
trap 'for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null; done; wait; exit 130' INT TERM

failed=0
for index in "${!pids[@]}"; do
  worker="$temp_dir/$index"
  if ! wait "${pids[$index]}"; then
    failed=1
    [[ -z "$NOTIFICATION_PATH" ]] || cat "$worker.log" >> "$NOTIFICATION_PATH"
  fi
  cat "$worker.log"
done
log_cleanup "$log_file"
flock -u 9

if [[ -z "$1" && -t 0 ]]; then
  printf '\nPress enter to finish…\n'
  read -r unused
fi
exit "$failed"
