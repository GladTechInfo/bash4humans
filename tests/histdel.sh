#!/bin/bash
# Interactive regression with disposable homes, histories and editor caches.
set -eu
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
ble=${B4H_TEST_BLE:-$HOME/.cache/bash4humans/deps/ble.sh}
. "$root/versions.conf"
[[ $(<"$ble/.b4h-version") == "$B4H_BLE_COMMIT" ]] || { echo 'Pinned ble.sh required' >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cp -R -- "$ble" "$work/ble"
for editor in readline ble; do
  home=$work/$editor
  mkdir -p "$home"
  cat >"$home/rc" <<'RC'
HISTCONTROL=ignorespace
source "$ROOT/lib/fish.bash"
if [[ $EDITOR == ble ]]; then
  source "$BLE/ble.sh" --norc --attach=none && ble-attach
fi
RC
  cat >"$home/check" <<'CHECK'
(
  set -eu
  [[ $EDITOR != ble || ${BLE_VERSION-} == *+"${PIN:0:7}"* ]]
  HISTFILE=$HOME/fixture
  cat >"$HISTFILE" <<'HISTORY'
echo unstamped
#100
echo needle
#101
echo needle
#102
for x in a; do
  echo needle
done
#103
echo histdel needle
#104
echo literal\ntext
#105
echo literal
text
#106
eval -- $'echo encoded\nword'
HISTORY
  cp -- "$HISTFILE" "$HOME/original"
  preview() {
    local status=0
    histdel "$1" </dev/null >"$HOME/output" 2>"$HOME/error" || status=$?
    [[ $status == 1 ]] && grep -q 'deletion refused' "$HOME/error" || exit 1
  }
  preview needle
  diff -u - "$HOME/output" <<'EXPECTED'
  [1] echo needle
  [2] echo needle
  [3] for x in a; do
      echo needle
    done
  [4] echo histdel needle
EXPECTED
  preview 'literal\ntext'
  diff -u - "$HOME/output" <<< '  [1] echo literal\ntext'
  preview $'literal\ntext'
  diff -u - "$HOME/output" <<< $'  [1] echo literal\n    text'
  preview $'encoded\nword'
  if [[ $EDITOR == ble ]]; then
    diff -u - "$HOME/output" <<< $'  [1] echo encoded\n    word'
  else
    grep -qx 'histdel: no matching saved entries' "$HOME/output"
  fi
  cmp "$HOME/original" "$HISTFILE"
  # Append from a separate Bash process while the preview has the file open.
  # Refusal eliminates both the confirmation window and the rewrite.
  awk() {
    HISTFILE="$HISTFILE" bash --noprofile --norc -c '
      HISTTIMEFORMAT="%s "
      history -s "echo needle from peer"
      history -s "echo unrelated from peer"
      history -a "$HISTFILE"
    ' && cp -- "$HISTFILE" "$HOME/after-peer" && command awk "$@"
  }
  preview needle
  grep -qx 'echo needle from peer' "$HOME/after-peer"
  grep -qx 'echo unrelated from peer' "$HOME/after-peer"
  cmp "$HOME/after-peer" "$HISTFILE"
  unset -f awk
  chmod 400 "$HISTFILE"
  preview needle
  cmp "$HOME/after-peer" "$HISTFILE"
  touch "$HOME/passed"
)
CHECK
  env -i PATH="$PATH" HOME="$home" ROOT="$root" EDITOR="$editor" PIN="$B4H_BLE_COMMIT" \
    BLE="$work/ble" B4H_TEST_DIR="$home" bash "$root/tests/drive.sh" "$home/rc" ' source "$HOME/check"\r'
  [[ -f $home/passed ]] || { cat "$home/typescript" >&2; exit 1; }
  echo "PASS histdel ($editor)"
done
