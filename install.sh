#!/usr/bin/env bash
# =============================================================================
#  install.sh - install bash4humans for the current user, in the style of
#  zsh4humans: a few questions, then a new shell whose first prompt runs
#  Powerlevel10k's configuration wizard (or converts your ~/.p10k.zsh).
#
#    bash -c "$(curl -fsSL https://raw.githubusercontent.com/GladTechInfo/bash4humans/main/install.sh)"
#
#  Changes only your home directory:
#    ~/.cache/bash4humans/   bash4humans and its components
#    ~/.bashrc               a marked block added at its end (or, if you choose,
#                            the file replaced); created if there is none
#    ~/.bash_profile         created only if login shells would not read ~/.bashrc
#                            (else a marked block in the login file that exists)
#    login shell             only if you agree (chsh)
#    terminal settings       only if you agree: Konsole profiles, VS Code (and
#                            Code - OSS, VSCodium, Cursor), kitty, foot, tmux
#                            that start another shell are pointed at bash
#  Every run that changes something leaves ~/bash-backup/<date>/: copies of the
#  startup files that existed, and undo.sh, which records what was absent and
#  what changed, and undoes it (bash ~/bash-backup/<date>/undo.sh).
#  Your account only: root and other users keep their shells (run it as each).
#
#  Environment: B4H_SOURCE=DIR installs from a local copy instead of cloning;
#               B4H_REPO=URL clones from elsewhere;
#               B4H_UNATTENDED=1 asks nothing (standard keys, ble.sh, no tmux,
#               no direnv, ~/.bashrc kept with bash4humans added at its end,
#               login shell and terminal settings unchanged) and
#               starts no shell at the end (for scripts and CI);
#               B4H_BASHRC=replace with it replaces an existing ~/.bashrc instead;
#               B4H_OFFLINE=yes downloads no components now and writes a
#               ~/.bashrc that downloads nothing while a shell starts.
# =============================================================================
set -uo pipefail

