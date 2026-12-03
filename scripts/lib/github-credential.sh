#!/usr/bin/env bash
# Git credential protocol, invoked by Git only for the two approved lab remotes.
set -euo pipefail
[[ "${1:-}" == get ]] || exit 0
protocol= host= path=
while IFS='=' read -r key value && [[ -n "$key" ]]; do
  case "$key" in protocol) protocol=$value;; host) host=$value;; path) path=$value;; esac
done
[[ "$protocol" == https && "$host" == github.com ]] || exit 0
case "$path" in
  Sheventon/production-config-gitops.git|Sheventon/production-config-properties.git) ;;
  *) exit 0;;
esac
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
token="$root/.lab/config-lab/credentials/github-token"
[[ -s "$token" ]] || exit 0
printf 'username=x-access-token\npassword='
cat "$token"
printf '\n\n'
