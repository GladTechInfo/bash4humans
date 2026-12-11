#!/bin/bash
# Exercise the real cache writer and startup reader on a pseudo-terminal.
set -e
root=$(cd -- "$(dirname -- "$0")/../.." && pwd)
if [[ ${1-} == render ]]; then
  unset SSH_CLIENT SSH_TTY SSH_CONNECTION
  . "$root/lib/p10k/core.bash"
  . "$root/lib/p10k/instant.bash"
  . "$root/lib/p10k/instant-show.bash"
  _p9k_instant_dir=$HOME/cache
  _p9k__prompt_idx=2
  COLUMNS=80
  # Two placeholders of the same width as the expected meridiem. Make both
  # substitutions visible even if the saved and current hour are the same.
  _p9k_ip_render() {
    local IFS=$'\x1f'
    local -a fields=("$TERM" "$COLUMNS" quiet 0 '' 'clock=xx date=yy' '' '' 16 0 xx %p yy %p -1 1)
    printf '%s' "${fields[*]}"
  }
  _p9k_strftime '%p'
  printf 'normal=%s\n' "$_p9k__ret"
  if [[ $2 == save ]]; then _p9k_dump_instant_prompt || exit 1; fi
  _p9k_instant_prompt_show || exit 1
  _p9k_instant_prompt_pause
  printf '\nactive=%d\n' "$_p9k__ip_active"
  exit
fi

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/home"
if ! LC_ALL=C locale -a | grep -Eix 'en_GB\.utf-?8' >/dev/null; then
  mkdir "$work/locales"
  localedef --no-archive -i en_GB -f UTF-8 "$work/locales/en_GB.UTF-8"
  export LOCPATH=$work/locales
fi
export HOME=$work/home TERM=xterm HISTFILE=/dev/null TEST_SCRIPT=$root/tests/p10k/unit-time-locale.sh
check() {
  local name=$1 all=$2 time=$3 lang=$4 action=$5 expected=$6
  LC_ALL=$all LC_TIME=$time LANG=$lang ACTION=$action script -qefc \
    'exec bash --noprofile --norc -i "$TEST_SCRIPT" render "$ACTION"' /dev/null </dev/null >"$work/screen"
  grep -Eq "normal=$expected" "$work/screen"
  if [[ $action == miss ]]; then
    grep -q 'active=0' "$work/screen"
    ! grep -q 'clock=' "$work/screen" || return 1
  else
    grep -Eq "clock=$expected date=$expected" "$work/screen"
    grep -q 'active=2' "$work/screen"
  fi
  echo "PASS $name"
}
check 'C locale' '' C C save '(AM|PM)'
check 'British locale misses C cache' '' en_GB.UTF-8 C miss '(am|pm)'
check 'LC_TIME overrides LANG' '' en_GB.UTF-8 C save '(am|pm)'
check 'LANG selects British cache' '' '' en_GB.UTF-8 show '(am|pm)'
check 'LC_ALL overrides LC_TIME' C en_GB.UTF-8 en_GB.UTF-8 show '(AM|PM)'
