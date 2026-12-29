#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
TEST_DIR=$(mktemp -d)
trap 'rm -rf "$TEST_DIR"' EXIT
export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=user.name GIT_CONFIG_VALUE_0=test
export GIT_CONFIG_KEY_1=user.email GIT_CONFIG_VALUE_1=test@example.invalid
git init -q --bare "$TEST_DIR/upstream.git"
git init -q --bare "$TEST_DIR/origin.git"
git init -q -b main "$TEST_DIR/source"
cd "$TEST_DIR/source"
mkdir -p build/Lede/seed common
printf 'v1\n' > common/core
printf 'v1\n' > common/other
printf 'old\n' > build/Lede/seed/remove
git add .
git commit -qm initial
git remote add origin "$TEST_DIR/upstream.git"
git push -q origin main
git --git-dir="$TEST_DIR/upstream.git" symbolic-ref HEAD refs/heads/main
git clone -q "$TEST_DIR/upstream.git" "$TEST_DIR/fork"
cd "$TEST_DIR/fork"
git remote set-url origin "$TEST_DIR/origin.git"
printf 'NEXT fix\n' > common/core
git rm -q build/Lede/seed/remove
mkdir -p build/Lede/seed
printf 'keep\n' > build/Lede/seed/keep
git add .
git commit -qm 'NEXT changes'
git push -q origin main
cd "$TEST_DIR/source"
printf 'upstream fix\n' > common/other
printf 'new\n' > build/Lede/seed/new
git add .
git commit -qm 'upstream changes'
git push -q origin main
cd "$TEST_DIR/fork"
export UPSTREAM_URL="$TEST_DIR/upstream.git" UPSTREAM_BRANCH=main DEFAULT_BRANCH=main
export RUNNER_TEMP="$TEST_DIR/runtime"
bash "$ROOT_DIR/.github/scripts/merge-upstream.sh"
grep -qx 'NEXT fix' common/core
grep -qx 'upstream fix' common/other
[[ -f build/Lede/seed/keep && -f build/Lede/seed/new && ! -f build/Lede/seed/remove ]]
before=$(git --git-dir="$TEST_DIR/origin.git" rev-parse main)
cd "$TEST_DIR/source"
printf 'conflicting upstream edit\n' > common/core
git add .
git commit -qm conflict
git push -q origin main
cd "$TEST_DIR/fork"
if bash "$ROOT_DIR/.github/scripts/merge-upstream.sh"; then
  echo 'Conflict was accepted' >&2; exit 1
fi
after=$(git --git-dir="$TEST_DIR/origin.git" rev-parse main)
[[ "$before" == "$after" ]]
echo 'Upstream merge preserves NEXT edits/deletions and never pushes conflicts: OK'
