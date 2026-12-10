#!/data/data/com.termux/files/usr/bin/bash

termux_rc="${PREFIX:-/data/data/com.termux/files/usr}/etc/bash.bashrc"
[[ ! -r "$termux_rc" ]] || source "$termux_rc"

if [[ "$#" == 1 && "$1" == --mods-status ]]; then
  source "$HOME/status-storage.sh" || exit 1
  export GIT_OPTIONAL_LOCKS=0
  printf 'mods-vault-status-v1\n'
  shown=0
  while IFS= read -r -d '' dir; do
    if (( shown >= 32 )); then
      printf 'truncated\n'
      break
    fi
    ((shown += 1))
    read_status "$dir" || exit 1
    if [[ "$result" == running ]]; then
      if [[ ! -r "$sync_lock" ]] || flock -sn "$sync_lock" true; then
        result=interrupted
      fi
    fi
    pending=-1 ahead=-1 behind=-1
    if changes=$(git -C "$dir" status --porcelain --untracked-files=normal 2>/dev/null); then
      pending=0
      [[ -z "$changes" ]] || pending=$(printf '%s\n' "$changes" | wc -l)
    fi
    if distance=$(git -C "$dir" rev-list --left-right --count 'HEAD...@{upstream}' 2>/dev/null); then
      read -r ahead behind <<< "$distance"
    fi
    printf 'vault\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s' \
      "$(encoded "${dir##*/}")" "$last_attempt" "$last_success" "$last_fetch" "$result" "$pending" "$ahead" "$behind"
    conflicts=0
    while IFS= read -r -d '' path; do
      if (( conflicts >= 8 )); then
        printf '\t-'
        break
      fi
      ((conflicts += 1))
      if (( ${#path} > 240 )); then
        path="${path:0:237}..."
      fi
      printf '\t%s' "$(encoded "$path")"
    done < <(git -C "$dir" diff --name-only --diff-filter=U -z 2>/dev/null)
    printf '\n'
  done < <(vault_repos)
  exit 0
fi

if (( $# != 0 )); then
  echo "Usage: vaults-status.sh [--mods-status]" >&2
  exit 2
fi

for dir in "$OBSIDIAN_DIR_PATH"/*; do
  if [[ -d "$dir" ]]; then
    (cd "$dir" && printf '\n\033[0;34m%s\033[0m\n' "${dir##*/}" && git fetch && git status)
  fi
done

printf '\nPress enter to finish…\n'
read -r unused
