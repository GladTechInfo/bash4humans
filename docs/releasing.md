# Making a release

A release is a tag `vX.Y.Z`. Pushing it runs `.github/workflows/release.yml`,
which builds the static `b4h-tool` for x86_64 and aarch64 Linux and publishes
the release that the installer downloads from:
`b4h-tool-linux-amd64`, `b4h-tool-linux-arm64`, `SHA256SUMS` and
`THIRD-PARTY-LICENSES.txt`.

bash4humans and b4h-tool share one version number. The workflow stops unless
the tag equals all three of:

- `B4H_VERSION` in `b4h.bash`
- `version` in `tools/b4h-tool/Cargo.toml` (then `cargo build` to update `Cargo.lock`)
- `B4H_TOOL_VERSION` in `versions.conf`

## Verify a release without publishing

In GitHub Actions, select **release**, choose **Run workflow**, select the
branch to check and run it. To start the same check on `main` from a checkout,
use the GitHub CLI.

```bash
gh workflow run release.yml --ref main
```

This starts a GitHub-hosted job. It checks that the three source versions
agree, runs Rust tests and builds both static binaries. The runner refreshes
its APT index before installing QEMU, then runs the amd64 binary natively
and the arm64 binary under QEMU. It generates checksums and licence text
in the runner's temporary directory.

Check the selected commit in Actions. Both binaries should print the expected
version, the job should pass and **publish** should be skipped. Manual runs
never create tags or publish assets, even when dispatched against a tag.
Only a push of a matching version tag can publish a release.

## Reproduce the release binaries

Use a clean checkout of the same commit on x86_64 Linux. Install rustup,
a C linker, jq, file, GNU coreutils and qemu-aarch64. The GitHub comparison
also uses the authenticated GitHub CLI. Run these commands from the repository
root. The first command creates a temporary directory. The build installs
the pinned official Rust toolchain and both musl targets through rustup,
downloads the locked crates and writes the four release files to a new
directory. It leaves the system compiler and the user's Cargo cache alone.

```bash
work=$(mktemp -d)
tools/build-release.sh "$work/local"
tools/verify-release.sh "$work/local"
```

CI builds twice with separate dependency and target directories. The release
workflow uses the same scripts. A manual run retains the four files as the
**verification** artefact for one day. To compare a successful manual run,
replace RUN_ID with its numeric Actions run ID. Check that the first two
commands print the same commit before downloading the artefact.

```bash
git rev-parse HEAD
gh run view RUN_ID --json headSha --jq .headSha
gh run download RUN_ID --name verification --dir "$work/github"
tools/verify-release.sh "$work/local" "$work/github"
```

The verifier checks each SHA-256 manifest, scans for host paths and compares
both binaries, the manifest and the licence text byte for byte. It executes
only the local binaries, using QEMU for arm64. Expect the identical-build
message and the same version twice. A failure exits with a non-zero status.
On a mismatch, compare the compiler and LLVM versions in the logs, then use
`cmp`, `readelf -SW` and `strings` to locate the differing data.

The release pin in `tools/release/rust-toolchain.toml` is scoped to release
builds. Update the pin and rerun both checks before adopting a new compiler.
The compiler wrapper maps dependency paths to `/cargo` and the build tree
to `/build/bash4humans`. Passing variable paths through `RUSTFLAGS` can
change the result even when the final paths look identical.

Compare builds made with the same procedure. The original v0.3.15 binaries
predate path remapping and retain their published checksums.

## Steps

1. Run the checks that CI cannot (they need zsh and Powerlevel10k; see
   `tests/README.md`): `tests/p10k/all.sh` and `tests/p10k/wizard.sh`.
2. Set the three version numbers to X.Y.Z and empty the two pins
   `B4H_TOOL_SHA256_amd64` / `_arm64` in `versions.conf` (the new binaries
   do not exist yet; until they are pinned, the installer checks a download
   against the release's `SHA256SUMS`). Commit, push, wait for CI.
3. `git tag -a vX.Y.Z -m 'bash4humans X.Y.Z' && git push origin vX.Y.Z`
4. When the release workflow has finished, copy the two SHA-256 sums from the
   release's `SHA256SUMS` into `B4H_TOOL_SHA256_amd64` / `_arm64` in
   `versions.conf`, commit and push. From then on a download must match the
   sum in the repository, not only the one next to the binary.

Between steps 3 and 4 a new install finds no binary for a moment and builds
b4h-tool with cargo if it can (or goes without it: b4h-tool is optional).

## Upstream pins

`versions.conf` pins ble.sh (a commit), fzf, bash-completion and gitstatus
(versions with SHA-256 sums). To move one: change the line, check the sum
against the upstream release, run the checks above. `b4h update` on an
installed copy fetches what changed.
