#!/bin/bash
# Simulate gitstatusd on private descriptors without starting a daemon.
set -u
root=$(cd -- "$(dirname -- "$0")/../.." && pwd) || exit 1
. "$root/lib/p10k/segments-vcs.bash"
fail() { echo "FAIL $*" >&2; exit 1; }
tmp=$(mktemp -d) || exit 1
trap 'rm -rf -- "$tmp"' EXIT
unset GIT_DIR
GITSTATUS_DAEMON_PID=$$
exec {_GITSTATUS_REQ_FD}>"$tmp/requests"
for sep in $'\x1e' $'\x1f'; do
  _p9k_gs_query "/repo$sep" 0 0 || fail directory
  [[ $VCS_STATUS_RESULT == norepo-sync ]] || fail directory
  GIT_DIR="repo$sep" _p9k_gs_query /repo 0 0 || fail GIT_DIR
  [[ $VCS_STATUS_RESULT == norepo-sync ]] || fail GIT_DIR
  if _p9k_gs_query /repo 0 0 "_p9k_vcs_resume 0$sep"; then fail separator; fi
done
if _p9k_gs_query /repo 0 0 'called=bad'; then fail callback; fi
[[ ! -s $tmp/requests && $_p9k__gs_inflight == 0 ]] || fail 'unexpected request'
called=
_p9k_vcs_resume() { called=$1; }
reply() {
  exec {_GITSTATUS_RESP_FD}< <(printf '%s\x1f0\x1e' "old $1")
  _p9k_gs_response -1 ''
}
if reply 'called=bad'; then fail 'accepted unknown callback'; fi
[[ -z $called ]] || fail 'executed unknown callback'
for mode in 0 1; do
  _p9k_gs_query /repo 0 0 "_p9k_vcs_resume $mode" || fail send
  [[ $VCS_STATUS_RESULT == tout && $_p9k__gs_inflight == 1 ]] || fail pending
  reply "_p9k_vcs_resume $mode" || fail reply
  [[ $called == "$mode" && $_p9k__gs_inflight == 0 ]] || fail dispatch
done
echo 'PASS gitstatus directory and callback validation'
# A synthetic synchronous reply with all four change counts set to one.
for spec in '9 10 1' '10 10 1' '11 10 -1' '11 -1 1'; do
  read -r size _POWERLEVEL9K_VCS_MAX_INDEX_SIZE_DIRTY expected <<<"$spec"
  exec {_GITSTATUS_RESP_FD}< <(
    printf '%s\x1f' 'id ' 1 /repo hash branch remote name url action "$size" 1 1 1 1
    printf '\x1e'
  )
  _p9k_gs_response -1 id || fail response
  [[ $VCS_STATUS_RESULT == ok-sync && $VCS_STATUS_HAS_STAGED == 1 &&
     $VCS_STATUS_HAS_UNSTAGED == "$expected" && $VCS_STATUS_HAS_UNTRACKED == "$expected" &&
     $VCS_STATUS_HAS_CONFLICTED == "$expected" ]] || fail "threshold $spec"
done
echo 'PASS gitstatus index thresholds'
