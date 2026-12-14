# fastjump

Fuzzy `cd` to any directory under `$HOME`, using [fzf](https://github.com/junegunn/fzf).

`fastjump` (alias `fj`) combines recent directory changes, visit history and
a cached list of directories. With a warm cache, the picker shows
history and cached paths first, then updates the ranking once with live results.
You can type during the scan. On fzf versions with `--id-nth`, the highlighted
path stays selected across the refresh when it still matches. Fastjump skips
the background cache rebuild if the cache is less than a minute old.
Use `fj -r` to rebuild immediately.

## Install

Needs bash, `git`, `make`, a C compiler, and **fzf 0.48 or newer** (for
`fzf --bash`). Tested on Kali Linux under WSL2; the other distro commands below
use each distro's standard package names.

**1. Install the dependencies**

| Distro | Command |
|---|---|
| Debian / Ubuntu / Kali / Mint / Pop!_OS | `sudo apt install git make gcc fzf` |
| Fedora / RHEL / Rocky / Alma | `sudo dnf install git make gcc fzf` |
| Arch / Manjaro / EndeavourOS | `sudo pacman -S --needed git make gcc fzf` |
| openSUSE | `sudo zypper install git make gcc fzf` |
| Alpine | `sudo apk add bash git make gcc musl-dev coreutils fzf` |
| Void | `sudo xbps-install -S git make gcc fzf` |
| Gentoo | `sudo emerge --ask dev-vcs/git app-shells/fzf` (make and gcc are already present) |
| NixOS / Nix | `nix-shell -p git gnumake gcc fzf` (or add them to your config) |

On RHEL, Rocky and Alma, fzf comes from EPEL: run `sudo dnf install epel-release`
first. On Alpine, `coreutils` is needed because BusyBox's `realpath` lacks `-m`.

Then check the fzf version:

```bash
fzf --version                # must be 0.48 or newer
```

**If your fzf is older than 0.48** (common on Ubuntu 22.04/24.04, Debian 12 and
other older LTS releases), install the current release from fzf's own repo and
use it instead of the distro package:

```bash
sudo apt remove fzf           # or your distro's equivalent, so the old one isn't picked up
git clone --depth 1 https://github.com/junegunn/fzf.git ~/.fzf
~/.fzf/install --bin          # downloads the binary into ~/.fzf/bin
echo 'export PATH="$HOME/.fzf/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc && fzf --version
```

Put that `PATH` line **above** the `fastjump.bash` line you add in step 4.

**2. Clone the repo**

```bash
git clone https://github.com/abyts1/fastjump.git ~/tools/fastjump
cd ~/tools/fastjump
```

Any location works. If you clone somewhere else, use that path in step 4.

**3. Build and install the scanner**

```bash
make install                 # installs fastjump-scan to ~/.local/bin
command -v fastjump-scan          # should print ~/.local/bin/fastjump-scan
```

If `command -v` prints nothing, `~/.local/bin` isn't on your `PATH`. Add
`export PATH="$HOME/.local/bin:$PATH"` to `~/.bashrc`, or install somewhere
that is: `make install PREFIX=/usr/local` (with `sudo`).

**4. Load it from your shell**

```bash
echo '[ -f ~/tools/fastjump/fastjump.bash ] && . ~/tools/fastjump/fastjump.bash' >> ~/.bashrc
source ~/.bashrc
```

If you already load fzf's key bindings elsewhere in `~/.bashrc` (for example
`eval "$(fzf --bash)"`), remove that line. `fastjump.bash` does it for you.

**zsh:** load `fastjump.zsh` instead (bash must still be installed, since it runs
the functions in `fastjump.bash`):

```zsh
echo '[ -f ~/tools/fastjump/fastjump.zsh ] && . ~/tools/fastjump/fastjump.zsh' >> ~/.zshrc
source ~/.zshrc
```

`fastjump.zsh` only defines `fastjump` and `fj`. It doesn't load fzf's key bindings, so keep (or
add) `source <(fzf --zsh)` in `~/.zshrc`. `Alt-C` then uses fzf's own listing,
not the fastjump cache.

**5. Check it works**

```bash
fastjump          # the first run builds the cache, then opens the picker
```

Type part of a folder name and press Enter to jump there; press Esc to cancel.

**6. (Optional) Bring over your autojump history**

```bash
fastjump --import-autojump
```

This seeds the ranking with the directories autojump already knows, so `fastjump`
puts your usual places first from day one. Running it again only adds new ones.

### Updating

```bash
cd ~/tools/fastjump && git pull && make install
```

Then open a new terminal.

### Uninstalling

```bash
rm -f ~/.local/bin/fastjump-scan ~/.cache/fastjump_dirs
rm -rf ~/.local/share/fastjump          # your frecency history
# then delete the fastjump.bash line from ~/.bashrc (or fastjump.zsh from ~/.zshrc), and optionally ~/tools/fastjump
```

## Usage

| Command | What it does |
|---|---|
| `fastjump` or `fj` | Pick any directory under `~` and cd into it |
| `fastjump DIR` | Only show directories under `DIR` |
| `fastjump -r` | Rescan before opening (e.g. right after creating directories) |
| `fastjump --import-autojump` | Seed the ranking from autojump's history |
| `Alt-C` | Pick a directory under the current one (uses the same cache) |

