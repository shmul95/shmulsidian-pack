#!/usr/bin/env bash
# ci-wait.sh <branch> <sha>: wait for CI on the exact sha; require success and
# that the remote branch points at that sha.
set -euo pipefail
branch=${1:?branch}
sha=${2:?sha}

remote=$(timeout 90 git ls-remote origin "refs/heads/$branch" | cut -f1)
[ "$remote" = "$sha" ] || {
  echo "ci-wait: remote $branch is '$remote', expected $sha" >&2
  exit 1
}

id=""
for _ in $(seq 1 40); do
  id=$(timeout 90 gh run list --branch "$branch" --commit "$sha" --json databaseId -q '.[0].databaseId') || id=""
  [ -n "$id" ] && [ "$id" != null ] && break
  id=""
  sleep 15
done
[ -n "$id" ] || {
  echo "ci-wait: no run found for $sha" >&2
  exit 1
}
timeout 900 gh run watch "$id" --exit-status
out=$(timeout 90 gh run view "$id" --json conclusion,headSha)
echo "$out" | jq -e --arg h "$sha" '.headSha==$h and .conclusion=="success"' >/dev/null
echo "ci-wait: success for $sha (run $id)"
