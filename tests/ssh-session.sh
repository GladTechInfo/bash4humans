#!/bin/bash
# tests/ssh-session.sh - `b4h ssh` against a fake host on this machine
# (tests/stubs/ssh; HOME there is $W/remote): a spoilt upload leaves the
# host's copy as it was (none, or the last good one) and no stamp, and fails;
# a retry then succeeds. A session started from `b4h private` reads, writes
# and brings back no history, even when the rc file sets HISTFILE, and is
# refused on a host without bash; a normal session keeps its history as
# before. Plain ssh stays plain. Prints ok/FAIL per case.
# shellcheck disable=SC2319  # the $? after [[ ]] is the result checked
set -u
. "${BASH_SOURCE[0]%/*}/lib/fixture.bash"
fixture_init
fixture_components
fixture_pin "$SRC"

h=$(fixture_home client)
fixture_install "$h"
export FAKE_REMOTE_HOME=$W/remote; mkdir -p "$FAKE_REMOTE_HOME"
d=$FAKE_REMOTE_HOME/.cache/bash4humans-ssh
hist=$FAKE_REMOTE_HOME/.cache/bash4humans-ssh.history

session() {   # session INPUT [VAR=VALUE...]: b4h ssh fakehost from the client, INPUT typed there
  local input=$1; shift
  printf '%s\n' "$input" | in_home "$h" env "$@" bash -i -c 'b4h ssh fakehost; echo "status=$?" >"$HOME/ssh-status"' >/dev/null 2>"$W/ssh-err"
  cat "$h/ssh-status"
}
bundle_sha() { sha256sum "$h"/.cache/bash4humans/ssh-bundle-*.tar.gz | cut -d' ' -f1; }
leftovers()  { ls -d "$d".new.* "$d".old 2>/dev/null | wc -l; }

# ---- 1. uploads -------------------------------------------------------------
echo truncate >"$W/corrupt"
st=$(session exit)
[[ $st != status=0 && ! -e $d && $(leftovers) == 0 ]] && grep -q 'upload to fakehost failed' "$W/ssh-err"
check 'empty cache, incomplete upload: fails, leaves nothing (no copy, no stamp)' $? "$st $(cat "$W/ssh-err")"
st=$(session exit)
[[ $st == status=0 && $(cat "$d/.sha") == "$(bundle_sha)" && -r $d/b4h/b4h.bash && $(leftovers) == 0 ]]
check 'retry: uploads, stamps it, starts the session' $? "$st"
good=$(cat "$d/.sha")

echo '# changed after the first upload' >>"$h/.bashrc"; touch -d '+2 seconds' "$h/.bashrc"
for how in other truncate; do
  echo "$how" >"$W/corrupt"
  st=$(session exit)
  [[ $st != status=0 && $(cat "$d/.sha") == "$good" && -r $d/b4h/b4h.bash && $(leftovers) == 0 ]] &&
    ! grep -q 'changed after the first upload' "$d/bashrc"
  check "warm cache, upload spoilt ($how): fails, the last good copy and its stamp stay" $? "$st"
done
st=$(session exit)
[[ $st == status=0 && $(cat "$d/.sha") == "$(bundle_sha)" && $(cat "$d/.sha") != "$good" ]] &&
  grep -q 'changed after the first upload' "$d/bashrc" && [[ $(leftovers) == 0 ]]
check 'warm cache, retry: the new copy replaces the old one' $? "$st"

# ---- 2. history: normal and private sessions --------------------------------
# Each case on a host of its own (a new remote home, a fresh upload), whose
# b4h ssh history already holds old-secret-cmd.
fresh_remote() {   # fresh_remote NAME
  export FAKE_REMOTE_HOME=$W/remote-$1; rm -rf -- "$FAKE_REMOTE_HOME"; mkdir -p "$FAKE_REMOTE_HOME/.cache"
  d=$FAKE_REMOTE_HOME/.cache/bash4humans-ssh hist=$FAKE_REMOTE_HOME/.cache/bash4humans-ssh.history
  printf 'old-secret-cmd\n' >"$hist"; cp "$hist" "$W/hist-before"
  : >"$W/retrieved"; rm -f "$h/ssh-status"
}
probe='history | grep -c "[o]ld-secret-cmd" >"$HOME/saw"; echo %s-marker-cmd; exit'
fresh_remote normal
# shellcheck disable=SC2059  # the probe is the format
st=$(session "$(printf "$probe" normal)" B4H_SSH_RETRIEVE_HISTORY="$W/retrieved")
[[ $st == status=0 && $(cat "$FAKE_REMOTE_HOME/saw") == 1 ]] && grep -q normal-marker-cmd "$hist" &&
  grep -q normal-marker-cmd "$W/retrieved"
