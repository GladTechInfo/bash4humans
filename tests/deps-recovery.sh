#!/bin/bash
# tests/deps-recovery.sh - components through the real start-up and
# `b4h update` paths, in disposable homes with the network stubbed
# (tests/lib/fixture.bash): ble.sh's nightly fallback is kept and not
# downloaded again at every start, is retried on b4h update / a new pin /
# after the cooldown, gives way to a pinned build, and survives a failed
# replacement; an offline first run followed by an online `b4h update`
# fetches what failed, for a release archive (no git), a checkout pinned to
# a tag and a branch from a custom origin. Prints ok/FAIL per case.
# shellcheck disable=SC2319  # the $? after [[ ]] is the result checked
set -u
. "${BASH_SOURCE[0]%/*}/lib/fixture.bash"
fixture_init
fixture_components
fixture_pin "$SRC"
version=$(sed -n 's/^B4H_VERSION=//p' "$SRC/b4h.bash")
printf '  "tag_name": "v%s"\n' "$version" >"$FAKE_NET/latest"

start()   { in_home "$1" bash -i -c "${2:-true}" </dev/null 2>&1; }
stamp()   { cat "$1/.cache/bash4humans/deps/ble.sh/.b4h-version" 2>/dev/null; }
nightly() { grep -c 'ble-nightly' "$FAKE_LOG"; }
pinned()  { sed -n 's/^B4H_BLE_COMMIT=\([0-9a-f]*\).*/\1/p' "$1/.cache/bash4humans/b4h/versions.conf"; }
setconf() { printf '%s\n' "$2" >>"$1/.cache/bash4humans/b4h/versions.conf"; }

# ---- 1. the nightly fallback ------------------------------------------------
h=$(fixture_home nightly)
fixture_install "$h"
pin=$(pinned "$h")
[[ $(stamp "$h") == "nightly $pin "* && -r $h/.cache/bash4humans/deps/ble.sh/ble.sh ]]
check 'pinned build fails (no GitHub): nightly in place, stamped with the pin it stands in for' $? "$(stamp "$h")"
: >"$FAKE_LOG"
for _ in 1 2 3; do start "$h" >/dev/null; done
[[ $(nightly) == 0 && $(grep -c . "$FAKE_LOG") == 0 ]]
check 'three starts: the working nightly is not downloaded (or rebuilt) again' $? "$(cat "$FAKE_LOG")"
out=$(start "$h" 'b4h doctor')
[[ $out == *'unpinned nightly, standing in for the pinned '"${pin:0:7}"* ]]
check 'b4h doctor names the nightly fallback and the pin' $? "$out"

# cooldown passed: one try of the pinned build at start, no download, kept
printf 'nightly %s %s\n' "$pin" "$(( $(date +%s) - 8 * 86400 ))" >"$h/.cache/bash4humans/deps/ble.sh/.b4h-version"
: >"$FAKE_LOG"; start "$h" >/dev/null
grep -q "git fetch.*$pin" "$FAKE_LOG" && [[ $(nightly) == 0 && $(stamp "$h") == "nightly $pin "* ]] &&
  (( $(stamp "$h" | cut -d' ' -f3) > $(date +%s) - 60 ))
check 'after the cooldown: a start tries the pinned build once, keeps the nightly, restarts the clock' $? "$(cat "$FAKE_LOG")"
: >"$FAKE_LOG"; start "$h" >/dev/null
[[ $(grep -c . "$FAKE_LOG") == 0 ]]; check 'and the next start tries nothing' $?

# an old stamp ("nightly", 0.3.10): one try, then quiet
echo nightly >"$h/.cache/bash4humans/deps/ble.sh/.b4h-version"
: >"$FAKE_LOG"; start "$h" >/dev/null; start "$h" >/dev/null
[[ $(grep -c 'git fetch' "$FAKE_LOG") == 1 && $(nightly) == 0 ]]
check 'a stamp from 0.3.10: one try of the pinned build, then quiet' $? "$(cat "$FAKE_LOG")"

# a new pin: tried at the next start
setconf "$h" 'B4H_BLE_COMMIT=0123456789abcdef0123456789abcdef01234567'
: >"$FAKE_LOG"; start "$h" >/dev/null
grep -q 'git fetch.*0123456789abcdef' "$FAKE_LOG" && [[ $(nightly) == 0 && $(stamp "$h") == 'nightly 0123456789abcdef'* ]]
check 'a new pin: the next start tries it, the nightly stays' $? "$(cat "$FAKE_LOG")"

# b4h update: build and nightly both fail -> the working nightly stays
mv "$FAKE_NET/ble-nightly.tar.xz" "$W/nightly-aside"
: >"$FAKE_LOG"; out=$(start "$h" 'b4h update; echo "status=$?"')
[[ $out == *status=0* && $(nightly) == 1 && -r $h/.cache/bash4humans/deps/ble.sh/ble.sh ]] &&
  grep -q '^: >"\$HOME/ble-loaded"' "$h/.cache/bash4humans/deps/ble.sh/ble.sh"
check 'b4h update, no build and no nightly: retries both, keeps the working fallback' $? "$out"
printf 'not an archive' >"$FAKE_NET/ble-nightly.tar.xz"
out=$(start "$h" 'b4h update; echo "status=$?"')
[[ $out == *status=0* ]] && grep -q 'ble-loaded' "$h/.cache/bash4humans/deps/ble.sh/ble.sh"
check 'b4h update, a broken nightly download: the working fallback stays' $? "$out"
mv "$W/nightly-aside" "$FAKE_NET/ble-nightly.tar.xz"

