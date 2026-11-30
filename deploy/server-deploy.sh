#!/usr/bin/env bash
set -euo pipefail

stage=${1:?Не указан каталог с файлами развёртывания}
image=$(<"$stage/image")
port=$(<"$stage/port")
registry=$(<"$stage/registry")
registry_user=$(<"$stage/registry-user")

case "$port" in
  8080|18080) ;;
  *) echo 'Допустимые значения APP_PUBLIC_PORT — 8080 и 18080.' >&2; exit 1 ;;
esac
if [[ ! "$registry" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*(:[0-9]+)?$ || "$image" != "$registry/"* || ! "$image" =~ ^[a-zA-Z0-9./_:-]+:[0-9a-f]{40}$ ]]; then
  echo 'Ожидается образ из реестра с полным SHA коммита в теге.' >&2
  exit 1
fi

umask 077
docker_config="$stage/docker-config"
mkdir "$docker_config"
docker --config "$docker_config" login "$registry" --username "$registry_user" --password-stdin < "$stage/registry-token"
if ! docker --config "$docker_config" pull "$image"; then
  printf 'Не удалось скачать %s. Проверьте публикацию образа этого коммита и право токена на чтение реестра.\n' "$image" >&2
  exit 1
fi

deploy_dir="$HOME/devops-hw2"
mkdir -p "$deploy_dir"
unset APP_IMAGE APP_PUBLIC_PORT
staged_env=$(mktemp "$deploy_dir/.env.XXXXXX")
staged_compose=$(mktemp "$deploy_dir/.compose.XXXXXX")
trap 'rm -f -- "$staged_env" "$staged_compose"' EXIT
printf 'APP_IMAGE=%s\nAPP_PUBLIC_PORT=%s\n' "$image" "$port" > "$staged_env"
install -m 644 "$stage/compose.yaml" "$staged_compose"
cd "$deploy_dir"
docker compose --env-file "$staged_env" -f "$staged_compose" config --quiet
mv -f -- "$staged_compose" compose.yaml
mv -f -- "$staged_env" .env
docker compose up -d --no-deps --force-recreate --pull never app
