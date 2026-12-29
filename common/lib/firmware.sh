#!/usr/bin/env bash
# shellcheck shell=bash
# Rename and collect outputs without editing firmware bytes.

function Diy_firmware() {
  local file target pattern package_type
  : "${FIRMWARE_PATH:?FIRMWARE_PATH is required}"
  [[ -d "${FIRMWARE_PATH}" ]] || return 1
  if [[ "${UPDATE_FIRMWARE_ONLINE:-false}" == true ]]; then
    cd "${HOME_PATH}" || return 1
    source "${UPGRADE_SH}" || return 1
    Diy_Part3 || return 1
  fi
  cd "${FIRMWARE_PATH}" || return 1
  if [[ -d "${HOME_PATH}/bin/packages" ]]; then
    for package_type in ipk apk; do
      if find "${HOME_PATH}/bin/packages" -type f -name "*.${package_type}" -print -quit | grep -q .; then
        mkdir -p "$package_type" || return 1
        find "${HOME_PATH}/bin/packages" -type f -name "*.${package_type}" \
          -exec cp -t "$package_type/" -- {} + || return 1
        tar -czf "${package_type}.tar.gz" "$package_type" || return 1
        rm -rf -- "${FIRMWARE_PATH:?}/${package_type}" || return 1
      fi
    done
  fi

  # Image headers, payloads and metadata must remain byte-for-byte unchanged.
  shopt -s nullglob
  for file in immortalwrt*; do
    target="openwrt${file#immortalwrt}"
    [[ ! -e "$target" ]] || { echo "产物名称冲突: $target" >&2; return 1; }
    mv -- "$file" "$target" || return 1
  done
  shopt -u nullglob
  TIME g '整理前的全部文件'
  ls -1
  if [[ -f "${CLEAR_PATH:-}" ]]; then
    while IFS= read -r pattern || [[ -n "$pattern" ]]; do
      [[ -n "$pattern" && "$pattern" != \#* ]] || continue
      if [[ "$pattern" == *"${TARGET_BOARD}"* ]]; then
        pattern="${pattern##*"${TARGET_BOARD}"}"
      fi
      [[ -n "$pattern" ]] || { echo '拒绝空的产物清理规则' >&2; return 1; }
      for file in *; do
        [[ -e "$file" ]] || continue
        if [[ "$file" == *"$pattern"* ]]; then
          rm -rf -- "${FIRMWARE_PATH:?}/$file" || return 1
        fi
      done
    done < "${CLEAR_PATH}"
  fi
  if [[ ! "${TARGET_BOARD}" =~ ^(armvirt|armsr)$ ]]; then
    shopt -s nullglob
    for file in openwrt*; do
      target="${GUJIAN_DATE}-${SOURCE}-${LUCI_EDITION}-${LINUX_KERNEL}${file#openwrt}"
      [[ ! -e "$target" ]] || { echo "产物名称冲突: $target" >&2; return 1; }
      mv -- "$file" "$target" || return 1
    done
    shopt -u nullglob
  fi
  {
    echo "DATE=$(date +%Y%m%d%H%M%S)"
    echo "TONGZHI_DATE=$(date +%Y年%m月%d日)"
    echo "FIRMWARE_DATE=$(date +%Y-%m%d-%H%M)"
  } >> "${GITHUB_ENV}"
}
