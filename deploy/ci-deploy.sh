#!/usr/bin/env bash
set -euo pipefail

: "${DEPLOY_HOST:?Set DEPLOY_HOST to the public hostname or IPv4 address}"
: "${DEPLOY_USER:?Set DEPLOY_USER}"
: "${SSH_PRIVATE_KEY:?Set the SSH_PRIVATE_KEY file variable}"
: "${SSH_KNOWN_HOSTS:?Set the SSH_KNOWN_HOSTS file variable}"
: "${REGISTRY_DEPLOY_USER:?Set REGISTRY_DEPLOY_USER}"
: "${REGISTRY_DEPLOY_TOKEN:?Set REGISTRY_DEPLOY_TOKEN}"
: "${CI_REGISTRY:?Enable GitLab Container Registry}"
: "${CI_REGISTRY_IMAGE:?Enable GitLab Container Registry}"
: "${CI_COMMIT_SHA:?Missing commit SHA}"
: "${APP_PUBLIC_PORT:?Set APP_PUBLIC_PORT}"

if [[ ! "$DEPLOY_HOST" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ || ! "$DEPLOY_USER" =~ ^[a-zA-Z_][a-zA-Z0-9_-]*$ ]]; then
  echo 'Invalid DEPLOY_HOST or DEPLOY_USER.' >&2
  exit 1
fi
case "$APP_PUBLIC_PORT" in
  8080|18080) ;;
  *) echo 'APP_PUBLIC_PORT must be 8080 or 18080.' >&2; exit 1 ;;
esac

umask 077
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/payload"
cp compose.yaml deploy/server-deploy.sh "$work/payload/"
install -m 600 "$SSH_PRIVATE_KEY" "$work/id"
install -m 600 "$SSH_KNOWN_HOSTS" "$work/known_hosts"
printf '%s\n' "$CI_REGISTRY_IMAGE:$CI_COMMIT_SHA" > "$work/payload/image"
printf '%s\n' "$APP_PUBLIC_PORT" > "$work/payload/port"
printf '%s\n' "$CI_REGISTRY" > "$work/payload/registry"
printf '%s\n' "$REGISTRY_DEPLOY_USER" > "$work/payload/registry-user"
printf '%s' "$REGISTRY_DEPLOY_TOKEN" > "$work/payload/registry-token"

tar -czf - -C "$work/payload" . |
  ssh -F /dev/null -T -i "$work/id" \
    -o BatchMode=yes -o IdentitiesOnly=yes -o ConnectTimeout=10 \
    -o StrictHostKeyChecking=yes -o GlobalKnownHostsFile=/dev/null \
    -o "UserKnownHostsFile=$work/known_hosts" "$DEPLOY_USER@$DEPLOY_HOST" '
      set -eu
      umask 077
      stage=$(mktemp -d)
      trap '\''rm -rf -- "$stage"'\'' EXIT
      tar -xzf - --no-same-owner -C "$stage"
      bash "$stage/server-deploy.sh" "$stage"
    '

url="http://$DEPLOY_HOST:$APP_PUBLIC_PORT/health"
for attempt in {1..10}; do
  if status=$(curl --silent --fail --max-time 3 --output /dev/null --write-out '%{http_code}' "$url") && [[ "$status" == 200 ]]; then
    printf 'HTTP 200 from %s\n' "$url"
    exit 0
  fi
  if [[ "$attempt" != 10 ]]; then
    sleep 2
  fi
done
printf 'Health check failed at %s\n' "$url" >&2
exit 1
