# =============================================================================
#  tests/lib/fixture.bash - disposable homes and a fake network for the tests
#  of the installer, start-up, b4h update and b4h ssh (tests/install-hooks.sh,
#  tests/deps-recovery.sh, tests/ssh-session.sh). Sourced; nothing here
#  reaches the network or the real home directory.
#
#    fixture_init          a work directory ($W), stubs first on PATH
#                          (tests/stubs: curl, git, cargo, ssh), FAKE_NET and
#                          FAKE_LOG; $SRC, a copy of this tree without git
#                          (what installs use); removed on exit
#    fixture_home NAME     a new empty home: prints its path
#    fixture_components    fake fzf, bash-completion, gitstatus, b4h-tool and
#                          ble.sh nightly archives in $FAKE_NET, and in
#                          $W/pins the versions.conf lines that pin them
#    fixture_pin ROOT      appends those lines to ROOT/versions.conf (a copy)
#    fixture_install HOME [VAR=VALUE...]  install.sh, unattended, from $SRC
#    in_home HOME CMD...   CMD with HOME (and XDG dirs) pointed at HOME
#    check NAME STATUS     prints "ok    NAME" or "FAIL  NAME"
# =============================================================================

ROOT=$(cd "${BASH_SOURCE[0]%/*}/../.." && pwd)
fails=0

check() {   # check NAME STATUS [DETAIL]
  if [[ $2 == 0 ]]; then echo "ok    $1"; else echo "FAIL  $1${3:+ ($3)}"; fails=$((fails + 1)); fi
}

fixture_init() {
  W=$(mktemp -d) || exit 1
  # shellcheck disable=SC2064  # $W now, on purpose
  trap "rm -rf -- '$W'" EXIT
  REAL_GIT=$(type -P git) || { echo 'FAIL  git is needed for the tests'; exit 1; }
  export REAL_GIT
  # the fixtures' own commits and tags: an identity of their own (a CI
  # runner has none, and this machine's must not end up in them)
  export GIT_AUTHOR_NAME=b4h-test GIT_AUTHOR_EMAIL=b4h-test@example.invalid
  export GIT_COMMITTER_NAME=b4h-test GIT_COMMITTER_EMAIL=b4h-test@example.invalid
  chmod +x "$ROOT"/tests/stubs/*
  export PATH=$ROOT/tests/stubs:$PATH
  export FAKE_NET=$W/net FAKE_LOG=$W/net.log
  mkdir -p "$FAKE_NET"; : >"$FAKE_LOG"
  SRC=$W/src; mkdir -p "$SRC"
  tar -C "$ROOT" --exclude=./.git --exclude='./tools/*/target' -cf - . | tar -C "$SRC" -xf -
  # the tests' shells: no wizard, no terminal tricks, a fixed terminal type
  export B4H_WIZARD=no TERM=xterm-256color
  unset B4H_DISABLE B4H_OFFLINE B4H_PRIVATE B4H_HOME B4H_SOURCE B4H_BASHRC B4H_UNATTENDED HISTFILE
}

fixture_home() {
  local h=$W/home-$1
  rm -rf -- "$h"; mkdir -p -- "$h"
  printf '%s\n' "$h"
}

in_home() {   # in_home HOME CMD...
  local h=$1; shift
  HOME=$h XDG_CONFIG_HOME=$h/.config XDG_DATA_HOME=$h/.local/share XDG_CACHE_HOME=$h/.cache \
    XDG_STATE_HOME=$h/.local/state "$@"
}

# An install the way a script runs it: unattended, from the copy of this tree.
fixture_install() {   # fixture_install HOME [VAR=VALUE...]
  local h=$1; shift
  in_home "$h" env B4H_UNATTENDED=1 B4H_SOURCE="$SRC" "$@" bash "$ROOT/install.sh" >"$h.install.log" 2>&1
}

# Fake components, each the smallest thing that start-up accepts.
fixture_components() {
  local c=$W/components arch
  rm -rf -- "$c"; mkdir -p -- "$c"
  case $(uname -m) in x86_64|amd64) arch=amd64 ;; aarch64|arm64) arch=arm64 ;; *) arch=amd64 ;; esac
  # fzf: a script that reports a version (and prints nothing for --bash)
  printf '#!/bin/sh\n[ "$1" = --version ] && echo "0.75.0 (fixture)"\nexit 0\n' >"$c/fzf"; chmod +x "$c/fzf"
  tar -C "$c" -czf "$FAKE_NET/fzf-0.75.0-linux_$arch.tar.gz" fzf
  # bash-completion: defines its version only
  mkdir -p "$c/bash-completion-2.18.0"
  printf 'BASH_COMPLETION_VERSINFO=(2 18 0)\n' >"$c/bash-completion-2.18.0/bash_completion"
  tar -C "$c" -cJf "$FAKE_NET/bash-completion-2.18.0.tar.xz" bash-completion-2.18.0
  # gitstatus: a plugin file and an installer that does nothing
  mkdir -p "$c/gitstatus-1.5.5"
  : >"$c/gitstatus-1.5.5/gitstatus.plugin.sh"; printf '#!/bin/sh\nexit 0\n' >"$c/gitstatus-1.5.5/install"
  tar -C "$c" -czf "$FAKE_NET/v1.5.5.tar.gz" gitstatus-1.5.5
  # b4h-tool: a script that reports a version, and the release's SHA256SUMS
  printf '#!/bin/sh\necho "b4h-tool fixture"\n' >"$FAKE_NET/b4h-tool-linux-$arch"
  (cd "$FAKE_NET" && sha256sum "b4h-tool-linux-$arch" >SHA256SUMS)
  # ble.sh nightly: a ble.sh that only notes that it was loaded (it sets no
  # BLE_VERSION, so bash4humans goes on with readline)
  mkdir -p "$c/ble-nightly"
  printf ': >"$HOME/ble-loaded"\n' >"$c/ble-nightly/ble.sh"
  tar -C "$c" -cJf "$FAKE_NET/ble-nightly.tar.xz" ble-nightly
  {
    echo "B4H_FZF_SHA256_$arch=$(sha256sum <"$FAKE_NET/fzf-0.75.0-linux_$arch.tar.gz" | cut -d' ' -f1)"
    echo "B4H_BASHCOMP_SHA256=$(sha256sum <"$FAKE_NET/bash-completion-2.18.0.tar.xz" | cut -d' ' -f1)"
    echo "B4H_GITSTATUS_SHA256=$(sha256sum <"$FAKE_NET/v1.5.5.tar.gz" | cut -d' ' -f1)"
    echo "B4H_TOOL_SHA256_$arch="
    echo 'B4H_FZF_VERSION=0.75.0 B4H_BASHCOMP_VERSION=2.18.0 B4H_GITSTATUS_VERSION=1.5.5'
  } >"$W/pins"
}

fixture_pin() {   # fixture_pin ROOT: the copy of bash4humans to pin to the fixtures
  { printf '\n# tests/lib/fixture.bash\n'; cat -- "$W/pins"; } >>"$1/versions.conf"
}
