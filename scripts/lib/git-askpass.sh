#!/usr/bin/env bash
set -euo pipefail
case "$1" in
  *Username*) printf '%s\n' "$LAB_GIT_USER" ;;
  *Password*) cat "$LAB_GIT_PASSWORD_FILE" ;;
  *) exit 1 ;;
esac
