#!/usr/bin/env bash
# Cargo hashes RUSTFLAGS into crate metadata. Keep machine-specific paths
# outside those flags by supplying the mappings directly to rustc.
set -eu
exec "$@" \
  --remap-path-prefix="$B4H_BUILD_ROOT=/build/bash4humans" \
  --remap-path-prefix="$CARGO_HOME=/cargo"
