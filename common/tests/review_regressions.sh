#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT
fail() { echo "Review regression failed: $*" >&2; exit 1; }
TIME() { :; }

# A user script error must survive a subsequent successful feeds command.
mkdir -p "$WORK_DIR/diy/scripts"
printf '#!/bin/bash\nexit 47\n' > "$WORK_DIR/diy/diy.sh"
printf '#!/bin/bash\nexit 0\n' > "$WORK_DIR/diy/scripts/feeds"
chmod +x "$WORK_DIR/diy/diy.sh" "$WORK_DIR/diy/scripts/feeds"
set +e
HOME_PATH="$WORK_DIR/diy" DIY_PT1_SH="$WORK_DIR/diy/diy.sh" \
  bash "$ROOT_DIR/common/common.sh" Diy_menu2
rc=$?
set -e
[[ "$rc" == 47 ]] || fail "DIY failure was swallowed (rc=$rc)"

source "$ROOT_DIR/common/lib/options.sh"
HOME_PATH="$WORK_DIR/options"
mkdir -p "$HOME_PATH"
printf 'CONFIG_PACKAGE_firewall4=y\nCONFIG_PACKAGE_docker=y\nCONFIG_PACKAGE_dockerd=y\n' > "$HOME_PATH/.config"
cp "$HOME_PATH/.config" "$WORK_DIR/original.config"
unset Enable_FW4
apply_firewall_selection
cmp -s "$HOME_PATH/.config" "$WORK_DIR/original.config" || fail 'auto firewall changed config'
Enable_FW4=fw4
if apply_firewall_selection; then fail 'unsupported firewall was accepted'; fi
mkdir -p "$HOME_PATH/package/network/config/firewall4"
touch "$HOME_PATH/package/network/config/firewall4/Makefile"
apply_firewall_selection
grep -qx 'CONFIG_PACKAGE_firewall4=y' "$HOME_PATH/.config"
grep -qx '# CONFIG_PACKAGE_firewall is not set' "$HOME_PATH/.config"

SOURCE_CODE=IMMORTALWRT REPO_BRANCH=openwrt-25.12 SIDE_ROUTER_IPV6=false
Enable_IPV4_function=1 Enable_IPV6_function=0 Create_Ipv6_Lan=0
apply_network_packages
grep -qx '# CONFIG_IPV6 is not set' "$HOME_PATH/.config" || fail '25.12 IPv4 mode enabled IPv6'
Enable_IPV6_function=1
[[ "$(resolve_network_mode)" == ipv6 ]] || fail 'IPv6 priority was lost'
apply_network_packages
grep -qx 'CONFIG_IPV6=y' "$HOME_PATH/.config"
SOURCE_CODE=COOLSNOWWOLF SIDE_ROUTER_IPV6=true
[[ "$(resolve_network_mode)" == lede-side-router ]]
SOURCE_CODE=IMMORTALWRT SIDE_ROUTER_IPV6=false
Enable_IPV4_function=0 Enable_IPV6_function=0
cp "$HOME_PATH/.config" "$WORK_DIR/auto.config"
apply_network_packages
cmp -s "$HOME_PATH/.config" "$WORK_DIR/auto.config" || fail 'auto networking changed config'

printf 'root:preserved:0:0:99999:7:::\nadmin:preserved:0:0:99999:7:::\n' > "$WORK_DIR/shadow"
cp "$WORK_DIR/shadow" "$WORK_DIR/original.shadow"
Password_free_login=0 apply_password_policy "$WORK_DIR/shadow"
cmp -s "$WORK_DIR/shadow" "$WORK_DIR/original.shadow" || fail 'disabled password policy erased password'
Password_free_login=1 apply_password_policy "$WORK_DIR/shadow"
grep -q '^root::' "$WORK_DIR/shadow"

source "$ROOT_DIR/common/lib/feeds.sh"
SOURCE_CODE=TEST REPO_BRANCH=master
HOME_PATH="$WORK_DIR/feed"
mkdir -p "$HOME_PATH/feeds/packages/net/mosdns" "$HOME_PATH/feeds/datout" "$HOME_PATH/package"
touch "$HOME_PATH/feeds/packages/net/mosdns/Makefile"
prefer_datout_feed_packages
[[ -f "$HOME_PATH/feeds/packages/net/mosdns/Makefile" ]] || fail 'upstream fallback removed'
mkdir -p "$HOME_PATH/feeds/datout/mosdns"
touch "$HOME_PATH/feeds/datout/mosdns/Makefile"
prefer_datout_feed_packages
[[ ! -e "$HOME_PATH/feeds/packages/net/mosdns" ]] || fail 'duplicate package was not removed'
[[ -f "$HOME_PATH/feeds/datout/mosdns/Makefile" ]]

