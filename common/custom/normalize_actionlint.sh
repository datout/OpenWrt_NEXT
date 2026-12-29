#!/usr/bin/env bash
# Ignore source coordinates while preserving the checker code and message.
set -euo pipefail
sed -E \
  -e 's#^([^:]+):[0-9]+:[0-9]+: #\1: #' \
  -e 's#(shellcheck reported issue in this script):?[[:space:]]+(SC[0-9]+:[^:]+:)[0-9]+:[0-9]+:#\1: \2#' \
  | sort -u
