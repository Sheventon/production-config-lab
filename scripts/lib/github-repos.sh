#!/usr/bin/env bash
# Fixed, user-approved remotes. Never force-push or overwrite an unrelated history.
seed_repository() {
  local name=$1 seed=$2 url checkout head code
  url=$(repo_url "$name")
  checkout="$REPOS/$name"
  if github_git ls-remote --exit-code "$url" refs/heads/main >"$STATE/$name-main.txt"; then
    if [[ ! -d "$checkout/.git" ]]; then
      github_git clone --branch main "$url" "$checkout"
    else
      [[ "$(git -C "$checkout" branch --show-current)" == main && -z "$(git -C "$checkout" status --porcelain)" ]] || fail "Expected clean main $checkout"
      [[ "$(git -C "$checkout" remote get-url origin)" == "$url" ]] || fail "Unexpected origin $checkout"
      github_git -C "$checkout" fetch --no-tags "$url" main
      head=$(git -C "$checkout" rev-parse FETCH_HEAD)
      git -C "$checkout" merge-base --is-ancestor HEAD "$head" ||
        fail "Remote history diverges from $checkout. Existing history was preserved."
      git -C "$checkout" merge --ff-only --quiet "$head"
      git -C "$checkout" remote set-url origin "$url"
    fi
  else
    code=$?
    [[ "$code" == 2 ]] || fail "Cannot read $url (Git exit $code)"
    github_git ls-remote "$url" >"$STATE/$name-refs.txt" || fail "Cannot verify whether $name is empty"
    [[ ! -s "$STATE/$name-refs.txt" ]] || fail "Remote $name has refs but no main; refusing to initialize it"
    if [[ ! -d "$checkout/.git" ]]; then
      [[ ! -e "$checkout" ]] || fail "Existing non-Git path $checkout"
      mkdir -p "$checkout"
      cp -R "$seed"/. "$checkout"/
      git -C "$checkout" init -q -b main
      git -C "$checkout" remote add origin "$url"
      git -C "$checkout" add --all
      git -C "$checkout" -c user.name=config-lab -c user.email=config-lab@example.invalid -c commit.gpgSign=false commit -qm 'Seed config lab'
    fi
    [[ -z "$(git -C "$checkout" status --porcelain)" && "$(git -C "$checkout" branch --show-current)" == main ]] ||
      fail "Expected clean main at $checkout"
    [[ "$(git -C "$checkout" remote get-url origin)" == "$url" ]] || fail "Unexpected origin $checkout"
    # Keep the previous local lab history when publishing to an empty approved remote.
    github_git -C "$checkout" push "$url" HEAD:refs/heads/main ||
      fail "GitHub push requires host Git credentials or credentials/github-token"
    git -C "$checkout" remote set-url origin "$url"
  fi
  configure_repository_credentials "$checkout"
  github_git -C "$checkout" fetch --no-tags origin main
  github_git ls-remote --exit-code "$url" refs/heads/main >"$STATE/$name-main.txt"
}

configure_repository_credentials() {
  local checkout=$1
  if [[ -s "$STATE/credentials/github-token" ]]; then
    git -C "$checkout" config --local credential.useHttpPath true
    git -C "$checkout" config --local --unset-all credential.helper || true
    git -C "$checkout" config --local --add credential.helper ''
    git -C "$checkout" config --local --add credential.helper "$ROOT/scripts/lib/github-credential.sh"
  fi
}

# Read-only with respect to remote Git; never initialize or promote from `up`.
sync_repository() {
  local name=$1 url checkout head
  url=$(repo_url "$name"); checkout="$REPOS/$name"
  github_git ls-remote --exit-code "$url" refs/heads/main >"$STATE/$name-main.txt" || fail "Missing remote main in $name; run make release first"
  if [[ ! -d "$checkout/.git" ]]; then
    [[ ! -e "$checkout" ]] || fail "Non-Git checkout at $checkout"
    github_git clone --branch main "$url" "$checkout"
  else
    [[ "$(git -C "$checkout" branch --show-current)" == main && -z "$(git -C "$checkout" status --porcelain)" ]] || fail "Resolve edits in $checkout before up"
    [[ "$(git -C "$checkout" remote get-url origin)" == "$url" ]] || fail "Unexpected origin for $checkout"
    github_git -C "$checkout" fetch --no-tags "$url" main:refs/remotes/origin/main
    head=$(git -C "$checkout" rev-parse origin/main)
    git -C "$checkout" merge-base --is-ancestor HEAD "$head" || fail "Unpublished or divergent changes in $checkout"
    git -C "$checkout" merge --ff-only --quiet "$head"
  fi
  configure_repository_credentials "$checkout"
}