# Product bytes must not change during naming/collection.
source "$ROOT_DIR/common/lib/firmware.sh"
HOME_PATH="$WORK_DIR/firmware"
FIRMWARE_PATH="$HOME_PATH/bin/targets/test/generic"
mkdir -p "$FIRMWARE_PATH"
printf '\0header-immortalwrt-payload\0' > "$FIRMWARE_PATH/immortalwrt-test.bin"
cp "$FIRMWARE_PATH/immortalwrt-test.bin" "$WORK_DIR/original.bin"
UPDATE_FIRMWARE_ONLINE=false CLEAR_PATH="$WORK_DIR/clear" TARGET_BOARD=test
GUJIAN_DATE=01.01 SOURCE=Immortalwrt LUCI_EDITION=24.10 LINUX_KERNEL=6.6
GITHUB_ENV="$WORK_DIR/env"
: > "$CLEAR_PATH"
Diy_firmware
cmp -s "$WORK_DIR/original.bin" "$FIRMWARE_PATH/01.01-Immortalwrt-24.10-6.6-test.bin" || fail 'firmware bytes changed'
FIRMWARE_PATH="$FIRMWARE_PATH" bash "$ROOT_DIR/common/custom/verify_artifacts.sh"
(cd "$FIRMWARE_PATH" && sha256sum -c sha256sums)

# ESXi is optional; when selected it chooses squashfs rather than globbing all EFI formats.
printf 'CONFIG_TARGET_x86_64=y\n' > "$HOME_PATH/.config"
HOME_PATH="$HOME_PATH" FIRMWARE_PATH="$FIRMWARE_PATH" GENERATE_ESXI_VMDK=false \
  bash "$ROOT_DIR/common/custom/esxi_vmdk.sh"
printf 'fixture\n' | gzip > "$FIRMWARE_PATH/test-ext4-combined-efi.img.gz"
printf 'fixture\n' | gzip > "$FIRMWARE_PATH/test-squashfs-combined-efi.img.gz"
qemu-img() { [[ "$*" == *squashfs* ]] || return 71; return 70; }
export -f qemu-img
set +e
HOME_PATH="$HOME_PATH" FIRMWARE_PATH="$FIRMWARE_PATH" GENERATE_ESXI_VMDK=true \
  bash "$ROOT_DIR/common/custom/esxi_vmdk.sh"
rc=$?
set -e
[[ "$rc" == 70 ]] || fail "ESXi did not choose the squashfs source (rc=$rc)"

for branch in next 'refactor/test'; do
  : > "$GITHUB_ENV"
  GITHUB_ENV="$GITHUB_ENV" GITHUB_REF_NAME="$branch" GITHUB_REF_TYPE=branch \
    bash "$ROOT_DIR/common/custom/publication_policy.sh"
  grep -qx 'SAFE_BRANCH_MODE=true' "$GITHUB_ENV"
  grep -qx 'UPLOAD_RELEASE=false' "$GITHUB_ENV"
  grep -qx 'UPLOAD_FIRMWARE=true' "$GITHUB_ENV"
done

# Release channels differ by source branch, and remain stable across repeat builds.
source "$ROOT_DIR/common/upgrade.sh"
REPO_URL=https://github.com/immortalwrt/immortalwrt
REPO_BRANCH=openwrt-24.10
channel24="$(_autoupdate_release_tag)"
REPO_BRANCH=openwrt-25.12
channel25="$(_autoupdate_release_tag)"
[[ "$channel24" != "$channel25" && "$channel24" != AutoUpdate && "$channel25" != AutoUpdate ]]
[[ "$channel25" == "$(_autoupdate_release_tag)" ]]
REPO_BRANCH='custom/branch'
[[ "$(_autoupdate_release_tag)" != *'/'* ]]
echo 'Review configuration, publication, firmware and failure regressions: OK'
