#!/usr/bin/env bash
# Exercise the same selector the wizard and prompt use, with sample identities.
set -e
base=$(cd "${BASH_SOURCE[0]%/*}/../.." && pwd)
. "$base/lib/p10k/data.bash"
. "$base/lib/p10k/segments-core.bash"
. "$base/lib/p10k/segments-env.bash"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
mkdir -p "$fixture"/{etc,usr/bin,usr/sbin,usr/lib}
check() {
  local id=$1 expected=$2 os_name=${3-} kernel=${4-Linux}
  printf 'NAME="%s"\nID="%s"\n' "$os_name" "$id" > "$fixture/etc/os-release"
  _p9k_detect_os_icon "$fixture" "$kernel"
  local actual=${icons[$_p9k__ret]}
  [[ ${actual% } == "$expected" ]] || {
    printf 'FAIL %s %s (%s): %s, expected %s\n' "$id" "$os_name" "$kernel" "$actual" "$expected" >&2
    return 1
  }
}

for spacing in true false; do
  _p9k_icons_load nerdfont-v3 "$spacing"
  while read -r id glyph; do
    check "$id" "$glyph"
  done <<'CASES'
cachyos 
opensuse-leap 
opensuse-tumbleweed 
archcraft 
arcolinux 
Deepin 
deepin 
garuda 
hyperbola 
neon 
nobara 
openwrt 
parrot 
pop 
postmarketos 
puppy_s15pup64 
solus 
tails 
trisquel 
zorin 
debian 
arch 
ubuntu 
unknown 
CASES
  check debian  'Loc-OS Linux'
  check debian  'Parrot Security'
  check debian  Puppy
  check ubuntu  'Vanilla OS'
  check ubuntu  VanillaOS
  check ''  '' OpenBSD
  printf 'DISTRIB_ID="MX"\n' > "$fixture/etc/lsb-release"
  check debian 
  rm "$fixture/etc/lsb-release"
  for marker in usr/bin/pveversion usr/sbin/proxmox-backup-manager; do
    touch "$fixture/$marker"
    chmod +x "$fixture/$marker"
    check debian 
    rm "$fixture/$marker"
  done
  touch "$fixture/usr/bin/proxmox-backup-client"
  chmod +x "$fixture/usr/bin/proxmox-backup-client"
  check debian 
done
_p9k_icons_load ascii false
check cachyos "${icons[LINUX_ICON]% }"
check archcraft "${icons[LINUX_ARCH_ICON]% }"
echo 'OS icon mappings passed'
