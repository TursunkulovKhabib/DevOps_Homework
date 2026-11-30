#!/usr/bin/env bash
set -euo pipefail

: "${DEPLOY_HOST:?Укажите публичное имя или IPv4-адрес сервера в DEPLOY_HOST}"
: "${DEPLOY_USER:?Укажите пользователя SSH в DEPLOY_USER}"
: "${SSH_PRIVATE_KEY:?Задайте файловую переменную SSH_PRIVATE_KEY}"
: "${SSH_KNOWN_HOSTS:?Задайте файловую переменную SSH_KNOWN_HOSTS}"
: "${REGISTRY_DEPLOY_USER:?Укажите имя пользователя токена в REGISTRY_DEPLOY_USER}"
: "${REGISTRY_DEPLOY_TOKEN:?Задайте переменную REGISTRY_DEPLOY_TOKEN}"
: "${CI_REGISTRY:?Включите реестр контейнеров GitLab}"
: "${CI_REGISTRY_IMAGE:?Включите реестр контейнеров GitLab}"
: "${CI_COMMIT_SHA:?Не задан SHA коммита}"
: "${APP_PUBLIC_PORT:?Укажите публичный порт в APP_PUBLIC_PORT}"

if [[ ! "$DEPLOY_HOST" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ || ! "$DEPLOY_USER" =~ ^[a-zA-Z_][a-zA-Z0-9_-]*$ ]]; then
  echo 'Недопустимое значение DEPLOY_HOST или DEPLOY_USER.' >&2
  exit 1
fi
case "$APP_PUBLIC_PORT" in
  8080|18080) ;;
  *) echo 'Допустимые значения APP_PUBLIC_PORT — 8080 и 18080.' >&2; exit 1 ;;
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
    printf 'Сервис вернул HTTP 200 по адресу %s\n' "$url"
    exit 0
  fi
  if [[ "$attempt" != 10 ]]; then
    sleep 2
  fi
done
printf 'Не удалось проверить доступность сервиса по адресу %s\n' "$url" >&2
exit 1
