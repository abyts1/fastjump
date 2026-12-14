# fastjump + fzf shell integration. Source from ~/.bashrc (adjust the path to your clone):
#   [ -f ~/tools/fastjump/fastjump.bash ] && . ~/tools/fastjump/fastjump.bash
command -v fzf >/dev/null || return 0

_FJ_TIEBREAK=index
_FJ_TRACK=()
_fj_help=$(fzf --help)
if [[ $_fj_help == *pathname* ]]; then _FJ_TIEBREAK=pathname,index; fi
if [[ $_fj_help == *--id-nth* ]]; then _FJ_TRACK=(--track --id-nth=1..); fi
unset _fj_help
eval "$(fzf --bash)"   # Ctrl-T, Ctrl-R, Alt-C, and ** completion

# Folder names skipped by the find fallback. Keep in sync with PRUNE in fastjump-scan.c.
_FZF_PRUNE='\( -name .git -o -name node_modules -o -name .cache -o -name .wine -o -name __pycache__ -o -name .npm -o -name .cargo -o -name .rustup -o -name .local -o -name venv -o -name .venv \) -prune'
_FJ_CACHE=~/.cache/fastjump_dirs

export FZF_DEFAULT_OPTS='--height 40% --layout=reverse --border'
export FZF_CTRL_T_COMMAND="find . $_FZF_PRUNE -o -type f -print 2>/dev/null | sed 's|^\./||'"
export FZF_CTRL_T_OPTS="--preview 'head -100 {}'"
export FZF_ALT_C_OPTS="--preview 'ls -A --color=always {} | head -50'"