B4H_HOME=${B4H_HOME:-$HOME/.cache/bash4humans}
REPO=${B4H_REPO:-https://github.com/GladTechInfo/bash4humans.git}

say()   { printf '\e[33mbash4humans\e[0m: %s\n' "$*" >&2; }
die()   { say "$*"; exit 1; }
bold()  { printf '\e[1m%s\e[0m' "$*"; }

# One key, from the terminal even when this script arrived through a pipe.
# Unattended: the first choice when it is 1, else n (the recommended ones).
ask() {   # ask "1 2 q" -> $choice
  local valid=" $1 " key
  if [[ -n ${B4H_UNATTENDED-} ]]; then
    choice=n; [[ $valid == *' 1 '* ]] && choice=1
    printf '\e[1mChoice [%s]:\e[0m %s (unattended)\n' "${1// /}" "$choice" >&2
    return
  fi
  while true; do
    printf '\e[1mChoice [%s]:\e[0m ' "${1// /}" >&2
    IFS= read -rsn1 key </dev/tty || exit 1
    printf '%s\n' "$key" >&2
    [[ $key == [qQ] ]] && { say 'nothing changed'; exit 1; }
    [[ $valid == *" $key "* ]] && { choice=$key; return; }
    say "invalid choice: $key"
  done
}

# >>> rc-hooks (tests/install-hooks.sh loads this block on its own)
# bash4humans' lines in a startup file sit between two marker lines, so they
# can be found again (a rerun adds nothing twice) and cut out (undo.sh).
B4H_BEGIN='# >>> bash4humans >>>'
B4H_END='# <<< bash4humans <<<'
has_block() {   # has_block FILE: both marker lines, each at the start of a line
  [[ -f $1 ]] && grep -q "^$B4H_BEGIN" -- "$1" && grep -q "^$B4H_END" -- "$1"
}
# A hook from before the markers (bash4humans 0.3.10 and earlier, or written
# by hand): a line, not a comment, that sources .../b4h.bash. A comment that
# merely mentions bash4humans is not one.
legacy_hook() {   # legacy_hook FILE
  [[ -f $1 ]] && grep -Eq '^[^#]*(^|[[:space:];&|({])(\.|source)[[:space:]]+[^#]*b4h\.bash' -- "$1"
}
# Whether a login file reads ~/.bashrc: a line, not a comment, that sources
# .bashrc (not .bashrc.local and the like), or bash4humans' block.
sources_bashrc() {   # sources_bashrc FILE
  local re="^[^#]*(^|[[:space:];&|({])(\\.|source)[[:space:]]+[^#]*\\.bashrc([\"'[:space:];)}]|\$)"
  [[ -f $1 ]] && { has_block "$1" || grep -Eq -- "$re" "$1"; }
}
# The bootstrap that 0.3.10 and earlier wrote. It cloned bash4humans again
# whenever the cache was gone, even with B4H_DISABLE=1; found word for word,
# it is swapped for the current one (in a marked block), else left alone.
legacy_bootstrap='B4H_HOME=${B4H_HOME:-$HOME/.cache/bash4humans}
if [[ $- == *i* && ! -r $B4H_HOME/b4h/b4h.bash ]] && command -v git >/dev/null; then
  git clone -q --depth 1 https://github.com/GladTechInfo/bash4humans.git "$B4H_HOME/b4h"
fi
[[ -r $B4H_HOME/b4h/b4h.bash ]] && . "$B4H_HOME/b4h/b4h.bash"'
has_legacy_bootstrap() {   # has_legacy_bootstrap FILE
  local content=''
  [[ -f $1 ]] && IFS= read -r -d '' content <"$1"
  [[ $content == *"$legacy_bootstrap"* ]]
}
# The block that loads ~/.bashrc from a login file. POSIX sh, because
# ~/.profile is also read by sh (display managers, dash): bash only.
profile_block() {
  printf '%s (login shells read ~/.bashrc too)\n' "$B4H_BEGIN"
  printf 'if [ -n "${BASH_VERSION-}" ] && [ -r "$HOME/.bashrc" ]; then . "$HOME/.bashrc"; fi\n'
  printf '%s\n' "$B4H_END"
}
# cat > rewrites a file in place: a symlink (from a dotfile manager) stays a
# symlink and the file keeps its mode, unlike sed -i or mv.
rewrite() {   # rewrite FILE < NEW-CONTENT
  local tmp; tmp=$(mktemp) || return 1
  cat >"$tmp" && cat -- "$tmp" >"$1"; local st=$?
  rm -f -- "$tmp"; return "$st"
}
# <<< rc-hooks

# Kept in the standalone installer so an older installation can be upgraded
# by the curl one-liner. lib/cmd.bash invokes this same path with --update-core.
release_get() {
  if command -v curl >/dev/null; then curl -fsSL -o "$2" -- "$1"
  else wget -q -O "$2" -- "$1"
  fi
}
release_version() { sed -n 's/^B4H_VERSION=//p' "$1/b4h.bash"; }

release_tree() {  # TAG DESTINATION
  mkdir "$2" &&
    release_get "https://github.com/GladTechInfo/bash4humans/archive/refs/tags/$1.tar.gz" "$work/archive" &&
    tar -xzf "$work/archive" --strip-components=1 -C "$2" &&
    [[ v$(release_version "$2") == "$1" && -r $2/lib/cmd.bash && -r $2/versions.conf ]]
}

release_update() (
  local root=$B4H_HOME/b4h official=https://github.com/GladTechInfo/bash4humans
  local origin branch head upstream dirty version='' tag work lock=$B4H_HOME/.release-update
  local numeric='^v[0-9]+\.[0-9]+\.[0-9]+$'
  if [[ -L $root ]]; then say "keeping development symlink $root"; return 0; fi
  mkdir -p -- "$B4H_HOME" && mkdir -- "$lock" || die "cannot acquire update lock $lock"
  trap 'rmdir -- "$lock"' EXIT
  work=$(mktemp -d "$B4H_HOME/.release.XXXXXXXX") || exit 1
  cleanup_release() {
    if [[ -d $work/previous && ! -e $root ]]; then
      mv -- "$work/previous" "$root" || say "restore $work/previous to $root"
    fi
    if [[ ! -e $work/previous ]]; then rm -rf -- "$work"; fi
    rmdir -- "$lock"
  }
  trap cleanup_release EXIT
  trap 'exit 1' HUP INT TERM

  if [[ -e $root ]]; then
    [[ -f $root/b4h.bash ]] || die "incomplete installation at $root"
    version=v$(release_version "$root")
    [[ $version =~ $numeric ]] || die "unrecognised installed version $version"
  fi
  if [[ -e $root/.git ]]; then
    origin=$(git -C "$root" config --get remote.origin.url) || die 'cannot identify the Git origin'
    case ${origin%.git} in
      "$official"|git@github.com:GladTechInfo/bash4humans|ssh://git@github.com/GladTechInfo/bash4humans) ;;
      *) say "keeping custom checkout from $origin"; return 0 ;;
    esac
    head=$(git -C "$root" rev-parse HEAD) || exit 1
    branch=$(git -C "$root" symbolic-ref -q --short HEAD) || branch=''
    if [[ -n $branch ]]; then
      upstream=$(git -C "$root" rev-parse --abbrev-ref '@{upstream}' 2>/dev/null) || upstream=''
      if [[ $branch != main || $upstream != origin/main ]] ||
         ! git -C "$root" merge-base --is-ancestor "$head" '@{upstream}'; then
        say "keeping custom branch or local commits ($branch)"; return 0
      fi
    elif ! git -C "$root" tag --points-at HEAD | grep -Fx "$version" >/dev/null; then
      say "keeping checkout pinned to commit $head"; return 0
    fi
    dirty=$(git -C "$root" status --porcelain --untracked-files=all) || exit 1
    [[ -z $dirty ]] || die "local changes in $root; keeping this checkout"
  fi

  release_get "https://api.github.com/repos/GladTechInfo/bash4humans/releases/latest" "$work/latest" ||
    die 'could not look up the latest GitHub release'
  tag=$(sed -n 's/^[[:space:]]*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$work/latest")
  [[ $tag =~ $numeric ]] || die 'invalid release tag from GitHub'
  if [[ $version == "$tag" ]]; then say "$tag is already up to date"; return 0; fi
  if [[ -n $version && $(printf '%s\n' "$tag" "$version" | sort -V | tail -1) != "$tag" ]]; then
    say "installed $version is newer than $tag"; return 0
  fi

  if [[ -e $root/.git ]]; then
    git -C "$root" fetch --no-tags origin "refs/tags/$tag:refs/tags/$tag" &&
      [[ v$(git -C "$root" show "$tag:b4h.bash" | sed -n 's/^B4H_VERSION=//p') == "$tag" ]] &&
      git -C "$root" checkout -q --no-overwrite-ignore --detach "refs/tags/$tag" || die "could not switch to $tag"
    say "updated $version to $tag (previous Git commit $head)"
  else
    release_tree "$tag" "$work/new" || die "could not prepare $tag"
    if [[ -n $version ]]; then
      release_tree "$version" "$work/original" || die "could not verify existing $version"
      diff -qr "$root" "$work/original" >/dev/null || die "installed files differ from $version; keeping $root"
      mv -- "$root" "$work/previous" || exit 1
    fi
    if ! mv -- "$work/new" "$root"; then
      [[ ! -e $work/previous ]] || mv -- "$work/previous" "$root" || say "restore $work/previous to $root"
      exit 1
    fi
    if [[ -e $work/previous ]]; then
      mv -- "$work/previous" "$work.previous" || die "previous installation retained in $work/previous"
      say "updated $version to $tag (previous files in $work.previous)"
    else say "installed $tag"
    fi
  fi
)

if [[ ${1-} == --update-core ]]; then
  release_update
  exit $?
fi
if [[ -r $B4H_HOME/b4h/b4h.bash ]] && { has_block "$HOME/.bashrc" || legacy_hook "$HOME/.bashrc"; }; then
  if [[ -n ${B4H_SOURCE-} || ${B4H_OFFLINE:-no} != no ]]; then
    say 'existing installation; keeping the requested local or offline copy'
  else
    release_update || exit 1
  fi
  exit 0
fi

# ------------------------------------------------------------------ checks ---
(( BASH_VERSINFO[0] >= 5 )) || die "needs bash 5 or later (this is $BASH_VERSION)"
[[ -n ${B4H_UNATTENDED-} || -r /dev/tty ]] || die 'needs a terminal for its questions (or B4H_UNATTENDED=1)'
for tool in tar mktemp sha256sum; do command -v $tool >/dev/null || die "needs $tool"; done
command -v curl >/dev/null || command -v wget >/dev/null || die 'needs curl or wget'
[[ -z ${B4H_REPO-} || -n ${B4H_SOURCE-} ]] || command -v git >/dev/null || die 'needs git for B4H_REPO'

printf '\n'; bold 'bash4humans'; printf ' - a friendlier bash: suggestions, highlighting, fuzzy search,\nPowerlevel10k (ported to bash). Only interactive shells change; scripts see plain bash.\n\n'

# --------------------------------------------------------------- questions ---
printf 'What \e[1mkeybindings\e[0m do you prefer?\n\n'
printf '  (1)  Standard. I delete characters with \e[33mBackspace\e[0m.\n'
printf '  (2)  Like in \e[32mvi\e[0m. I delete characters with \e[33mX\e[0m in command mode.\n'
printf '  (q)  Quit and do nothing.\n\n'
ask '1 2'; keymap=emacs; [[ $choice == 2 ]] && keymap=vi

printf '\nHow much should the \e[1mline editor\e[0m do?\n\n'
printf '  (1)  Everything: grey suggestions, syntax highlighting, menus (ble.sh). \e[1mRecommended\e[0m.\n'
printf '  (2)  Plain bash editing; starts faster (about 0.06 s instead of 0.3 s).\n'
printf '  (q)  Quit and do nothing.\n\n'
ask '1 2'; editor=ble; [[ $choice == 2 ]] && editor=readline

printf '\nDo you want \e[32mbash\e[0m to always run in \e[32mtmux\e[0m?\n\n'
printf '  (y)  Yes.\n  (n)  No.\n  (q)  Quit and do nothing.\n\n'
ask 'y n Y N'; tmux=no; [[ $choice == [yY] ]] && tmux=yes

direnv=no
if command -v direnv >/dev/null; then
  printf '\nDo you use \e[32mdirenv\e[0m?\n\n  (y)  Yes.\n  (n)  No.\n  (q)  Quit and do nothing.\n\n'
  ask 'y n Y N'; [[ $choice == [yY] ]] && direnv=yes
fi


rcs=() absent=()
for f in .bashrc .bash_profile .bash_login .profile; do
  if [[ -e $HOME/$f || -L $HOME/$f ]]; then rcs+=("$f"); else absent+=("$f"); fi
done
stamp=$(date +%Y%m%d-%H%M%S)
backup=bash-backup/$stamp

# What happens to ~/.bashrc: create (there is none), keep (it loads
# bash4humans already), upgrade (keep, swap the old bootstrap), append (a
# marked block at its end) or replace (the old lines kept, commented out).
mode=create
if has_block "$HOME/.bashrc"; then
  mode=keep
  printf '\nYour ~/.bashrc already loads bash4humans (its marked block); it stays as it is.\n'
elif legacy_hook "$HOME/.bashrc"; then
  mode=keep
  if has_legacy_bootstrap "$HOME/.bashrc"; then
    mode=upgrade
    printf '\nYour ~/.bashrc already loads bash4humans. Its loader, from an older version, is\nreplaced by the current one (it respects B4H_DISABLE and B4H_OFFLINE); nothing else changes.\n'
  else
    printf '\nYour ~/.bashrc already loads bash4humans; it stays as it is.\n'
  fi
elif [[ -e $HOME/.bashrc ]]; then
  if [[ -n ${B4H_UNATTENDED-} && -n ${B4H_BASHRC-} ]]; then
    case $B4H_BASHRC in
      append|keep) mode=append ;;
      replace)     mode=replace ;;
      *) die "B4H_BASHRC=$B4H_BASHRC: use append or replace" ;;
    esac
    printf '\n~/.bashrc: %s (B4H_BASHRC)\n' "$mode"
  else
    printf '\nYou have these bash \e[1mstartup files\e[0m:\n\n'
    for f in "${rcs[@]}"; do printf '    \e[4m~/%s\e[0m\n' "$f"; done
    printf '\nWhat should happen to \e[4m~/.bashrc\e[0m?\n\n'
    printf '  (1)  Keep it and add bash4humans in a marked block at its end. \e[1mRecommended\e[0m.\n'
    printf '  (2)  Replace it; keep a copy in \e[4m~/%s\e[0m and its lines, commented out,\n' "$backup"
    printf '       at the end of the new one (your PATH and other settings there stop\n'
    printf '       working until you copy them back).\n'
    printf '  (q)  Quit and do nothing.\n\n'
    mode=append
    ask '1 2'; [[ $choice == 2 ]] && mode=replace
  fi
