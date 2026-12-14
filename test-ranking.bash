#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")"
export PATH="$PWD:$PATH"
source ./fastjump.bash
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
_FJ_CACHE=$work/cache
_FJ_DB=$work/db
root=$work/projects
mkdir -p "$root"/{one,two}/src "$root/one/new folder" "$root/one/current" "$root/one-more/src" "$work/other"
cd "$root/one/current"
now=$(date +%s)
visit() { printf '%s\t%s\t%s\n' "$1" "$2" "$((now - $3))" >> "$_FJ_DB"; }
visit "$root/one/src" 2 100
visit "$root/two/src" 4 100
visit "$root/one-more/src" 4 100
visit "$work/other" 50 0
visit "$root/gone" 99 0
printf '%s\n' "$root/one/src" "$root/one/new folder" "$root/gone" "$work/other" > "$_FJ_CACHE"
_fj_list "$root" > "$work/list"
[[ $(wc -l < "$work/list") == 4 ]]
[[ $(tail -1 "$work/list") == "$root/one/new folder" ]]
_fj_add "$root/one/src"
grep -Fq "$root/one/src"$'\t3\t' "$_FJ_DB"
echo 'Scope, stale history, deduplication, spaces and visit counts passed'
first() { _fj_list "$root" | fzf "${_FJ_MATCH[@]}" --filter="$1" | head -1; }
[[ $(first src) == "$root/one/src" ]]
cd "$root"
[[ $(first src) == "$root/two/src" || $(first src) == "$root/one-more/src" ]]
mkdir -p "$root"/{old,fresh}/lib
visit "$root/old/lib" 20 3456000
visit "$root/fresh/lib" 1 172800
[[ $(first lib) == "$root/fresh/lib" ]]
cd "$root/one/current"
visit "$PWD" 99 0
printf '%s\n' "$PWD" >> "$_FJ_CACHE"
_fj_list "$root" > "$work/list"
if grep -Fxq "$PWD" "$work/list"; then exit 1; fi
echo 'Context, age weighting and current directory exclusion passed'
if command -v flock >/dev/null; then
  for ((i=0; i<12; i++)); do _fj_add "$root/two/src" & done
  wait
  grep -Fq "$root/two/src"$'\t16\t' "$_FJ_DB"
  echo 'Concurrent history updates passed'
fi

HOME=$root
# The old problem is popular. The new one has never appeared in the cache.
mkdir -p "$root/old/crypto/echo" "$root/live/crypto/echo" "$root/live/pwn/task"
touch -d '60 days ago' "$root/old/crypto/echo"
visit "$root/old/crypto/echo" 60 2592000
cd "$root"
[[ $(first echo) == "$root/live/crypto/echo" ]]
_fj_add "$root/old/crypto/echo"
cd "$root/live/pwn/task"
[[ $(first echo) == "$root/live/crypto/echo" ]]
printf '%s\n' "$root/live/crypto/echo" >> "$_FJ_CACHE"
_fj_list "$root" > "$work/list"
[[ $(grep -Fxc "$root/live/crypto/echo" "$work/list") == 1 ]]
echo 'Uncached challenge, local event priority and deduplication passed'

XDG_CONFIG_HOME=$work/config
mkdir -p "$XDG_CONFIG_HOME/fastjump" "$root/Android/Sdk/tools" "$root/Android/Sdk-demo" \
  "$root/live/Android/Sdk" "$root/live/.gradle/caches" "$root/live/dist/lib" "$root/Tools [old]/bin"
mkdir -p "$root"/{go/pkg/mod/foo,.codex/sessions/logs,project/app/build/tmp,server/target/debug,custom-venv/lib,live/build,live/target}
touch "$root/project/app/build.gradle.kts" "$root/server/Cargo.toml" "$root/custom-venv/pyvenv.cfg"
printf '%s\n' 'Tools [old]' > "$XDG_CONFIG_HOME/fastjump/exclude"
visit "$root/Android/Sdk/tools" 99 0
printf '%s\n' "$root/Android/Sdk/tools" "$root/live/.gradle/caches" >> "$_FJ_CACHE"
check_filtered() {
  if grep -F -e "$root/Android/Sdk/" -e "$root/live/.gradle" -e "$root/Tools [old]" "$1"; then return 1; fi
  for path in go/pkg/mod .codex/sessions project/app/build server/target custom-venv; do
    if grep -Fq "$root/$path" "$1"; then return 1; fi
  done
  grep -Fxq "$root/live/build" "$1"
  grep -Fxq "$root/live/target" "$1"
  grep -Fxq "$root/live/Android/Sdk" "$1"
  grep -Fxq "$root/Android/Sdk-demo" "$1"
  grep -Fxq "$root/live/dist/lib" "$1"
}
_fj_list "$root" > "$work/list"
check_filtered "$work/list"
_fj_scan
check_filtered "$_FJ_CACHE"
echo 'Exclusions across history, live results and cache passed'

mkdir "$root/new since scan"
_fj_list "$root" cached > "$work/initial"
if grep -Fxq "$root/new since scan" "$work/initial"; then exit 1; fi
grep -Fxq "$root/live/dist/lib" "$work/initial"
_fj_list "$root" > "$work/updated"
grep -Fxq "$root/new since scan" "$work/updated"
_fj_refresh
if grep -Fxq "$root/new since scan" "$_FJ_CACHE"; then exit 1; fi
touch -d '2 minutes ago' "$_FJ_CACHE"
_fj_refresh
grep -Fxq "$root/new since scan" "$_FJ_CACHE"
echo 'Cached startup, live discovery and refresh throttling passed'

matches=$(printf '%s\n' '/one/note' '/OneNote/archive' '/my files/OneNote' '/work/one-note' |
  fzf "${_FJ_MATCH[@]}" --filter=onenote)
[[ $matches == $'/my files/OneNote\n/work/one-note' ]]
echo 'Folder-only fuzzy matching and full path selection passed'
