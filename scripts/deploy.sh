#!/usr/bin/env bash
set -euo pipefail

case "${1:-}" in
    '') dry_run=() ;;
    --dry-run) dry_run=(--dry-run) ;;
    *) echo 'Usage: scripts/deploy.sh [--dry-run]' >&2; exit 1 ;;
esac
if (( $# > 1 )); then
    echo 'Usage: scripts/deploy.sh [--dry-run]' >&2
    exit 1
fi

repo=$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)
if [[ ! -f "$repo/site/index.html" ]]; then
    echo 'site/index.html is missing' >&2
    exit 1
fi
if [[ -n "$(git -C "$repo" status --porcelain)" ]]; then
    echo 'Commit repository changes before deploying' >&2
    exit 1
fi

if ! rsync -avz --delete --chmod=D755,F644 "${dry_run[@]}" \
    -e 'ssh -o BatchMode=yes -o ConnectTimeout=5' \
    "$repo/site/" 'devops:/var/www/devops-site/'; then
    echo 'rsync failed' >&2
    exit 1
fi
if (( ${#dry_run[@]} )); then
    exit 0
fi
if ! curl --noproxy devops.local --fail --silent --show-error --max-time 10 \
    --cacert "${HOME}/devops.crt" https://devops.local/ --output /dev/null; then
    echo 'HTTPS verification failed' >&2
    exit 1
fi
printf 'Deployed %s\n' "$(git -C "$repo" rev-parse --short HEAD)"
