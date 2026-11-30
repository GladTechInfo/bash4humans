#!/bin/bash
# tests/install-hooks.sh - install.sh and the start-up it sets up, in
# disposable homes with the network stubbed (tests/lib/fixture.bash):
# the hooks it writes and recognises (marked blocks, hooks from 0.3.10, a
# comment that only mentions bash4humans or bashrc), reruns, an existing
# PATH kept, B4H_DISABLE and B4H_OFFLINE on a cold start, an offline warm
# start, non-interactive shells, and undo.sh. Prints ok/FAIL per case.
# shellcheck disable=SC2319  # the $? after [[ ]] is the result checked
set -u
. "${BASH_SOURCE[0]%/*}/lib/fixture.bash"
fixture_init
fixture_components
fixture_pin "$SRC"

loaded()  { in_home "$1" bash "${@:2}" -c 'declare -F b4h >/dev/null' </dev/null >/dev/null 2>&1; }
blocks()  { grep -c '^# >>> bash4humans >>>' -- "$1"; }
sum()     { sha256sum <"$1" | cut -d' ' -f1; }
net()     { grep -c . "$FAKE_LOG"; }
undo_of() { local d; for d in "$1"/bash-backup/*/; do [[ -e $d/undo.sh ]] && printf '%s\n' "$d/undo.sh"; done; }

# ---- 1. a fresh home -------------------------------------------------------
h=$(fixture_home fresh)
fixture_install "$h"; check 'fresh: installer succeeds' $?
[[ -f $h/.bashrc && $(blocks "$h/.bashrc") == 1 ]]; check 'fresh: ~/.bashrc written, one marked block' $?
[[ $(blocks "$h/.bash_profile") == 1 ]] && grep -q 'BASH_VERSION' "$h/.bash_profile"
check 'fresh: ~/.bash_profile written with a marked block that loads ~/.bashrc' $?
u=$(undo_of "$h")
[[ -n $u ]] && grep -q '^#   absent   ~/.bashrc' "$u" && grep -q '^#   absent   ~/.profile' "$u" &&
  grep -q '^aside .bashrc' "$u" && grep -q '^aside .bash_profile' "$u"
check 'fresh: undo.sh records the absent files and moves the created ones aside' $?
loaded "$h" -i; check 'fresh: interactive shell loads bash4humans' $?
loaded "$h" -l -i; check 'fresh: interactive login shell loads bash4humans' $?
: >"$FAKE_LOG"
out=$(in_home "$h" bash -c '. ~/.bashrc; declare -F b4h; declare -p B4H_HOME 2>/dev/null; echo end' </dev/null 2>&1)
[[ $out == end && $(net) == 0 ]]; check 'fresh: non-interactive shell reading ~/.bashrc stays plain (nothing loaded or fetched)' $? "$out"
out=$(in_home "$h" bash -l -c 'declare -F b4h; echo end' </dev/null 2>&1)
[[ $out == end ]]; check 'fresh: non-interactive login shell stays plain' $? "$out"

# rerun: nothing added, nothing written
b=$(sum "$h/.bashrc") p=$(sum "$h/.bash_profile")
fixture_install "$h"
[[ $(sum "$h/.bashrc") == "$b" && $(sum "$h/.bash_profile") == "$p" && $(undo_of "$h" | wc -l) == 1 ]]
check 'fresh: rerun changes nothing and leaves no second record' $?

# cold start without the cache: B4H_DISABLE / B4H_OFFLINE fetch nothing
mv "$h/.cache/bash4humans" "$h/cache-aside"
: >"$FAKE_LOG"
! in_home "$h" env B4H_DISABLE=1 bash -i -c 'declare -F b4h' </dev/null >/dev/null 2>&1 && [[ $(net) == 0 ]]
check 'cold start, B4H_DISABLE=1: plain bash, no clone' $? "$(cat "$FAKE_LOG")"
! in_home "$h" env B4H_OFFLINE=yes bash -i -c 'declare -F b4h' </dev/null >/dev/null 2>&1 && [[ $(net) == 0 ]]
check 'cold start, B4H_OFFLINE=yes: plain bash, no clone' $? "$(cat "$FAKE_LOG")"
in_home "$h" bash -i -c true </dev/null >/dev/null 2>&1
grep -q '^git clone' "$FAKE_LOG"; check 'cold start, online: the loader clones bash4humans (stubbed: fails)' $?
rm -rf "$h/.cache/bash4humans"; mv "$h/cache-aside" "$h/.cache/bash4humans"

# warm start offline: everything cached, the network off, nothing fetched
touch "$FAKE_NET/OFFLINE"; : >"$FAKE_LOG"
in_home "$h" env B4H_OFFLINE=yes bash -i -c 'declare -F b4h >/dev/null && [[ -n $_b4h_fzf ]]' </dev/null >/dev/null 2>&1 &&
  [[ $(net) == 0 ]]
check 'warm start, B4H_OFFLINE=yes: loads from the cache, no network' $? "$(cat "$FAKE_LOG")"
rm -rf "$h/.cache/bash4humans/deps/fzf"; : >"$FAKE_LOG"
in_home "$h" env B4H_OFFLINE=yes bash -i -c 'declare -F b4h >/dev/null' </dev/null >/dev/null 2>&1 && [[ $(net) == 0 ]]
check 'warm start, B4H_OFFLINE=yes, fzf missing: still loads, still no download' $? "$(cat "$FAKE_LOG")"
rm -f "$FAKE_NET/OFFLINE"

# undo: both files moved aside (with a later edit kept), no bash4humans after
echo 'alias later=1   # added after installing' >>"$h/.bashrc"
in_home "$h" bash "$(undo_of "$h")" >/dev/null 2>&1; check 'fresh: undo.sh runs' $?
[[ ! -e $h/.bashrc && ! -e $h/.bash_profile ]] && grep -q 'alias later=1' "$h"/.bashrc.b4h-removed-* &&
  ls "$h"/.bash_profile.b4h-removed-* >/dev/null 2>&1
check 'fresh: undo moves the created files aside, later edits inside them kept' $?
: >"$FAKE_LOG"
! loaded "$h" -i && ! loaded "$h" -l -i && [[ $(net) == 0 ]]
check 'fresh: after undo, no bash4humans in a login or non-login interactive shell, nothing fetched' $?

# ---- 2. existing files; comments that only mention bash4humans / bashrc ----
h=$(fixture_home comments)
printf '# I may try bash4humans one day\nexport PATH="$HOME/mybin:$PATH"\nexport EDITOR=nano\n' >"$h/.bashrc"
printf '# my bashrc lives elsewhere\nexport FROM_PROFILE=1\n' >"$h/.profile"
cp "$h/.bashrc" "$W/bashrc.orig"; cp "$h/.profile" "$W/profile.orig"
fixture_install "$h"
[[ $(blocks "$h/.bashrc") == 1 ]] && head -3 "$h/.bashrc" | cmp -s - "$W/bashrc.orig"
check 'comment in ~/.bashrc: not taken for a hook; block added after the untouched lines' $?
[[ $(blocks "$h/.profile") == 1 && ! -e $h/.bash_profile ]]
check 'comment in ~/.profile: not taken for sourcing ~/.bashrc; block added there' $?
out=$(in_home "$h" bash -i -c 'echo "$PATH|$EDITOR"; declare -F b4h >/dev/null && echo loaded' </dev/null 2>/dev/null)
[[ $out == *"$h/mybin:"*'|nano'*loaded* ]]; check 'unattended install keeps the existing PATH and settings working' $? "$out"
out=$(in_home "$h" bash -l -i -c 'echo "$FROM_PROFILE"; declare -F b4h >/dev/null && echo loaded' </dev/null 2>/dev/null)
[[ $out == *1*loaded* ]]; check 'login shell: ~/.profile still runs, then bash4humans' $? "$out"
b=$(sum "$h/.bashrc") p=$(sum "$h/.profile")
fixture_install "$h"
[[ $(sum "$h/.bashrc") == "$b" && $(sum "$h/.profile") == "$p" ]]; check 'comments: rerun adds no second block' $?
echo 'alias later=1' >>"$h/.bashrc"
in_home "$h" bash "$(undo_of "$h")" >/dev/null 2>&1
{ cat "$W/bashrc.orig"; echo 'alias later=1'; } | cmp -s - "$h/.bashrc" && cmp -s "$W/profile.orig" "$h/.profile"
check 'comments: undo cuts the blocks out; the original lines and a later edit stay' $?
! loaded "$h" -i && ! loaded "$h" -l -i; check 'comments: after undo, no bash4humans in either kind of shell' $?

# ---- 3. hooks from 0.3.10 and earlier ---------------------------------------
h=$(fixture_home legacy)
{ printf 'export PATH="$HOME/mybin:$PATH"\n'
  printf '# ---- bash4humans (added by its installer on 2026-11-20) ----\n'
  printf 'B4H_KEYMAP=emacs\n'
  printf '%s\n' 'B4H_HOME=${B4H_HOME:-$HOME/.cache/bash4humans}' \
    'if [[ $- == *i* && ! -r $B4H_HOME/b4h/b4h.bash ]] && command -v git >/dev/null; then' \
    '  git clone -q --depth 1 https://github.com/GladTechInfo/bash4humans.git "$B4H_HOME/b4h"' \
    'fi' '[[ -r $B4H_HOME/b4h/b4h.bash ]] && . "$B4H_HOME/b4h/b4h.bash"'
} >"$h/.bashrc"
printf '\n# Added by bash4humans: login shells read ~/.bashrc too.\n[[ -r ~/.bashrc ]] && . ~/.bashrc\n' >"$h/.bash_profile"
cp "$h/.bash_profile" "$W/legacy-profile"
fixture_install "$h"
[[ $(blocks "$h/.bashrc") == 1 && $(grep -c 'b4h/b4h.bash"$' "$h/.bashrc") == 1 ]] &&
  ! grep -q '^if \[\[ \$- == \*i\* && ! -r' "$h/.bashrc" && head -3 "$h/.bashrc" | grep -q '^B4H_KEYMAP=emacs'
check '0.3.10 hook: recognised; its loader swapped for the current one, nothing else' $?
cmp -s "$W/legacy-profile" "$h/.bash_profile"; check '0.3.10 login line: recognised, nothing added' $?
loaded "$h" -i; check '0.3.10 hook: loads after the upgrade' $?
b=$(sum "$h/.bashrc"); fixture_install "$h"
[[ $(sum "$h/.bashrc") == "$b" ]]; check '0.3.10 hook: rerun changes nothing' $?
mv "$h/.cache/bash4humans" "$h/cache-aside"; : >"$FAKE_LOG"
in_home "$h" env B4H_DISABLE=1 bash -i -c true </dev/null >/dev/null 2>&1
[[ $(net) == 0 ]]; check '0.3.10 hook after the upgrade: B4H_DISABLE=1 with no cache clones nothing' $?
rm -rf "$h/.cache/bash4humans"; mv "$h/cache-aside" "$h/.cache/bash4humans"
in_home "$h" bash "$(undo_of "$h")" >/dev/null 2>&1
! loaded "$h" -i && ! loaded "$h" -l -i && grep -q 'mybin' "$h/.bashrc"
check '0.3.10 hook: undo removes it; the user lines stay' $?

h=$(fixture_home handmade)
printf 'export PATH="$HOME/mybin:$PATH"\nsource ~/.cache/bash4humans/b4h/b4h.bash   # my own line\n' >"$h/.bashrc"
printf '. "$HOME/.bashrc"\n' >"$h/.profile"
b=$(sum "$h/.bashrc") p=$(sum "$h/.profile")
fixture_install "$h"
[[ $(sum "$h/.bashrc") == "$b" && $(sum "$h/.profile") == "$p" ]]
check 'hand-written hook and login line: recognised and left exactly as they are' $?
loaded "$h" -l -i; check 'hand-written hook: login shell loads bash4humans' $?

# ---- 4. replacing ~/.bashrc only when asked ---------------------------------
h=$(fixture_home replace)
printf 'export PATH="$HOME/mybin:$PATH"\n' >"$h/.bashrc"; cp "$h/.bashrc" "$W/replace.orig"
fixture_install "$h" B4H_BASHRC=replace
grep -q '^# export PATH="\$HOME/mybin' "$h/.bashrc" && [[ $(blocks "$h/.bashrc") == 1 ]]
check 'B4H_BASHRC=replace: replaced, old lines commented out' $?
grep -q '^restore .bashrc' "$(undo_of "$h")"; check 'replace: recorded as such' $?
in_home "$h" bash "$(undo_of "$h")" >/dev/null 2>&1
cmp -s "$W/replace.orig" "$h/.bashrc" && ls "$h"/.bashrc.b4h-removed-* >/dev/null 2>&1
check 'replace: undo puts the original back, the replaced file aside' $?
! loaded "$h" -i && ! loaded "$h" -l -i; check 'replace: after undo, no bash4humans' $?

# ---- 5. installing offline ---------------------------------------------------
h=$(fixture_home offline)
touch "$FAKE_NET/OFFLINE"; : >"$FAKE_LOG"
fixture_install "$h" B4H_OFFLINE=yes; check 'B4H_OFFLINE=yes install succeeds' $?
[[ $(net) == 0 ]] && grep -q '^B4H_OFFLINE=\${B4H_OFFLINE:-yes}' "$h/.bashrc"
check 'B4H_OFFLINE=yes install: no download; the ~/.bashrc written stays offline' $? "$(cat "$FAKE_LOG")"
: >"$FAKE_LOG"
loaded "$h" -i && [[ $(net) == 0 ]]; check 'offline install: starts (plain components), no download' $?
rm -f "$FAKE_NET/OFFLINE"

echo
(( fails == 0 )) && echo 'install-hooks: all passed' || echo "install-hooks: $fails FAILED"
(( fails == 0 ))
