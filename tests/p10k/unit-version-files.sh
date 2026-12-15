#!/bin/bash
# The pyenv and goenv segments share this reader. Each version file may
# contain several versions, comments, and blank lines.
set -u
root=$(cd -- "$(dirname -- "$0")/../.." && pwd) || exit 1
. "$root/lib/p10k/segments-lang.bash"
dir=$(mktemp -d) || exit 1
trap 'rm -rf -- "$dir"' EXIT
failed=0
for lang in python go; do
  file=$dir/.$lang-version
  for eol in LF CRLF; do
    ending=$'\n'
    [[ $eol == CRLF ]] && ending=$'\r\n'
    printf "%s%s" '# versions' "$ending" "$lang-1.2" "$ending" '' "$ending" "$lang-3.4" "$ending" >"$file" || exit 1
    if _p9k_read_pyenv_like_version_file "$file" "$lang-" && [[ $_p9k__ret == 1.2:3.4 ]]; then
      printf 'PASS %s %s\n' "${file##*/}" "$eol"
    else
      printf 'FAIL %s %s: expected 1.2:3.4, got %q\n' "${file##*/}" "$eol" "$_p9k__ret" >&2
      failed=1
    fi
  done
  printf '%s-1.2\r\n# comment\r\n%s-3.4' "$lang" "$lang" >"$file" || exit 1
  if _p9k_read_pyenv_like_version_file "$file" "$lang-" && [[ $_p9k__ret == 1.2:3.4 ]]; then
    printf 'PASS %s CRLF without final newline\n' "${file##*/}"
  else
    printf 'FAIL %s missing final newline\n' "${file##*/}" >&2
    failed=1
  fi
done
exit "$failed"
