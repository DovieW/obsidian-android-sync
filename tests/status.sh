#!/usr/bin/env bash
set -euo pipefail

source_root=$(cd "$(dirname "$0")/.." && pwd)
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
export HOME="$fixture/home" XDG_STATE_HOME="$fixture/state" PREFIX="$fixture"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export OBSIDIAN_DIR_PATH="$fixture/vaults"
mkdir -p "$HOME" "$OBSIDIAN_DIR_PATH"
cp "$source_root"/{status-storage.sh,log_helper.sh,sync-vaults.sh,vaults-status.sh} "$HOME/"
{
  printf '#!/usr/bin/env bash\n'
  tail -n +2 "$source_root/git-sync"
} > "$HOME/git-sync"
chmod +x "$HOME/git-sync"

remote="$fixture/remote.git"
vault="$OBSIDIAN_DIR_PATH/Test Vault"
other="$fixture/other"
git init -q --bare -b main "$remote"
git clone -q "$remote" "$vault"
git -C "$vault" config user.name Fixture
git -C "$vault" config user.email fixture@example.test
git -C "$vault" config branch.main.sync true
printf 'Original\n' > "$vault/Note.md"
git -C "$vault" add Note.md
git -C "$vault" commit -qm Seed
git -C "$vault" push -qu origin main

status() { bash "$HOME/vaults-status.sh" --mods-status; }
field() { status | awk -F '\t' -v index_of="$1" '$1=="vault" {print $index_of}'; }
[[ "$(field 6)" == unknown && "$(field 4)" == 0 ]]
before_fetch=$(stat -c %Y "$vault/.git/FETCH_HEAD" 2>/dev/null || echo missing)
status >/dev/null
[[ "$(stat -c %Y "$vault/.git/FETCH_HEAD" 2>/dev/null || echo missing)" == "$before_fetch" ]]

git clone -q "$remote" "$other"
git -C "$other" config user.name Fixture
git -C "$other" config user.email fixture@example.test
printf 'Remote change\n' > "$other/Remote.md"
git -C "$other" add Remote.md
git -C "$other" commit -qm Remote
git -C "$other" push -q
printf 'Local change\n' > "$vault/Local.md"
git -C "$vault" add Local.md
git -C "$vault" commit -qm Local

printf '#!/usr/bin/env bash\nexit 1\n' > "$remote/hooks/pre-receive"
chmod +x "$remote/hooks/pre-receive"
if bash "$HOME/sync-vaults.sh" --skip-pause > "$fixture/stdout" 2>&1; then
  echo "A rejected push after rebase was reported as success." >&2
  exit 1
fi
[[ "$(field 6)" == failed:3 && "$(field 4)" == 0 && "$(field 5)" -gt 0 ]]

rm "$remote/hooks/pre-receive"
bash "$HOME/sync-vaults.sh" 'Test Vault' > "$fixture/stdout" 2>&1
[[ "$(field 6)" == ok && "$(field 4)" -gt 0 && "$(field 8)" == 0 ]]
before_fetch=$(stat -c %Y "$vault/.git/FETCH_HEAD")
printf 'Pending\n' > "$vault/Pending.md"
[[ "$(field 7)" == 1 && "$(stat -c %Y "$vault/.git/FETCH_HEAD")" == "$before_fetch" ]]
previous_success=$(field 4)
git -C "$vault" remote set-url origin "$fixture/unavailable"
if bash "$HOME/sync-vaults.sh" --skip-pause > "$fixture/stdout" 2>&1; then
  echo "An unavailable remote was reported as success." >&2
  exit 1
fi
[[ "$(field 6)" == failed:3 && "$(field 4)" == "$previous_success" ]]

printf 'Sync status fixtures passed.\n'
