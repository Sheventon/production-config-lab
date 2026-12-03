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
      [[ -z "$(git -C "$checkout" status --porcelain)" ]] || fail "Dirty live clone $checkout"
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
    if [[ ! -d "$checkout/.git" ]]; then
      [[ ! -e "$checkout" ]] || fail "Existing non-Git path $checkout"
      mkdir -p "$checkout"
      cp -R "$seed"/. "$checkout"/
      git -C "$checkout" init -q -b main
      git -C "$checkout" remote add origin "$url"
      if [[ "$name" == gitops-demo ]]; then
        sed "s/^    newTag: bootstrap$/    newTag: $tag/" "$seed/overlays/prod/kustomization.yaml" >"$checkout/overlays/prod/kustomization.yaml"
      fi
      git -C "$checkout" add --all
      git -C "$checkout" -c user.name=config-lab -c user.email=config-lab@example.invalid -c commit.gpgSign=false commit -qm 'Seed config lab'
    fi
    [[ -z "$(git -C "$checkout" status --porcelain)" && "$(git -C "$checkout" branch --show-current)" == main ]] ||
      fail "Expected clean main at $checkout"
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
