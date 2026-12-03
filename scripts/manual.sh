#!/usr/bin/env bash
source "$(dirname "$0")/lib/lab.sh"
[[ "${CASE:-}" =~ ^[123]$ ]] || fail 'Use CASE=1,2,3'
case "${1:-}" in observe|mark) exec "$ROOT/scripts/case$CASE/manual.sh" "$1";; *) fail 'Use observe/mark';; esac