# b4h update with the pinned build possible (a local ble.sh repository)
r=$W/ble-repo; mkdir -p "$r"
printf 'install:\n\tmkdir -p $(INSDIR) && echo ": >\\"$$HOME/ble-pinned\\"" >$(INSDIR)/ble.sh\n' >"$r/Makefile"
git -C "$r" init -q && git -C "$r" add Makefile &&
  git -C "$r" -c user.name=t -c user.email=t@t commit -qm ble && git -C "$r" config uploadpack.allowAnySHA1InWant true
c=$(git -C "$r" rev-parse HEAD)
mkdir -p "$W/bin"; command -v gawk >/dev/null || { printf '#!/bin/sh\nexec awk "$@"\n' >"$W/bin/gawk"; chmod +x "$W/bin/gawk"; }
setconf "$h" "B4H_BLE_REPO=file://$r B4H_BLE_COMMIT=$c"
if command -v make >/dev/null; then
  : >"$FAKE_LOG"; out=$(PATH=$PATH:$W/bin start "$h" 'b4h update; echo "status=$?"')
  [[ $out == *status=0* && $(stamp "$h") == "$c" && $(nightly) == 0 ]] && grep -q 'ble-pinned' "$h/.cache/bash4humans/deps/ble.sh/ble.sh"
  check 'b4h update, the pinned build works: it replaces the nightly' $? "$out $(stamp "$h")"
  : >"$FAKE_LOG"; start "$h" 'b4h doctor' | grep -q 'unpinned nightly'
  [[ $? != 0 && $(grep -c . "$FAKE_LOG") == 0 ]]; check 'then: doctor no longer reports a nightly; starts fetch nothing' $?
else
  check 'b4h update, the pinned build works (needs make)' 1 'make not installed'
fi

# ---- 2. offline first run, then online b4h update ---------------------------
comps='ble.sh fzf bash-completion gitstatus b4h-tool'
all_present() {
  local d=$1/.cache/bash4humans/deps
  [[ -r $d/ble.sh/ble.sh && -x $d/fzf/bin/fzf && -r $d/bash-completion/bash_completion &&
     -r $d/gitstatus/gitstatus.plugin.sh && -x $d/bin/b4h-tool ]] && ! ls "$d"/.failed-* >/dev/null 2>&1
}
offline_first() {   # offline_first HOME: install and start with the network off
  touch "$FAKE_NET/OFFLINE"
  fixture_install "$@"
  local n; n=$(ls "$1"/.cache/bash4humans/deps/.failed-* 2>/dev/null | wc -l)
  : >"$FAKE_LOG"; start "$1" >/dev/null
  rm -f "$FAKE_NET/OFFLINE"
  [[ $n == 5 && $(grep -c . "$FAKE_LOG") == 0 ]]
}

# a release archive: no git at all
h=$(fixture_home archive)
offline_first "$h"; check 'archive, offline first run: all 5 components failed, a start does not retry them' $?
: >"$FAKE_LOG"; out=$(start "$h" 'b4h update; echo "status=$?"')
[[ $out == *'already up to date'*status=0* ]] && all_present "$h"
check "archive: online b4h update fetches every component ($comps)" $? "$out"

# a checkout pinned to a tag: update must neither pull nor move it
o=$W/origin; rm -rf "$o"; cp -r "$SRC" "$o"
git -C "$o" init -q -b main && git -C "$o" add -A && git -C "$o" -c user.name=t -c user.email=t@t commit -qm base &&
  git -C "$o" tag -a v9.9.9 -m t && echo '# later' >>"$o/README.md" &&
  git -C "$o" -c user.name=t -c user.email=t@t commit -qam later
h=$(fixture_home tag)
git clone -q -b v9.9.9 "$o" "$h/.cache/bash4humans/b4h" 2>/dev/null
tagged=$(git -C "$h/.cache/bash4humans/b4h" rev-parse HEAD)
touch "$FAKE_NET/OFFLINE"
in_home "$h" env B4H_UNATTENDED=1 bash "$h/.cache/bash4humans/b4h/install.sh" >"$h.install.log" 2>&1
check 'tag checkout: installer runs offline' $?
grep -q 'keeping custom checkout' "$h.install.log"; check 'tag checkout: installer does not pull it' $?
rm -f "$FAKE_NET/OFFLINE"
: >"$FAKE_LOG"; out=$(start "$h" 'b4h update; echo "status=$?"')
[[ $out == *'keeping custom checkout'*status=0* && $(git -C "$h/.cache/bash4humans/b4h" rev-parse HEAD) == "$tagged" ]] &&
  ! git -C "$h/.cache/bash4humans/b4h" symbolic-ref -q HEAD >/dev/null && ! grep -q '^git pull' "$FAKE_LOG" && all_present "$h"
check 'tag checkout: b4h update keeps the tag (no pull, no switch) and fetches every component' $? "$out"

# A custom origin keeps its branch, even when the branch tracks upstream.
h=$(fixture_home branch)
git clone -q -b main "$o" "$h/.cache/bash4humans/b4h" 2>/dev/null
git -C "$h/.cache/bash4humans/b4h" reset -q --hard HEAD~1
prior=$(git -C "$h/.cache/bash4humans/b4h" rev-parse HEAD)
offline_first "$h" B4H_SOURCE=; check 'branch checkout: offline first run' $?
: >"$FAKE_LOG"; out=$(start "$h" 'b4h update; echo "status=$?"')
[[ $out == *status=0* && $(git -C "$h/.cache/bash4humans/b4h" rev-parse HEAD) == "$prior" ]] && all_present "$h"
check 'branch checkout: b4h update preserves the custom origin and fetches every component' $? "$out"

echo
(( fails == 0 )) && echo 'deps-recovery: all passed' || echo "deps-recovery: $fails FAILED"
(( fails == 0 ))
