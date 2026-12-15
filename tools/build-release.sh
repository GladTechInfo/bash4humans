#!/usr/bin/env bash
# Build in a fresh directory with the pinned official Rust distribution.
set -euo pipefail
[[ $# == 1 ]] || { echo "usage: $0 NEW_OUTPUT_DIRECTORY" >&2; exit 2; }
out=$(realpath -m -- "$1")
mkdir -- "$out"
tools=$(cd -- "$(dirname -- "$0")" && pwd -P)
cd "$tools/release"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
work=$(realpath "$work")
# Avoid inheriting a developer's compiler, Cargo profile or target flags.
unset RUSTUP_TOOLCHAIN
pin=$(sed -n 's/^channel = "\(.*\)"/\1/p' rust-toolchain.toml)
[[ $pin =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
rustup toolchain install "$pin" --profile minimal --no-self-update \
  --target x86_64-unknown-linux-musl,aarch64-unknown-linux-musl
compiler=$(rustup which --toolchain "$pin" rustc)
bin=${compiler%/*}
release_env() {
  env -i HOME="$HOME" PATH="$bin:$PATH" LC_ALL=C \
    CARGO_HOME="$work/cargo" CARGO_TARGET_DIR="$work/target" \
    RUSTC_WRAPPER="$tools/remap-rustc.sh" B4H_BUILD_ROOT="$work" \
    CARGO_TARGET_X86_64_UNKNOWN_LINUX_MUSL_LINKER=rust-lld \
    CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_LINKER=rust-lld "$@"
}
# Keep parent .cargo/config files out of the build as well.
cd "$tools/b4h-tool"
cp -R Cargo.toml Cargo.lock src "$work/"
cd "$work"
release_env rustc -vV
release_env cargo -V
release_env cargo fetch --locked
release_env cargo test --frozen
release_env cargo build --frozen --release --target x86_64-unknown-linux-musl --target aarch64-unknown-linux-musl
cp target/x86_64-unknown-linux-musl/release/b4h-tool "$out/b4h-tool-linux-amd64"
cp target/aarch64-unknown-linux-musl/release/b4h-tool "$out/b4h-tool-linux-arm64"
release_env "$tools/third-party-licenses.sh" >"$out/THIRD-PARTY-LICENSES.txt"
cd "$out"
sha256sum b4h-tool-linux-amd64 b4h-tool-linux-arm64 >SHA256SUMS
cat SHA256SUMS