# Apply the same rules to old history, live results and cached paths.
_fj_filter() {
  LC_ALL=C FJ_EXCLUDE="${XDG_CONFIG_HOME:-$HOME/.config}/fastjump/exclude" awk '
    function exclude(rule) {
      excluded[rule] = 1
      sub(/\/.*/, "", rule)
      top[rule] = 1
    }
    function marker(file,    line) {
      if (!(file in checked)) {
        checked[file] = ((getline line < file) >= 0)
        close(file)
      }
      return checked[file]
    }
    BEGIN {
      home = ENVIRON["HOME"] "/"
      defaults = "Android/Sdk go/pkg/mod .nuget/packages .bun/install .dotnet/packs .dotnet/sdk"
      defaults = defaults " .codex/.tmp .codex/plugins/cache .codex/sessions .claude/plugins .claude/projects"
      defaults = defaults " .omo/agent .omo/memory .gemini/antigravity-cli/brain"
      count = split(defaults, rules, " ")
      for (i = 1; i <= count; i++) exclude(rules[i])
      while ((getline rule < ENVIRON["FJ_EXCLUDE"]) > 0) {
        if (rule == "" || rule ~ /^#/) continue
        sub(/\/+$/, "", rule)
        exclude(rule)
      }
    }
    /\/(build|target|[^/]*venv)(\/|$)/ {
      n = split($0, parts, "/")
      base = ""
      for (i = 2; i <= n; i++) {
        if (parts[i] == "build" && (marker(base "/build.gradle") || marker(base "/build.gradle.kts"))) next
        if (parts[i] == "target" && marker(base "/Cargo.toml")) next
        base = base "/" parts[i]
        if (parts[i] ~ /venv$/ && marker(base "/pyvenv.cfg")) next
      }
    }
    /\/(\.gradle|\.android-sdk|\.pytest_cache|\.mypy_cache|\.ruff_cache|\.tox|\.nox|\.pnpm-store|\.next)(\/|$)/ { next }
    /\/(\.omc|\.omx)\/state(\/|$)/ { next }
    {
      if (index($0, home) == 1) {
        path = substr($0, length(home)+1)
        first = path
        sub(/\/.*/, "", first)
        if (first in top) {
          while (!(path in excluded) && sub(/\/[^/]+$/, "", path)) {}
          if (path in excluded) next
        }
      }
      print
    }'
}

# Rebuild the directory cache atomically. Uses fastjump-scan (parallel, ~4x faster than find)
# when installed, otherwise find. The list is sorted shortest-path-first so
# that fzf's --tiebreak=index prefers shallower directories among equal matches.
_fj_scan() {
  local tmp="$_FJ_CACHE.tmp.$BASHPID"
  mkdir -p "${_FJ_CACHE%/*}"
  {
    if command -v fastjump-scan >/dev/null; then
      fastjump-scan "$HOME"
    else
      eval "find \"$HOME\" -mindepth 1 $_FZF_PRUNE -o -type d -print"
    fi
  } 2>/dev/null | _fj_filter | LC_ALL=C awk '{ print length($0) "\t" $0 }' | LC_ALL=C sort -n -k1,1 | cut -f2- > "$tmp"
  mv -f "$tmp" "$_FJ_CACHE"
}

# Avoid rebuilding the full index on every jump in a burst.
_fj_refresh() {
  local modified
  modified=$(stat -c %Y "$_FJ_CACHE" 2>/dev/null) || modified=0
  if (( $(date +%s) - modified >= 60 )); then _fj_scan; fi
}

# Alt-C: dirs under $PWD from the cache; live find outside $HOME, inside a
# pruned dir, or when the cache is missing.
_fzf_altc_list() {
  local p="$PWD/" out=""
  if [ -s "$_FJ_CACHE" ] && [[ "$p" == "$HOME"/* ]]; then
    out=$(awk -v p="$p" 'index($0,p)==1' "$_FJ_CACHE" | _fj_filter | awk -v p="$p" '{print substr($0,length(p)+1)}')
  fi
  if [ -n "$out" ]; then printf '%s\n' "$out"; ( _fj_refresh & ) >/dev/null 2>&1
  else eval 'find "$PWD" -mindepth 1 '"$_FZF_PRUNE"' -o -type d -print' 2>/dev/null |
    _fj_filter | awk -v p="$p" '{print substr($0,length(p)+1)}'; fi
}
export _FZF_PRUNE _FJ_CACHE; export -f _fzf_altc_list _fj_scan _fj_filter _fj_refresh
export FZF_ALT_C_COMMAND='_fzf_altc_list'

# --- frecency ---------------------------------------------------------------
# Every directory you pick with fastjump is recorded as "path<TAB>count<TAB>last-epoch".
_FJ_DB=${XDG_DATA_HOME:-$HOME/.local/share}/fastjump/db

# Record a visit. When the counts add up to more than 10000, every count is
# scaled by 0.9 and entries that drop below 1 are forgotten, so old habits fade.
_fj_add() (
  local tmp="$_FJ_DB.tmp.$BASHPID"
  mkdir -p "${_FJ_DB%/*}"
  # Serialize read-modify-write across shells when flock is available.
  if command -v flock >/dev/null; then
    exec 9>"$_FJ_DB.lock" && flock 9 || return 1
  fi
  [ -f "$_FJ_DB" ] || : > "$_FJ_DB"
  awk -F'\t' -v OFS='\t' -v p="$1" -v now="$(date +%s)" '
    $1 == p { hit = NR }
    { path[NR] = $1; cnt[NR] = $2; last[NR] = $3; sum += $2 }
    END {
      f = sum + 1 > 10000 ? 0.9 : 1   # age the old counts first, then add this visit
      for (i = 1; i <= NR; i++) {
        c = cnt[i] * f
        if (i == hit) { c += 1; last[i] = now }
        if (c >= 1) print path[i], c, last[i]
      }
      if (!hit) print p, 1, now
    }' "$_FJ_DB" 2>/dev/null > "$tmp" && mv -f "$tmp" "$_FJ_DB"
)

# Include recent filesystem activity even before the next cache refresh.
_fj_recent() {
  local root=$1 since=$2
  if command -v fastjump-scan >/dev/null; then
    fastjump-scan "$root" --since "$since"
  else
    eval 'find "$root" -mindepth 1 '"$_FZF_PRUNE"' -o -type d -newermt "@$since" -printf "%T@\t%p\n"' 2>/dev/null
  fi
}

_fj_list() {
  local root="${1%/}/" now d count last
  printf -v now '%(%s)T' -1
  {
    if [ -s "$_FJ_DB" ]; then
      while IFS=$'\t' read -r d count last; do
        [[ $d == "$root"* ]] || continue
        if [[ ! -d $d ]]; then count=0; fi
        printf '%s\t%s\t%s\n' "$d" "$count" "$last"
      done < "$_FJ_DB"
    fi
    # Never expand the home scan to / or an unrelated filesystem.
    if [[ ${2:-live} == live && "$root" == "$HOME/"* ]]; then
      _fj_recent "$1" "$((now - 604800))"
    fi
  } | LC_ALL=C FJ_ROOT="$root" FJ_FROM="$PWD" awk -F'\t' -v now="$now" '
    BEGIN {
      r = ENVIRON["FJ_ROOT"]; here = ENVIRON["FJ_FROM"]
      if (index(here, r) == 1) n = split(substr(here, length(r)+1), src, "/")
    }
    NF == 3 {
      if ($2 == 0) { missing[$1] = 1; next }
      hours = (now > $3 ? now - $3 : 0) / 3600
      score[$1] = sqrt($2 > 25 ? 25 : $2) / (1 + hours / 96) * (1 + 2 / (1 + hours))
    }
    NF == 2 && index($2, r) == 1 {
      hours = (now > $1 ? now - $1 : 0) / 3600
      # Limit churn from hidden state and deeply nested package trees.
      depth = split(substr($2, length(r)+1), parts, "/")
      boost = ($2 ~ /\/\./ ? 0.02 : 0.9)
      if (depth > 6) boost /= (depth - 5)^2
      score[$2] += boost / (1 + hours / 24)
    }
    END {
      for (path in missing) if (!(path in score)) printf "-1\t0\t0\t%s\n", path
      for (path in score) {
        if (path == here) continue
        m = split(substr(path, length(r)+1), dst, "/")
        for (i = 1; i <= n && i <= m && src[i] == dst[i]; i++) {}
        shared = i - 1
        if (shared) score[path] *= 1 + 6 / (n + m - 2*shared)
        # Favor the closest shared branch among visited and active paths.
        printf "%d\t%.10f\t%d\t%s\n", shared, score[path], length(path), path
      }
    }' | LC_ALL=C sort -t $'\t' -k1,1nr -k2,2nr -k3,3n |
    FJ_ROOT="$root" FJ_FROM="$PWD" FJ_CACHE="$_FJ_CACHE" awk -F'\t' '
      BEGIN { r = ENVIRON["FJ_ROOT"]; seen[ENVIRON["FJ_FROM"]] = 1 }
      { seen[$4] = 1; if ($1 >= 0) print $4 }
      END {
        while ((getline line < ENVIRON["FJ_CACHE"]) > 0)
          if (index(line, r) == 1 && !(line in seen)) print line
      }' | _fj_filter
}

# Seed the frecency DB from autojump (weights become counts, dated a week ago).
_fj_import_autojump() {
  local src=${XDG_DATA_HOME:-$HOME/.local/share}/autojump/autojump.txt
  [ -s "$src" ] || { echo "fastjump: no autojump database at $src" >&2; return 1; }
  mkdir -p "${_FJ_DB%/*}"
  local then=$(( $(date +%s) - 604800 )) tmp="$_FJ_DB.tmp.$BASHPID"
  awk -F'\t' -v OFS='\t' -v t="$then" -v db="$_FJ_DB" '
    BEGIN { while ((getline l < db) > 0) { split(l, f, "\t"); have[f[1]] = l } }
    !($2 in have) { c = int($1 / 10); have[$2] = $2 OFS (c < 1 ? 1 : c) OFS t; n++ }
    END { for (k in have) print have[k]; print n + 0 > "/dev/stderr" }' "$src" 2>"$tmp.n" > "$tmp"
  mv -f "$tmp" "$_FJ_DB"
  echo "fastjump: imported $(cat "$tmp.n") directories from autojump"; rm -f "$tmp.n"
}

# Keep the initial list searchable while fzf collects the live ranking.
_fj_pick() (
  local root
  case ${1:-} in
    -r) shift; _fj_scan || return ;;
    *) [ -s "$_FJ_CACHE" ] || _fj_scan || return ;;
  esac
  root=$(realpath -m "${1:-$HOME}") || return
  export _FJ_ROOT="$root" _FJ_DB _FJ_CACHE _FZF_PRUNE
  export -f _fj_list _fj_filter _fj_recent
  _fj_list "$root" cached |
    SHELL="$BASH" fzf --scheme=path --tiebreak="$_FJ_TIEBREAK" "${_FJ_TRACK[@]}" \
      --bind 'load:unbind(load)+reload-sync(_fj_list "$_FJ_ROOT")' \
      --preview 'ls -A --color=always -- {} | head -100'
)

fastjump() {
  local d
  if [[ ${1:-} == --import-autojump ]]; then _fj_import_autojump; return; fi
  d=$(_fj_pick "$@") && cd -- "$d" && ( _fj_add "$d" & ) 2>/dev/null
  ( _fj_refresh & ) 2>/dev/null
}

alias fj=fastjump