check 'normal session: reads, writes and brings back its history (as before)' $? "$st saw=$(cat "$FAKE_REMOTE_HOME/saw")"

private_session() {   # private_session INPUT: b4h private, then b4h ssh fakehost in it
  printf 'b4h ssh fakehost; echo "status=$?" >"$HOME/ssh-status"\n%s\n' "$1" |
    in_home "$h" env B4H_SSH_RETRIEVE_HISTORY="$W/retrieved" bash -i -c 'b4h private' >/dev/null 2>"$W/ssh-err"
  cat "$h/ssh-status"
}
fresh_remote private
# shellcheck disable=SC2059
st=$(private_session "$(printf "$probe" private)")
[[ $st == status=0 && $(cat "$FAKE_REMOTE_HOME/saw") == 0 ]] && cmp -s "$W/hist-before" "$hist" &&
  [[ ! -e $FAKE_REMOTE_HOME/.bash_history ]] && ! grep -q private-marker-cmd "$W/retrieved"
check 'private session: no history read, written, or brought back' $? "$st saw=$(cat "$FAKE_REMOTE_HOME/saw" 2>/dev/null)"

# an rc file that sets HISTFILE itself (it is sent to the host)
echo 'HISTFILE=$HOME/.cache/bash4humans-ssh.history' >>"$h/.bashrc"; touch -d '+4 seconds' "$h/.bashrc"
fresh_remote hostile
# shellcheck disable=SC2059
st=$(private_session "$(printf "$probe" hostile)")
[[ $st == status=0 && $(cat "$FAKE_REMOTE_HOME/saw") == 0 ]] && cmp -s "$W/hist-before" "$hist"
check 'private session, rc file sets HISTFILE: still no history read or written' $? "$st saw=$(cat "$FAKE_REMOTE_HOME/saw" 2>/dev/null)"
fresh_remote normal2
# shellcheck disable=SC2059
st=$(session "$(printf "$probe" normal2)")
grep -q normal2-marker-cmd "$hist"; check 'normal session afterwards: history kept again' $? "$st"

# a host without bash: private refused (no login shell that may keep history)
fresh_remote nobash; touch "$W/nobash"
st=$(private_session 'echo should-not-run')
[[ $st != status=0 ]] && grep -q 'private session (no history) cannot be promised' "$W/ssh-err"
check 'private session, host without bash: refused with a message' $? "$st $(cat "$W/ssh-err")"
rm -f "$W/nobash"

# ---- 3. plain ssh -----------------------------------------------------------
out=$(in_home "$h" bash -i -c 'type -t ssh' </dev/null 2>/dev/null)
[[ $out == file ]]; check 'plain ssh: not wrapped (B4H_SSH_HOSTS empty)' $? "$out"
: >"$FAKE_LOG"
out=$(in_home "$h" env B4H_SSH_HOSTS=fakehost bash -i -c 'b4h private' <<<'ssh fakehost echo remote-hi' 2>/dev/null)
[[ $out == *remote-hi* && $(grep -c . "$FAKE_LOG") == 1 ]] && grep -qx 'ssh echo remote-hi' "$FAKE_LOG"
check 'ssh HOST COMMAND (B4H_SSH_HOSTS, private shell): ssh unchanged, no upload' $? "$out / $(cat "$FAKE_LOG")"

echo
(( fails == 0 )) && echo 'ssh-session: all passed' || echo "ssh-session: $fails FAILED"
(( fails == 0 ))