fi

# >>> shell-scan (tests/unit-install-shells.sh loads this block on its own)
# The login shell comes from the user database, not from $SHELL: $SHELL is
# inherited, so after su, sudo -s or in a terminal that starts another shell
# it can name a shell other than the one a new login gets.
login_shell() {
  local entry
  entry=$(getent passwd "$(id -un)" 2>/dev/null) && [[ -n $entry ]] &&
    { printf '%s\n' "${entry##*:}"; return; }
  printf '%s\n' "${SHELL-}"
}

# bash as /etc/shells spells it: chsh refuses a path that is not listed there
# (command -v may give /usr/bin/bash where only /bin/bash is listed).
shells_bash() {
  local p
  p=$(command -v bash)
  [[ -r /etc/shells ]] || { printf '%s\n' "$p"; return; }
  for p in "$p" /usr/bin/bash /bin/bash; do
    grep -qx -- "$p" /etc/shells && [[ -x $p ]] && { printf '%s\n' "$p"; return; }
  done
  command -v bash
}

# A terminal or editor can start a shell of its own and so bypass the login
# shell: changing the login shell alone would leave it on zsh (or fish ...).
other_shell() {   # other_shell COMMAND -> true when its program is a shell other than bash
  local prog=${1#\"}; prog=${prog%%[\" ]*}
  case ${prog##*/} in zsh|fish|tcsh|csh|ksh|mksh|dash|sh|nu|xonsh|elvish|ion|osh) return 0 ;; esac
  return 1
}
term_fix=()      # FILE<TAB>sed -E expression, for the settings this script can change
term_seen=()     # "where: command" for each of them, shown in the question
term_report=()   # settings it can only point out (they are not one line)
# term_check FILE LABEL PATTERN EDIT: PATTERN (sed -E, group 1 = the command)
# finds the setting; EDIT (sed -E) points it at bash when it names another shell.
term_check() {
  local file=$1 label=$2 pattern=$3 edit=$4 cmd
  [[ -f $file && -r $file ]] || return 0
  cmd=$(sed -nE "s/$pattern/\\1/p" -- "$file" | head -n1)
  [[ -n $cmd ]] && other_shell "$cmd" || return 0
  term_fix+=("$file"$'\t'"$edit")   # (a tab: neither a path nor an edit here holds one)
  term_seen+=("$label: $cmd")
}
term_scan() {   # term_scan BASH_PATH -> fills term_fix, term_seen, term_report
  local b=$1 cfg=${XDG_CONFIG_HOME:-$HOME/.config} f d s
  local q='[[:space:]]*:[[:space:]]*"([^"]*)"'   # a JSON "key": "value" pair, value in group 1
  term_fix=() term_seen=() term_report=()
  for f in "${XDG_DATA_HOME:-$HOME/.local/share}"/konsole/*.profile; do
    term_check "$f" "Konsole profile ${f##*/}" '^Command=(.*)$' "s|^Command=.*|Command=$b|"
  done
  for d in Code 'Code - OSS' VSCodium Cursor; do
    f=$cfg/$d/User/settings.json
    term_check "$f" "$d terminal profile" "^.*\"terminal\\.integrated\\.defaultProfile\\.linux\"$q.*\$" \
      's|("terminal\.integrated\.defaultProfile\.linux"[[:space:]]*:[[:space:]]*)"[^"]*"|\1"bash"|'
    term_check "$f" "$d terminal shell" "^.*\"terminal\\.integrated\\.shell\\.linux\"$q.*\$" \
      "s|(\"terminal\\.integrated\\.shell\\.linux\"[[:space:]]*:[[:space:]]*)\"[^\"]*\"|\\1\"$b\"|"
    term_check "$cfg/$d/User/globalStorage/agent-host-config.json" "$d agent shell" "^.*\"defaultShell\"$q.*\$" \
      "s|(\"defaultShell\"[[:space:]]*:[[:space:]]*)\"[^\"]*\"|\\1\"$b\"|"
  done
  term_check "$cfg/kitty/kitty.conf" 'kitty' '^[[:space:]]*shell[[:space:]]+(.*)$' \
    "s|^([[:space:]]*shell[[:space:]]+).*|\\1$b|"
  term_check "$cfg/foot/foot.ini" 'foot' '^[[:space:]]*shell[[:space:]]*=[[:space:]]*(.*)$' \
    "s|^([[:space:]]*shell[[:space:]]*=[[:space:]]*).*|\\1$b|"
  for f in "$HOME/.tmux.conf" "$cfg/tmux/tmux.conf"; do
    # set / set-option, then flags such as -g; the shell is the only group
    term_check "$f" "tmux (${f/#"$HOME"/\~})" '^[[:space:]]*set[-a-z]*[[:space:]]+[-a-zA-Z[:space:]]*default-shell[[:space:]]+(.*)$' \
      "s|^([[:space:]]*set[-a-z]*[[:space:]]+[-a-zA-Z[:space:]]*default-shell[[:space:]]+).*|\\1$b|"
  done
  # Settings spread over several lines (TOML tables, Lua): point them out only.
  for f in "$cfg/alacritty/alacritty.toml" "$cfg/alacritty/alacritty.yml" "$HOME/.wezterm.lua" "$cfg/wezterm/wezterm.lua"; do
    [[ -f $f ]] && grep -qE '(program|default_prog).*(zsh|fish|tcsh|csh|ksh|nu|xonsh|elvish)' -- "$f" &&
      term_report+=("${f/#"$HOME"/\~}")
  done
  return 0
}
term_apply() {   # term_apply BACKUP_DIR: copy each file there, then point it at bash
  local entry file edit rel tmp
  for entry in "${term_fix[@]}"; do
    file=${entry%%$'\t'*} edit=${entry#*$'\t'}
    rel=${file#"$HOME"/}
    if [[ ! -e $1/$rel ]]; then   # first edit of this file: keep the original
      mkdir -p -- "$(dirname -- "$1/$rel")" && cp -p -- "$file" "$1/$rel" ||
        { say "could not copy ${file/#"$HOME"/\~}; left as it is"; continue; }
    fi
    tmp=$(mktemp) || continue
    # cat > rewrites the file in place: a symlink (from a dotfile manager)
    # stays a symlink and the file keeps its mode, unlike sed -i or mv.
    if sed -E -e "$edit" -- "$file" >"$tmp" && cat -- "$tmp" >"$file"; then
      say "${file/#"$HOME"/\~} now starts bash"
    else
      say "could not change ${file/#"$HOME"/\~}"
    fi
    rm -f -- "$tmp"
  done
}
# <<< shell-scan

chsh_to=''
bash_path=$(shells_bash)
current=$(login_shell)
if [[ ${current##*/} != bash ]]; then
  printf '\nYour login shell is \e[33m%s\e[0m. Make \e[32mbash\e[0m your login shell?\n\n' "${current:-unknown}"
  printf '  (y)  Yes (runs: chsh -s %s, which asks for your password).\n  (n)  No.\n  (q)  Quit and do nothing.\n\n' "$bash_path"
  ask 'y n Y N'; [[ $choice == [yY] ]] && chsh_to=$bash_path
fi

term_scan "$bash_path"
term_edit=no
if (( ${#term_seen[@]} )); then
  printf '\nThese \e[1mterminal settings\e[0m start another shell, whatever your login shell is:\n\n'
  for s in "${term_seen[@]}"; do printf '    %s\n' "$s"; done
  printf '\nStart \e[32mbash\e[0m there instead?\n\n'
  printf '  (y)  Yes (each file is copied to \e[4m~/%s\e[0m first; new windows get bash).\n  (n)  No.\n  (q)  Quit and do nothing.\n\n' "$backup"
  ask 'y n Y N'; [[ $choice == [yY] ]] && term_edit=yes
fi
if (( ${#term_report[@]} )); then
  printf '\nThese files may start another shell too; change them yourself if so:\n\n'
  for s in "${term_report[@]}"; do printf '    %s\n' "$s"; done
fi

# ----------------------------------------------------------------- install ---
printf '\n'
offline=no
[[ -n ${B4H_OFFLINE-} && $B4H_OFFLINE != no ]] && offline=yes
mkdir -p -- "$B4H_HOME"
if [[ -n ${B4H_SOURCE-} ]]; then
  say "copying from $B4H_SOURCE"
  rm -rf -- "$B4H_HOME/b4h" && cp -r -- "$B4H_SOURCE" "$B4H_HOME/b4h" || die 'copy failed'
elif [[ -L $B4H_HOME/b4h ]]; then
  say "using the development copy at $(readlink "$B4H_HOME/b4h")"
elif [[ $offline == yes ]]; then
  [[ -r $B4H_HOME/b4h/b4h.bash ]] || die 'B4H_OFFLINE: no copy of bash4humans here (use B4H_SOURCE=DIR)'
  say 'B4H_OFFLINE: using the present copy'
elif [[ -n ${B4H_REPO-} && ! -e $B4H_HOME/b4h ]]; then
  git clone -q --depth 1 "$REPO" "$B4H_HOME/b4h" || die 'git clone failed'
else
  release_update || exit 1
fi

# The record of this run, written as it goes: ~/bash-backup/<date>/undo.sh
# lists what was there before and, as commands, how to undo each change.
# Created with the first change, together with copies of every startup file
# that exists; a run that changes nothing leaves no directory.
B=$HOME/$backup
record_start() {
  [[ -e $B/undo.sh ]] && return 0
  mkdir -p -- "$B" || die "could not create ~/$backup"
  local f
  for f in "${rcs[@]}"; do cp -pL -- "$HOME/$f" "$B/" || die "could not copy ~/$f to ~/$backup"; done
  (( ${#rcs[@]} )) && say "copies of ${rcs[*]} are in ~/$backup"
  {
    printf '#!/bin/bash\n'
    printf '# bash4humans install record, %s (bash4humans %s)\n' "$(date '+%F %T')" \
      "$(sed -n 's/^B4H_VERSION=//p' "$B4H_HOME/b4h/b4h.bash")"
    printf '#\n# Startup files before the installation:\n'
    for f in "${rcs[@]}"; do printf '#   present  ~/%s (a copy is in this directory)\n' "$f"; done
    for f in "${absent[@]}"; do printf '#   absent   ~/%s\n' "$f"; done
    printf '# Login shell before: %s\n' "$current"
    cat <<'EOF'
#
# `bash ~/bash-backup/<date>/undo.sh` undoes what the lines below record:
#   aside FILE       the installer created FILE: it is renamed FILE.b4h-removed-<time>
#                    (kept, with any later edits; delete it yourself)
#   cut_block FILE   the installer added a marked block to FILE: the block is cut
#                    out, every other line stays (a copy of FILE goes in this directory)
#   restore FILE     the installer replaced FILE: it is renamed FILE.b4h-removed-<time>
#                    and the copy in this directory put back
#   chsh -s SHELL    the login shell before
# New shells then start without bash4humans. To delete bash4humans itself
# afterwards: rm -rf ~/.cache/bash4humans (its settings: ~/.config/bash4humans).
# ---------------------------------------------------------------------------
set -u
B=$(cd "$(dirname "$0")" && pwd) || exit 1
cd ~ || exit 1
t=$(date +%Y%m%d-%H%M%S)
aside() {
  [[ -e $1 || -L $1 ]] || return 0
  mv -- "$1" "$1.b4h-removed-$t" && echo "moved ~/$1 to ~/$1.b4h-removed-$t"
}
cut_block() {
  [[ -f $1 ]] && grep -q '^# >>> bash4humans >>>' -- "$1" || return 0
  local copy tmp; copy=$B/${1//\//_}.before-undo-$t
  cp -p -- "$1" "$copy" || return 1
  tmp=$(mktemp) || return 1
  sed '/^# >>> bash4humans >>>/,/^# <<< bash4humans <<</d' -- "$1" >"$tmp" &&
    cat -- "$tmp" >"$1" && echo "cut bash4humans' block out of ~/$1 (before: $copy)"
  rm -f -- "$tmp"
}
restore() {
  [[ -e $B/$1 ]] || { echo "no copy of ~/$1 in $B" >&2; return 1; }
  if [[ -e $1 || -L $1 ]]; then cp -p -- "$1" "$1.b4h-removed-$t" || return 1; fi
  mkdir -p -- "$(dirname -- "$1")" && cat -- "$B/$1" >"$1" &&
    echo "put back ~/$1 (the installer's version: ~/$1.b4h-removed-$t)"
}
EOF
  } >"$B/undo.sh" || die "could not write ~/$backup/undo.sh"
}
record() {   # record LINE: one undo command (with a comment)
  record_start && printf '%s\n' "$*" >>"$B/undo.sh"
}

if [[ $term_edit == yes ]]; then
  record_start
  # term_apply copies each file into the backup before changing it; restore puts that back
  for entry in "${term_fix[@]}"; do
    file=${entry%%$'\t'*}
    record "restore '${file#"$HOME"/}'   # a terminal setting pointed at bash"
  done
  term_apply "$B"
fi

settings() {   # the template with the answers filled in
  sed -e "s/^B4H_KEYMAP=[a-z]*/B4H_KEYMAP=$keymap/" -e "s/^B4H_LINE_EDITOR=[a-z]*/B4H_LINE_EDITOR=$editor/" \
      -e "s/^B4H_START_TMUX=[a-z]*/B4H_START_TMUX=$tmux/" -e "s/^B4H_DIRENV=[a-z]*/B4H_DIRENV=$direnv/" \
      -e "s/^B4H_OFFLINE=\${B4H_OFFLINE:-no}/B4H_OFFLINE=\${B4H_OFFLINE:-$offline}/" \
      "$B4H_HOME/b4h/bashrc.template"
}
block() {   # the template's marked block (settings and loader) on its own
  settings | sed -n "/^$B4H_BEGIN/,/^$B4H_END/p"
}
case $mode in
  create)
    record 'aside .bashrc   # created by the installer'
    settings >"$HOME/.bashrc" || die 'could not write ~/.bashrc'
    say 'wrote ~/.bashrc' ;;
  replace)
    record 'restore .bashrc   # replaced by the installer'
    { settings
      printf '\n# ---- your previous ~/.bashrc (copy in ~/%s), commented out: copy back what you need ----\n' "$backup"
      sed 's/^/# /' -- "$B/.bashrc"
    } >"$HOME/.bashrc.b4h-new" && mv -- "$HOME/.bashrc.b4h-new" "$HOME/.bashrc" || die 'could not write ~/.bashrc'
    say "wrote ~/.bashrc (the old one: ~/$backup/.bashrc)" ;;
  append)
    record 'cut_block .bashrc   # a block added at its end'
    { cat -- "$HOME/.bashrc"
      [[ -s $HOME/.bashrc && $(tail -c1 -- "$HOME/.bashrc") != '' ]] && printf '\n'
      block
    } | rewrite "$HOME/.bashrc" || die 'could not change ~/.bashrc'
    say 'added bash4humans in a marked block at the end of ~/.bashrc' ;;
  upgrade)
    record 'cut_block .bashrc   # the old loader, now in a marked block'
    new=$(sed -n '/^# -* bootstrap ---/,/^# <<< bash4humans <<</p' "$B4H_HOME/b4h/bashrc.template" | sed '1d;$d')
    IFS= read -r -d '' content <"$HOME/.bashrc"
    printf '%s' "${content/"$legacy_bootstrap"/"$B4H_BEGIN (the loader; settings are above)"$'\n'"$new"$'\n'"$B4H_END"}" |
      rewrite "$HOME/.bashrc" || die 'could not change ~/.bashrc'
    say 'replaced the old loader in ~/.bashrc' ;;
esac

# Login shells (ssh, consoles) read ~/.bash_profile, ~/.bash_login or ~/.profile
# - only the first that exists - and not ~/.bashrc. Make sure it gets read.
login=''
for f in .bash_profile .bash_login .profile; do [[ -e $HOME/$f ]] && { login=$f; break; }; done
if [[ -z $login ]]; then
  record 'aside .bash_profile   # created by the installer'
  { printf '# ~/.bash_profile - login shells: read ~/.bashrc as well (written by bash4humans)\n'
    profile_block; } >"$HOME/.bash_profile" || die 'could not write ~/.bash_profile'
  say 'wrote ~/.bash_profile so login shells load ~/.bashrc'
elif ! sources_bashrc "$HOME/$login"; then
  record "cut_block $login   # a block added so login shells read ~/.bashrc"
  { cat -- "$HOME/$login"
    [[ -s $HOME/$login && $(tail -c1 -- "$HOME/$login") != '' ]] && printf '\n'
    profile_block
  } | rewrite "$HOME/$login" || die "could not change ~/$login"
  say "added a marked block to ~/$login so login shells load ~/.bashrc"
fi

# Components now, rather than on the first start (and again, those that
# failed before: running the installer is as explicit as b4h update).
B4H_ROOT=$B4H_HOME/b4h B4H_LINE_EDITOR=$editor
. "$B4H_ROOT/lib/settings.bash"
. "$B4H_ROOT/lib/deps.bash"
if [[ $offline == yes ]]; then
  say 'B4H_OFFLINE: no components downloaded (b4h update fetches them when you are online)'
else
  _b4h_deps_retry=1 _b4h_deps_ensure
fi

if [[ -n $chsh_to ]]; then
  if chsh -s "$chsh_to" </dev/tty; then
    record "chsh -s '$current'   # the login shell before"
  else
    say "chsh failed; run it yourself later: chsh -s $chsh_to"
  fi
fi

[[ -e $B/undo.sh ]] && say "what changed, and how to undo it: ~/$backup/undo.sh"
if [[ -n ${B4H_UNATTENDED-} ]]; then
  say 'done - open a new terminal (or run: exec bash)'
  exit 0
fi
say 'done - starting bash'
exec bash -i </dev/tty
