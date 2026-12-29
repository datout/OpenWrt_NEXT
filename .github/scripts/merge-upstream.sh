#!/usr/bin/env bash
# Keep both framework and user changes; conflicts must never be auto-overwritten.
set -euo pipefail
UPSTREAM_URL="${UPSTREAM_URL:-https://github.com/${UPSTREAM_REPO:-datout/Openwrt-Auto}.git}"
UPSTREAM_BRANCH="${UPSTREAM_BRANCH:-main}"
DEFAULT_BRANCH="${DEFAULT_BRANCH:-${GITHUB_REF_NAME:-$(git branch --show-current)}}"
[[ -n "$DEFAULT_BRANCH" ]] || { echo '::error::无法确定同步目标分支'; exit 1; }
[[ "$(git branch --show-current)" == "$DEFAULT_BRANCH" ]] || {
  echo '::error::请先检出目标分支后再同步'; exit 1;
}
[[ -z "$(git status --porcelain)" ]] || {
  echo '::error::工作区有未提交修改，请先提交后再同步'; exit 1;
}
if git remote get-url upstream >/dev/null 2>&1; then
  git remote set-url upstream "$UPSTREAM_URL"
else
  git remote add upstream "$UPSTREAM_URL"
fi
git fetch upstream "$UPSTREAM_BRANCH" --prune
git merge-base HEAD "upstream/$UPSTREAM_BRANCH" >/dev/null || {
  echo '::error::没有共同历史，需要手动处理；本次没有推送'; exit 1;
}
RUN_ROOT="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/openwrt-auto-sync"
mkdir -p "$RUN_ROOT"
git archive --format=tar.gz --output="$RUN_ROOT/custom-backup.tar.gz" HEAD build
git config user.name "$(git config user.name || echo 'github-actions[bot]')"
git config user.email "$(git config user.email || echo '41898282+github-actions[bot]@users.noreply.github.com')"
if ! git merge --no-ff --no-edit "upstream/$UPSTREAM_BRANCH"; then
  echo '::error::上游与本仓库修改冲突，请手动合并；本次没有推送'
  git diff --name-only --diff-filter=U
  exit 1
fi
git push origin "HEAD:$DEFAULT_BRANCH"
