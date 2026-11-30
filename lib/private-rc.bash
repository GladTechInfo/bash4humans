# =============================================================================
#  lib/private-rc.bash - the rc file of a `b4h ssh` session started from
#  `b4h private`: on the host, no history is read, written or shared.
#
#  HISTFILE is fixed to /dev/null *before* the rc file sent along runs, and
#  made read-only, so nothing in it (or in bash4humans) can point it at a real
#  file again; bash reads and writes its history file only after the rc files,
#  so it never sees one. Works whatever bash version the host has, with or
#  without bash4humans loading there. (A line in your rc file that sets
#  HISTFILE reports "readonly variable" in such a session; that is this.)
# =============================================================================

HISTFILE=/dev/null
readonly HISTFILE
export B4H_PRIVATE=1
# shellcheck source=/dev/null
[[ -r ${B4H_HOME-}/bashrc ]] && . "$B4H_HOME/bashrc"
