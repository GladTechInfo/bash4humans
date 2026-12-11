#!/usr/bin/env bash
# Exercise both public entry points without a terminal or network access.
set -eu -o pipefail
. "${BASH_SOURCE[0]%/*}/lib/fixture.bash"
fixture_init
fixture_components
fixture_pin "$SRC"
repo=$W/upstream
cp -R "$SRC" "$repo"
git -C "$repo" init -q -b main
for version in 1.0.0 1.1.0; do
  sed -i "s/^B4H_VERSION=.*/B4H_VERSION=$version/" "$repo/b4h.bash"
  git -C "$repo" add -A
  git -C "$repo" commit -qm "$version"
  git -C "$repo" tag "v$version"
  git -C "$repo" archive --prefix=release/ --format=tar.gz -o "$FAKE_NET/v$version.tar.gz" HEAD
done
printf '  "tag_name": "v1.1.0"\n' >"$FAKE_NET/latest"
echo ahead >>"$repo/README.md"
git -C "$repo" commit -qam 'unreleased change'
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0="url.file://$repo.insteadOf"
export GIT_CONFIG_VALUE_0=https://github.com/GladTechInfo/bash4humans.git

for layout in archive main tag; do
  for entry in installer command; do
    h=$(fixture_home "$layout-$entry")
    root=$h/.cache/bash4humans/b4h
    mkdir -p "$root" "$h/.config/bash4humans"
    if [[ $layout == archive ]]; then
      tar -xzf "$FAKE_NET/v1.0.0.tar.gz" --strip-components=1 -C "$root"
    else
      git clone -q https://github.com/GladTechInfo/bash4humans.git "$root"
      if [[ $layout == tag ]]; then git -C "$root" checkout -q --detach v1.0.0
      else git -C "$root" reset -q --hard v1.0.0
      fi
    fi
    printf '. "$HOME/.cache/bash4humans/b4h/b4h.bash"\n' >"$h/.bashrc"
    touch "$h/.bash_profile" "$h/.config/bash4humans/p10k.bash"
    config() { sha256sum "$h/.bashrc" "$h/.bash_profile" "$h/.config/bash4humans/p10k.bash"; }
    before=$(config)
    update() {
      if [[ $entry == installer ]]; then in_home "$h" bash -c "$(cat "$ROOT/install.sh")"
      else in_home "$h" bash -i -c 'b4h update'
      fi </dev/null >"$W/log" 2>&1
    }
    touch "$FAKE_NET/OFFLINE"
    if update; then exit 1; fi
    rm "$FAKE_NET/OFFLINE"
    grep -q '^B4H_VERSION=1.0.0$' "$root/b4h.bash"
    if [[ $layout == archive ]]; then
      mv "$FAKE_NET/v1.1.0.tar.gz" "$W/as-original"
      printf 'truncated archive' >"$FAKE_NET/v1.1.0.tar.gz"
      if update; then exit 1; fi
      mv "$W/as-original" "$FAKE_NET/v1.1.0.tar.gz"
      grep -q '^B4H_VERSION=1.0.0$' "$root/b4h.bash"
    fi
    echo mine >>"$root/README.md"
    if update; then exit 1; fi
    grep -Fxq mine "$root/README.md"
    sed -i '$d' "$root/README.md"
    update || { cat "$W/log"; exit 1; }
    grep -q 'updated v1.0.0 to v1.1.0' "$W/log"
    grep -q '^B4H_VERSION=1.1.0$' "$root/b4h.bash"
    ! grep -Fxq ahead "$root/README.md" || exit 1
    update
    grep -q 'already up to date' "$W/log"
    [[ $(config) == "$before" ]]
    echo "ok    $entry: $layout upgrade, repeat, offline failure, local edits and configuration"
  done
done
h=$(fixture_home new)
in_home "$h" env B4H_UNATTENDED=1 bash "$ROOT/install.sh" >"$W/log" 2>&1
grep -q '^B4H_VERSION=1.1.0$' "$h/.cache/bash4humans/b4h/b4h.bash"
grep -q '^# >>> bash4humans >>>' "$h/.bashrc"
echo 'ok    fresh installer selects the release and configures the shell'