`fastjump.bash` also enables fzf's `Ctrl-R` (history) and `Ctrl-T` (files). In zsh,
`Alt-C` and those keys come from fzf's own zsh bindings instead.

## Excluding directories

Fastjump automatically hides common installation paths under your home
directory, including Android/Sdk, Go modules, NuGet, Bun and .NET stores,
and generated data from coding assistants. It recognizes Gradle `build`
folders beside `build.gradle` or `build.gradle.kts`, Rust `target` folders
beside `Cargo.toml`, and folders ending in `venv` containing `pyvenv.cfg`.
Unrelated folders named `build` or `target` remain searchable.

To add personal exclusions, add one literal path relative to your home directory per line in
`~/.config/fastjump/exclude` (or `$XDG_CONFIG_HOME/fastjump/exclude`).
For example, `Android/Sdk` hides that folder and everything under it, while
`~/ctf/Android/Sdk` and `~/Android/Sdk-demo` remain searchable. Blank lines
and lines starting with `#` are ignored. Spaces are literal. No glob expansion.

The picker filters the cache, live results and history without deleting visits.
Bash Alt-C uses the same rules. Run `fj -r` after removing an exclusion to
restore older uncached directories. Fastjump also filters generated directories
such as `.gradle`, `.android-sdk`, `.pytest_cache`, `.next`, `.omc/state`
and `.omx/state` anywhere in the tree. See `_fj_filter` for the full list.

## Ranking

Every directory you jump to with `fastjump` is recorded in
`~/.local/share/fastjump/db` (or `$XDG_DATA_HOME/fastjump/db`) as
`path<TAB>count<TAB>last-visit`. The list fzf sees is:

1. Previously picked directories and directories modified in the last seven
   days. A live scan under the search root picks up new folders before they
   reach the cache. Paths sharing more folders with your current location
   come first. Within each group, visits have diminishing returns (square
   root, capped at 25 visits), and both visits and directory activity lose
   weight over time. Hidden and deeply nested paths get a smaller activity boost.
2. Remaining cached directories, shortest path first. The current directory
   is excluded from both groups.

For example, from `~/ctf/current/pwn/task`, typing `echo` favors a new
`~/ctf/current/crypto/echo` over a popular `~/ctf/old/crypto/echo` on an
equal match. To restrict results to this event, use `fj ~/ctf/current`.

Fastjump shows the full path and searches only the final folder name.
Typing `onenote` matches `~/Documents/OneNote` and `~/work/one-note`,
but skips `~/one/note` and `~/OneNote/archive`. fzf ranks by fuzzy match
quality first and uses the list order above to break ties.

When the counts add up to more than 10000, all of them are scaled by 0.9 and entries
below 1 are dropped, so directories you stop using fade out.

Only picks made through `fastjump` are recorded; plain `cd` and `Alt-C` are not.

## fastjump-scan

```
fastjump-scan [ROOT]     # default ROOT is $HOME
fastjump-scan ROOT --since EPOCH  # modified since EPOCH, timestamp<TAB>path
```

Prints every directory under `ROOT` (not `ROOT` itself), one per line, in no
particular order. Symlinks are not followed and unreadable directories are
skipped silently. Directories whose name contains a tab or newline are also
skipped (with their subtrees), since the tab-delimited, one-per-line cache and
ranking DB can't represent them. These names are pruned: `.git node_modules .cache .wine
__pycache__ .npm .cargo .rustup .local venv .venv` (keep in sync with
`_FZF_PRUNE` in `fastjump.bash`).

Threads default to the CPU count, capped at 10; set `FASTJUMP_SCAN_THREADS` to
override.

Each directory is opened with `openat()` relative to its parent's open file
descriptor, so the kernel doesn't re-resolve the full path for every
directory, and entries are read with raw `getdents64`. Output is identical to
`find` with the same prunes.

Measured on ~60k directories (32-core WSL2, warm cache, median of 15 runs):

| | Time |
|---|---|
| `find` | ~175 ms |
| `fastjump-scan` v1 (full-path `open`, best at 16 threads) | 49.5 ms |
| `fastjump-scan` v2 (`openat`, 10 threads) | 40.5 ms |

Past ~10 threads it gets slower and noisier as threads contend inside the
kernel. Results on other machines and filesystems will differ.

## Troubleshooting

- **A folder I just created doesn't show up.** Run `make install` after
  upgrading to get the live scan. Extracted archives may preserve old
  directory timestamps. Use `fj -r` to refresh the full list in that case.
- **`fastjump: command not found`.** The `fastjump.bash` line isn't in `~/.bashrc` (or
  `fastjump.zsh` in `~/.zshrc`), or you haven't opened a new terminal since adding it.
- **`Alt-C` does nothing (Windows Terminal).** The terminal is catching Alt.
  Press `Esc` then `c` instead.
- **Without `fastjump-scan`** on `PATH`, `fastjump` still works but builds its list with
  `find`, which is slower.
