#!/usr/bin/env bash
# Validate publishable outputs and regenerate checksums after every conversion.
set -euo pipefail
: "${FIRMWARE_PATH:?FIRMWARE_PATH is required}"
cd "$FIRMWARE_PATH"
mapfile -d '' files < <(find . -maxdepth 1 -type f ! -name sha256sums -print0 | sort -z)
(( ${#files[@]} > 0 )) || { echo '::error::没有可上传的固件产物'; exit 1; }
images=0
for file in "${files[@]}"; do
  [[ -s "$file" ]] || { echo "::error::空产物: $file"; exit 1; }
  case "$file" in
    *.img|*.img.gz|*.bin|*.trx|*.chk|*.itb|*.ubi|*.tar|*rootfs.tar.gz|*.lxl|*.vmdk|*.vdi|*.vhd*|*.qcow2|*-ESXi.zip)
      images=$((images + 1)) ;;
  esac
  case "$file" in
    *.gz)
      gzip_rc=0
      gzip -t -- "$file" || gzip_rc=$?
      case "$gzip_rc:$file" in
        0:*) ;;
        2:*.img.gz) echo "::warning::镜像 gzip 数据有效，尾部可能包含 sysupgrade 元数据：$file" ;;
        *) echo "::error::gzip 产物损坏：$file"; exit 1 ;;
      esac
      ;;
    *.zip) unzip -tqq "$file" ;;
  esac
done
(( images > 0 )) || { echo '::error::产物目录中没有可识别的固件镜像'; exit 1; }
sha256sum -- "${files[@]}" > sha256sums
sha256sum -c sha256sums
