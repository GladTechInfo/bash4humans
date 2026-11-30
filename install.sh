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
#    ~/.bashrc               replaced (old copy in ~/bash-backup/<date>/) or extended
#    ~/.bash_profile         created only if login shells would not read ~/.bashrc
#    terminal settings       only if you agree: Konsole profiles, VS Code (and
#                            Code - OSS, VSCodium, Cursor), kitty, foot, tmux
#                            that start another shell are pointed at bash
#  Undo: copy the files back from ~/bash-backup/<date>/ and remove ~/.cache/bash4humans.
#  Your account only: root and other users keep their shells (run it as each).
#
#  Environment: B4H_SOURCE=DIR installs from a local copy instead of cloning;
#               B4H_REPO=URL clones from elsewhere;
#               B4H_UNATTENDED=1 asks nothing (standard keys, ble.sh, no tmux,
#               no direnv, ~/.bashrc replaced, login shell and terminal
#               settings unchanged) and
#               starts no shell at the end (for scripts and CI).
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

# ------------------------------------------------------------------ checks ---
(( BASH_VERSINFO[0] >= 5 )) || die "needs bash 5 or later (this is $BASH_VERSION)"
[[ -n ${B4H_UNATTENDED-} || -r /dev/tty ]] || die 'needs a terminal for its questions (or B4H_UNATTENDED=1)'
for tool in tar mktemp sha256sum; do command -v $tool >/dev/null || die "needs $tool"; done
command -v curl >/dev/null || command -v wget >/dev/null || die 'needs curl or wget'
[[ -n ${B4H_SOURCE-} ]] || command -v git >/dev/null || die 'needs git'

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

rcs=()
for f in .bashrc .bash_profile .bash_login .profile; do [[ -e $HOME/$f ]] && rcs+=("$f"); done
backup=bash-backup/$(date +%Y%m%d-%H%M%S)
mode=replace
if [[ -e $HOME/.bashrc ]] && grep -q 'bash4humans' "$HOME/.bashrc"; then
  mode=keep-b4h
  printf '\nYour ~/.bashrc already loads bash4humans; it stays as it is.\n'
elif [[ -e $HOME/.bashrc ]]; then
  printf '\nYou have these bash \e[1mstartup files\e[0m:\n\n'
  for f in "${rcs[@]}"; do printf '    \e[4m~/%s\e[0m\n' "$f"; done
  printf '\nWhat should happen to \e[4m~/.bashrc\e[0m?\n\n'
  printf '  (1)  Replace it; keep a copy in \e[4m~/%s\e[0m and its lines, commented out,\n' "$backup"
  printf '       at the end of the new one. \e[1mRecommended\e[0m.\n'
  printf '  (2)  Keep it and add bash4humans at its end.\n'
  printf '  (q)  Quit and do nothing.\n\n'
  ask '1 2'; [[ $choice == 2 ]] && mode=append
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
mkdir -p -- "$B4H_HOME"
if [[ -n ${B4H_SOURCE-} ]]; then
  say "copying from $B4H_SOURCE"
  rm -rf -- "$B4H_HOME/b4h" && cp -r -- "$B4H_SOURCE" "$B4H_HOME/b4h" || die 'copy failed'
elif [[ -d $B4H_HOME/b4h/.git ]]; then
  say 'updating bash4humans'
  git -C "$B4H_HOME/b4h" pull -q --ff-only || say 'update failed; keeping the present copy'
elif [[ -L $B4H_HOME/b4h ]]; then
  say "using the development copy at $(readlink "$B4H_HOME/b4h")"
else
  say 'downloading bash4humans'
  git clone -q --depth 1 "$REPO" "$B4H_HOME/b4h" || die 'git clone failed'
fi

# Back up every startup file that exists, whatever happens next.
if (( ${#rcs[@]} )) && [[ $mode != keep-b4h ]]; then
  mkdir -p -- "$HOME/$backup"
  for f in "${rcs[@]}"; do cp -p -- "$HOME/$f" "$HOME/$backup/"; done
  say "copies of ${rcs[*]} are in ~/$backup"
fi
[[ $term_edit == yes ]] && term_apply "$HOME/$backup"

settings() {   # the template with the answers filled in
  sed -e "s/^B4H_KEYMAP=[a-z]*/B4H_KEYMAP=$keymap/" -e "s/^B4H_LINE_EDITOR=[a-z]*/B4H_LINE_EDITOR=$editor/" \
      -e "s/^B4H_START_TMUX=[a-z]*/B4H_START_TMUX=$tmux/" -e "s/^B4H_DIRENV=[a-z]*/B4H_DIRENV=$direnv/" \
      "$B4H_HOME/b4h/bashrc.template"
}
case $mode in
  replace)
    { settings
      if [[ -e $HOME/$backup/.bashrc ]]; then
        printf '\n# ---- your previous ~/.bashrc (copy in ~/%s), commented out: copy back what you need ----\n' "$backup"
        sed 's/^/# /' -- "$HOME/$backup/.bashrc"
      fi
    } >"$HOME/.bashrc.b4h-new" && mv -- "$HOME/.bashrc.b4h-new" "$HOME/.bashrc"
    say 'wrote ~/.bashrc' ;;
  append)
    { printf '\n# ---- bash4humans (added by its installer on %s) ----\n' "$(date +%F)"
      settings | sed -n '/^# -* settings ---/,$p'
    } >>"$HOME/.bashrc"
    say 'added bash4humans to the end of ~/.bashrc' ;;
esac

# Login shells (ssh, consoles) read ~/.bash_profile, ~/.bash_login or ~/.profile
# - only the first that exists - and not ~/.bashrc. Make sure it gets read.
login=''
for f in .bash_profile .bash_login .profile; do [[ -e $HOME/$f ]] && { login=$f; break; }; done
if [[ -z $login ]]; then
  printf '# ~/.bash_profile - login shells: read ~/.bashrc as well (written by bash4humans)\n[[ -r ~/.bashrc ]] && . ~/.bashrc\n' >"$HOME/.bash_profile"
  say 'wrote ~/.bash_profile so login shells load ~/.bashrc'
elif ! grep -q 'bashrc' "$HOME/$login"; then
  printf '\n# Added by bash4humans: login shells read ~/.bashrc too.\n[[ -r ~/.bashrc ]] && . ~/.bashrc\n' >>"$HOME/$login"
  say "added a line to ~/$login so login shells load ~/.bashrc"
fi

# Components now, rather than on the first start.
B4H_ROOT=$B4H_HOME/b4h B4H_LINE_EDITOR=$editor
. "$B4H_ROOT/lib/settings.bash"
. "$B4H_ROOT/lib/deps.bash"
_b4h_deps_ensure

if [[ -n $chsh_to ]]; then
  chsh -s "$chsh_to" </dev/tty || say "chsh failed; run it yourself later: chsh -s $chsh_to"
fi

if [[ -n ${B4H_UNATTENDED-} ]]; then
  say 'done - open a new terminal (or run: exec bash)'
  exit 0
fi
say 'done - starting bash'
exec bash -i </dev/tty
