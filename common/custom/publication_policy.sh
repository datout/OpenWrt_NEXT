#!/usr/bin/env bash
# All build entry points must use the same branch publication policy.
set -euo pipefail
: "${GITHUB_ENV:?GITHUB_ENV is required}"
if [[ "${GITHUB_REF_TYPE:-branch}" != branch || "${GITHUB_REF_NAME:-}" != main ]]; then
  {
    echo SAFE_BRANCH_MODE=true
    echo UPLOAD_RELEASE=false
    echo UPDATE_FIRMWARE_ONLINE=false
    echo UPLOAD_FIRMWARE=true
  } >> "$GITHUB_ENV"
  echo '测试分支：禁止 Release/在线更新发布，强制保存固件 Artifact'
else
  echo SAFE_BRANCH_MODE=false >> "$GITHUB_ENV"
fi
