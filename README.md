# DevOps_Homework
Репозиторий Турсункулова Хабибулло Дилшодовича (Б13-402) для сдачи домашних заданий по DevOps

## ДЗ №2 — от коммита до деплоя и наблюдаемости

`devops-demo` — HTTP-сервис на Flask. `GET /` возвращает имя и версию из файла `VERSION`. `GET /health` возвращает `{"status":"ok"}`. Запросы пишутся в stdout как JSON с полями `time`, `method`, `path` и `status`.

### Локальный запуск

```bash
cp .env.example .env
chmod 600 .env
docker build -t devops-demo:local .
docker compose up -d app
curl -fsS http://localhost:8080/
curl -fsS http://localhost:8080/health
docker compose logs app
```

В PowerShell первую команду можно выполнить как `Copy-Item .env.example .env`. Остальные команды, кроме `chmod`, работают в PowerShell с запущенным Docker Desktop.

### Подготовка GitLab и стенда

1. Создайте проект в [учебном GitLab](https://git.devops-teta.ru/). Защитите `main`, включите Container Registry и отключите instance/shared runners. У преподавателя должен быть доступ к ручному запуску пайплайна на `main` с переменной `APP_PUBLIC_PORT`. Проверьте минимальную роль, которой разрешена передача переменных пайплайна.
2. В **Settings → CI/CD → Runners** создайте project runner с тегом `devops-tursunkulov`. Включите **Protected** и отключите **Run untagged jobs**. На выделенной Linux-машине установите Docker Engine, GitLab Runner, Ruff, Trivy, `curl`, `tar` и OpenSSH Client. Зарегистрируйте раннер с Shell executor по инструкции GitLab для проекта и проверьте доступность этих команд под пользователем раннера. Раннеру нужен доступ к GitLab, Registry, базе Trivy и серверу приложения.
3. На сервере приложения установите Docker Engine и Compose v2. Подготовьте пользователя деплоя с доступом к Docker и добавьте его публичный ключ в `authorized_keys`. Откройте входящие TCP-порты `8080` и `18080` на сетевом периметре учебной VM. SSH-ключ хоста для `known_hosts` заранее сверьте по доверенному каналу, например через консоль VM.
4. Создайте отдельный deploy token с областью `read_registry` в настройках проекта. Пайплайн публикует образ через штатные `CI_REGISTRY_USER` и `CI_REGISTRY_PASSWORD`. Сервер скачивает образ по адресу `$CI_REGISTRY_IMAGE:$CI_COMMIT_SHA` с помощью deploy token.

| Переменная GitLab | Тип и назначение |
| --- | --- |
| `DEPLOY_HOST` | Protected. Публичный DNS или IPv4 сервера. |
| `DEPLOY_USER` | Protected. Пользователь SSH на сервере приложения. |
| `SSH_PRIVATE_KEY` | Protected, File. Приватный ключ CI для входа на сервер. У файла ключа должна быть завершающая новая строка. |
| `SSH_KNOWN_HOSTS` | Protected, File. Проверенная запись ключа SSH-хоста. |
| `REGISTRY_DEPLOY_USER` | Protected. Имя пользователя deploy token. |
| `REGISTRY_DEPLOY_TOKEN` | Masked and hidden, Protected. Секрет deploy token. |

SSH-ключ остаётся на раннере. Registry token читается через stdin и используется с временным Docker-конфигом. Скрипт после успешного скачивания записывает `APP_IMAGE` и `APP_PUBLIC_PORT` в серверный `~/devops-hw2/.env` с правами `0600`. Сервису для работы достаточно встроенной настройки порта `8000` и файла `VERSION`.

### Пайплайны

Пуш в защищённую GitLab-ветку `main` запускает `lint → build → scan → publish → deploy`. `build` передаёт `image.tar` в `scan` и `publish`. Trivy блокирует `HIGH` и `CRITICAL` и сохраняет JSON-отчёт. `publish` загружает тот же архив и публикует образ с тегом полного SHA. `deploy` обновляет `app` на порту `8080`.

Ручной **Run pipeline** на той же ветке с `APP_PUBLIC_PORT=18080` создаёт только `deploy_exam`. Оба деплоя используют один скрипт и одну `resource_group`. Сначала скачивается образ текущего коммита, затем `app` пересоздаётся в существующем Compose-проекте `devops-hw2`. При отсутствии образа работающий контейнер продолжает обслуживать прежний порт. После переключения раннер проверяет `GET /health` снаружи.

### Мониторинг

После первого успешного деплоя скопируйте каталог `monitoring/` в `~/devops-hw2/monitoring/` на сервер. Под пользователем деплоя подготовьте пароль и один раз запустите профиль мониторинга:

```bash
cd ~/devops-hw2
chmod 700 .
(umask 077; openssl rand -hex 24 > .grafana-admin-password)
chmod 644 .grafana-admin-password
docker compose --profile monitoring up -d grafana prometheus blackbox loki alloy
```

Закрытый каталог ограничивает доступ к файлу на хосте. Режим `644` позволяет непривилегированному пользователю Grafana прочитать файл внутри контейнера. Начальный пользователь Grafana — `admin`. Сохраните пароль в менеджере паролей. Для смены пароля существующей Grafana используйте её настройки аккаунта.

```bash
ssh -N -L 3000:127.0.0.1:3000 deployer@<PUBLIC_IP>
```

Откройте `http://localhost:3000`. Дашборд **DevOps Demo — Health** показывает `probe_success` для `http://app:8000/health`. В **Explore → Loki** используйте запрос `{service="devops-demo"} | json | method="GET" | path="/" | status=200`. Alloy отслеживает контейнеры проекта по меткам и автоматически подхватывает новый `app` после переключения порта. Prometheus, Blackbox Exporter, Alloy и Loki доступны внутри сети Compose.

### Проверка перед сдачей

1. Сохраните ссылку на пайплайн с ошибкой Ruff. Для демонстрации можно временно добавить неиспользуемый импорт в `app.py` в отдельном коммите на GitLab `main`. Убедитесь, что после ошибки `lint` этап сборки пропущен.
2. Исправьте линт, измените `VERSION` и дождитесь полного успешного пайплайна. Проверьте новую версию на `http://<PUBLIC_IP>:8080/`, здоровье на `:8080/health` и отсутствие приложения на `18080`.
3. Для репетиции запустите **Run pipeline** на `main` с `APP_PUBLIC_PORT=18080`. Проверьте `GET /` и `GET /health` на `18080`, освобождение `8080`, здоровье и свежий лог в Grafana. После репетиции следующий успешный полный пайплайн вернёт приложение на `8080`.
4. Сдайте ссылку на GitLab-репозиторий, ссылки на оба полных прогона и публичный адрес приложения.
