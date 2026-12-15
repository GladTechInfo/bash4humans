#!/usr/bin/env bash
# Compare an optional independent build before executing the local binaries.
set -euo pipefail
[[ $# == 1 || $# == 2 ]] || { echo "usage: $0 LOCAL_BUILD [SECOND_BUILD]" >&2; exit 2; }
root=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
version=$(sed -n 's/^B4H_VERSION=//p' "$root/b4h.bash")
[[ -n $version ]]
export LC_ALL=C
for dir in "$@"; do
  (
    cd "$dir"
    sha256sum b4h-tool-linux-amd64 b4h-tool-linux-arm64 | diff -u SHA256SUMS -
    grep -q 'Permission is hereby granted' THIRD-PARTY-LICENSES.txt
    for bin in b4h-tool-linux-amd64 b4h-tool-linux-arm64; do
      if grep -aFq -e '/home/' -e '/root/' -e '/tmp/' -e '/Users/' \
          -e "$HOME/" -e "$root/" -e '/.cargo/' -e '/.rustup/' "$bin"; then
        echo "$bin contains a local build path" >&2
        exit 1
      fi
    done
  )
done
if [[ $# == 2 ]]; then
  for f in b4h-tool-linux-amd64 b4h-tool-linux-arm64 SHA256SUMS THIRD-PARTY-LICENSES.txt; do
    cmp "$1/$f" "$2/$f"
  done
  echo "Both builds are byte-identical."
fi
file "$1"/b4h-tool-linux-*
"$1/b4h-tool-linux-amd64" --version | grep -Fx "b4h-tool $version"
qemu-aarch64 "$1/b4h-tool-linux-arm64" --version | grep -Fx "b4h-tool $version"
