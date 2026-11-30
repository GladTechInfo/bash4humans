#!/bin/bash
# tests/unit-install-shells.sh - install.sh's login-shell check and terminal
# scan (the block between ">>> shell-scan" and "<<< shell-scan"), against a
# fake home with terminal settings that start zsh. Prints ok/FAIL per case.
# shellcheck disable=SC2319  # the $? after [[ ]] is the result checked
set -u
ROOT=$(cd "${BASH_SOURCE[0]%/*}/.." && pwd)
T=$(mktemp -d)
HOME=$T/home XDG_CONFIG_HOME=$T/home/.config XDG_DATA_HOME=$T/home/.local/share
mkdir -p "$HOME"
say() { :; }
# shellcheck source=/dev/null
. <(sed -n '/^# >>> shell-scan/,/^# <<< shell-scan/p' "$ROOT/install.sh")

check() {   # check NAME CONDITION-STATUS [DETAIL]
  [[ $2 == 0 ]] && echo "ok    $1" || echo "FAIL  $1${3:+ ($3)}"
}
B=/usr/bin/bash

# --- login_shell: the user database first, $SHELL only without it
# shellcheck disable=SC2329  # (called by login_shell)
getent() { echo 'u:x:1000:1000::/home/u:/usr/local/bin/zsh'; }
[[ $(SHELL=/bin/bash login_shell) == /usr/local/bin/zsh ]]; check 'login shell from passwd, not $SHELL' $?
# shellcheck disable=SC2329
getent() { return 2; }
[[ $(SHELL=/bin/fish login_shell) == /bin/fish ]]; check 'login shell falls back to $SHELL' $?
unset -f getent

# --- other_shell
other_shell /usr/local/bin/zsh;        check 'zsh is another shell' $?
other_shell '"/usr/bin/fish" -l';      check 'quoted fish with an option' $?
! other_shell /usr/bin/bash;           check 'bash is not' $?
! other_shell /usr/bin/tmux;           check 'tmux is not a shell' $?
! other_shell '';                      check 'empty command is not' $?

# --- the fake home
k=$XDG_DATA_HOME/konsole; mkdir -p "$k" "$XDG_CONFIG_HOME"/{kitty,foot,tmux,alacritty} \
  "$XDG_CONFIG_HOME/Code/User/globalStorage" "$XDG_CONFIG_HOME/VSCodium/User"
printf '[General]\nCommand=/usr/local/bin/zsh\nName=Main\n' >"$k/Main.profile"
printf '[General]\nCommand=/usr/bin/tmux new\nName=Tmux\n' >"$k/Tmux.profile"
printf '[General]\nName=Plain\n' >"$k/Plain.profile"
printf '{\n  "editor.fontSize": 13,\n  "terminal.integrated.defaultProfile.linux": "zsh",\n  "terminal.integrated.shell.linux": "/usr/bin/zsh"\n}\n' \
  >"$XDG_CONFIG_HOME/Code/User/settings.json"
printf '{\n\t"defaultShell": "/usr/local/bin/zsh",\n\t"x": 1\n}\n' >"$XDG_CONFIG_HOME/Code/User/globalStorage/agent-host-config.json"
printf '{ "terminal.integrated.defaultProfile.linux": "bash" }\n' >"$XDG_CONFIG_HOME/VSCodium/User/settings.json"
printf 'font_size 11\nshell /usr/bin/fish --login\n' >"$T/kitty.conf"
ln -s "$T/kitty.conf" "$XDG_CONFIG_HOME/kitty/kitty.conf"     # a dotfile manager's symlink
printf '[main]\nshell=/usr/bin/zsh\n' >"$XDG_CONFIG_HOME/foot/foot.ini"; chmod 600 "$XDG_CONFIG_HOME/foot/foot.ini"
printf 'set -g mouse on\nset-option -g default-shell "/usr/bin/zsh"\n' >"$HOME/.tmux.conf"
printf 'set -g default-shell /usr/bin/bash\n' >"$XDG_CONFIG_HOME/tmux/tmux.conf"
printf '[terminal.shell]\nprogram = "/usr/bin/zsh"\n' >"$XDG_CONFIG_HOME/alacritty/alacritty.toml"

term_scan "$B"
seen=$(printf '%s\n' "${term_seen[@]}")
[[ ${#term_fix[@]} == 7 ]]; check 'seven settings found' $? "$seen"
for want in 'Konsole profile Main.profile: /usr/local/bin/zsh' 'Code terminal profile: zsh' \
            'Code terminal shell: /usr/bin/zsh' 'Code agent shell: /usr/local/bin/zsh' \
            'kitty: /usr/bin/fish --login' 'foot: /usr/bin/zsh' 'tmux (~/.tmux.conf): "/usr/bin/zsh"'; do
  grep -qxF -- "$want" <<<"$seen"; check "found: $want" $?
done
# shellcheck disable=SC2088  # the scan shows the home as a literal ~
[[ ${term_report[*]-} == '~/.config/alacritty/alacritty.toml' ]]; check 'alacritty pointed out only' $? "${term_report[*]-}"

term_apply "$T/backup"
grep -qx "Command=$B" "$k/Main.profile";                      check 'Konsole: Command is bash' $?
grep -qx 'Command=/usr/bin/tmux new' "$k/Tmux.profile";       check 'Konsole: tmux profile untouched' $?
grep -qx '  "terminal.integrated.defaultProfile.linux": "bash",' "$XDG_CONFIG_HOME/Code/User/settings.json"; check 'Code: profile bash' $?
grep -qx "  \"terminal.integrated.shell.linux\": \"$B\"" "$XDG_CONFIG_HOME/Code/User/settings.json"; check 'Code: legacy shell bash' $?
grep -qx '  "editor.fontSize": 13,' "$XDG_CONFIG_HOME/Code/User/settings.json"; check 'Code: other lines kept' $?
grep -qxF "$(printf '\t"defaultShell": "%s",' "$B")" "$XDG_CONFIG_HOME/Code/User/globalStorage/agent-host-config.json"; check 'Code: agent shell bash' $?
grep -qx "shell $B" "$T/kitty.conf";                         check 'kitty: shell bash' $?
[[ -L $XDG_CONFIG_HOME/kitty/kitty.conf ]];                  check 'kitty: symlink kept' $?
grep -qx "shell=$B" "$XDG_CONFIG_HOME/foot/foot.ini";        check 'foot: shell bash' $?
[[ $(stat -c %a "$XDG_CONFIG_HOME/foot/foot.ini") == 600 ]]; check 'foot: mode kept' $?
grep -qx "set-option -g default-shell $B" "$HOME/.tmux.conf"; check 'tmux: default-shell bash' $?
grep -qx 'set -g mouse on' "$HOME/.tmux.conf";               check 'tmux: other lines kept' $?
grep -qx 'Command=/usr/local/bin/zsh' "$T/backup/.local/share/konsole/Main.profile"; check 'backup: Konsole original' $?
grep -q '"zsh"' "$T/backup/.config/Code/User/settings.json"; check 'backup: Code original (taken before both edits)' $?
grep -qx 'shell /usr/bin/fish --login' "$T/backup/.config/kitty/kitty.conf"; check 'backup: kitty original' $?
[[ -f $T/backup/.tmux.conf ]];                               check 'backup: a file at the top of the home' $?

term_scan "$B"
[[ ${#term_fix[@]} == 0 ]]; check 'nothing left to change' $? "${term_seen[*]-}"

rm -rf "$T"
