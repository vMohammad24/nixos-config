#!/usr/bin/env bash
set -euo pipefail
umask 077
if [[ $# != 1 || ! -d "$1" ]]; then
  echo "Usage: bash scripts/recovery-kit.sh <mounted offline directory>" >&2
  exit 1
fi
destination=$(realpath "$1")
cd "$(git rev-parse --show-toplevel)"
if [[ "$destination/" == "$PWD/"* ]]; then
  echo "Choose a directory outside the checkout." >&2
  exit 1
fi
git diff --quiet HEAD -- secrets || {
  echo "Commit pending secret changes before exporting." >&2
  exit 1
}
revision=$(git rev-parse HEAD)
kit="$destination/nixos-recovery-$revision"
mkdir "$kit"
git archive "$revision" | tar -x -C "$kit"
(
  cd "$kit"
  sha256sum secrets/*.age flake.lock > SHA256SUMS
  sha256sum --check --quiet SHA256SUMS
)
echo "Exported committed configuration to $kit"
echo "Store the matching agenix identity separately."
