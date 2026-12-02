# Восстановление конфигурации devops-vm

## 1. Параметры машины

VirtualBox, тип Ubuntu (64-bit), 2048 МиБ памяти, два vCPU, динамический VDI на 25 ГиБ. Файлы ВМ расположены в `D:\VirtualBox VMs\devops-vm`. Установочный профиль Ubuntu Server 24.04 LTS, английская раскладка, весь виртуальный диск, начальная учётная запись `student`, OpenSSH Server.

## 2. Сетевые интерфейсы

Первый адаптер — NAT с DHCP для доступа к репозиториям (10.0.2.15/24, `enp0s3`). Второй — VirtualBox Host-Only Ethernet Adapter для доступа из Windows (192.168.56.101/24, `enp0s8`). После восстановления сверить адреса командой `ip -brief address`. В Windows добавить адрес Host-only и имя `devops.local` в файл `C:\Windows\System32\drivers\etc\hosts`.

## 3. Правило проброса портов

Имя правила — `ssh`, протокол TCP, адрес хоста 127.0.0.1, порт 2222, адрес гостя пустой. При восстановлении исходного снимка проверить порт гостя: сначала 22, после настройки sshd — 2222.

## 4. Учётные записи

Из консоли гостя получить отпечаток командой `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`. Сверить его при подключении из Windows командой `ssh -p 2222 student@127.0.0.1`. Выполнить `sudo adduser devops`, затем `sudo usermod -aG sudo devops` и `groups devops`. Пользователь student сохраняет консольный вход.

На Windows создать отдельную пару ключей, если она ещё не создана: `ssh-keygen -t ed25519 -C devops-vm-key -f "$env:USERPROFILE/.ssh/devops_vm"`. Передать **открытый** ключ:

```powershell
Get-Content "$env:USERPROFILE/.ssh/devops_vm.pub" | ssh -p 2222 devops@127.0.0.1 "umask 077 && mkdir -p ~/.ssh && tr -d '\r' >> ~/.ssh/authorized_keys && chmod 700 ~/.ssh && chmod 600 ~/.ssh/authorized_keys"
```

В пользовательском файле Windows `~/.ssh/config` добавить:

```sshconfig
Host devops
    HostName 127.0.0.1
    Port 2222
    User devops
    IdentityFile ~/.ssh/devops_vm
    IdentitiesOnly yes
```

Проверить `ssh devops` и `stat -c '%a %n' ~/.ssh ~/.ssh/authorized_keys`. Из отдельного окна проверить предлагаемые методы через `ssh -vv devops`.

## 5. Служба SSH

Сохранить старую сессию. Скопировать `/etc/ssh/sshd_config` в `/etc/ssh/sshd_config.backup`. Проверить более ранние файлы в `sshd_config.d` и закомментировать конфликтующий `PasswordAuthentication yes`. Создать от root файл `/etc/ssh/sshd_config.d/99-hardening.conf`:

```
Port 2222
PermitRootLogin no
PasswordAuthentication no
PubkeyAuthentication yes
PermitEmptyPasswords no
MaxAuthTries 3
LoginGraceTime 30
AllowUsers devops
X11Forwarding no
ClientAliveInterval 300
ClientAliveCountMax 2
```

Выполнить `sudo sshd -t`, проверить `sudo sshd -T`, отключить `sudo systemctl disable --now ssh.socket`, затем `sudo systemctl enable --now ssh.service` и `sudo systemctl restart ssh`. Проверить `sudo ss -tlnp`, изменить гостевой порт правила NAT на 2222 и войти через второе окно командой `ssh devops`. Проверить отказ для root и отказ при отключении ключей у клиента.

## 6. Правила межсетевого экрана

```sh
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow 2222/tcp
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw enable
# Проверить новый вход по SSH из второго окна.
sudo ufw delete allow 2222/tcp
sudo ufw limit 2222/tcp
sudo ufw logging medium
sudo ufw status verbose
```

Проверить с Windows обращение на закрытый порт 8080 адреса Host-only. На сервере найти соответствующее событие через `sudo journalctl -k -g 'UFW BLOCK'`. В гостевой системе задать `sudo hostnamectl set-hostname devops-vm` и строку `127.0.1.1 devops-vm.devops.local devops-vm` в `/etc/hosts`. Проверить `hostname -f`, затем SSH по имени из Windows.

## 7. Снимки состояния

1. `01-clean-install` — после обновления Ubuntu, проверки сети и выключения гостя.
2. `02-keys-configured` — после проверки ключа и клиентского псевдонима devops.
3. `03-ssh-hardened` — после проверки разрешённого и запрещённых входов на порту 2222.

## 8. Веб-сервер

Установить `nginx` и `rsync` из репозитория Ubuntu. Создать каталог `/var/www/devops-site` с владельцем `devops:devops` и правами `755`. Файлы ресурса имеют права `644`.

```sh
sudo openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
    -keyout /etc/ssl/private/devops.key -out /etc/ssl/certs/devops.crt \
    -subj '/CN=devops.local' -addext 'subjectAltName=DNS:devops.local'
sudo chmod 600 /etc/ssl/private/devops.key
sudo chmod 644 /etc/ssl/certs/devops.crt
```

Оба файла принадлежат root. Срок действия сертификата — 365 дней. Скопировать на хост по проверенному SSH только открытый сертификат в `~/devops.crt`.

В `/etc/nginx/sites-available/devops-site` создать блок `server_name devops.local` для IPv4/IPv6 на порту 80 с `return 301 https://$host$request_uri;`. Второй блок обслуживает порт 443 с `ssl` и `ssl_protocols TLSv1.2 TLSv1.3;`. В нём задать пути к сертификату и приватному ключу, `root /var/www/devops-site;`, `index index.html;`, `location / { try_files $uri $uri/ =404; }` и `error_page 404 /404.html;`. Оба блока пишут запросы в `/var/log/nginx/devops-site.access.log`, HTTPS записывает ошибки в `/var/log/nginx/devops-site.error.log`.

Создать символическую ссылку на конфигурацию в `sites-enabled` и отключить стандартный ресурс командой `sudo unlink /etc/nginx/sites-enabled/default`. Выполнить `sudo nginx -t && sudo systemctl reload nginx`. Проверить HTTP 301 и HTTPS 200 с `curl --cacert ~/devops.crt`. Выполнить `scripts/deploy.sh --dry-run`, затем `scripts/deploy.sh`. Контрольная точка после настройки HTTPS — `04-nginx-https`.

## 9. Контейнеризация

Docker Engine 29.10.1 и Compose 5.8.1 установлены из официального APT-репозитория Docker для Ubuntu Noble. Пакеты: `docker-ce`, `docker-ce-cli`, `containerd.io`, `docker-buildx-plugin`, `docker-compose-plugin`. Проверить версии командами `sudo docker version` и `sudo docker compose version`. Группа `docker` пуста. Административные команды от `devops` выполняются через `sudo`.

С хоста доставить `app/` в `/home/devops/app` командой `rsync -avz --delete --exclude=.env app/ devops:app/`. На сервере создать `.env` по `.env.example` с правами 600 и новым случайным паролем, например через `openssl rand -hex 16`. Существующий пароль сохраняется при обновлении приложения. Секрет остаётся на гостевой системе. Запуск из `~/app`: `sudo docker compose up -d --build --wait`.

Gunicorn публикует только `127.0.0.1:5000`. PostgreSQL 16 доступен как `db:5432` внутри сети `app_backend`. Порт базы не публикуется. Данные сохраняются в томе `app_db_data`. Обычный `docker compose down` сохраняет этот том.

В HTTPS-блоке `/etc/nginx/sites-available/devops-site` добавить:

```nginx
location /app/ {
    proxy_pass http://127.0.0.1:5000/;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
}
```

Применить через `sudo nginx -t && sudo systemctl reload nginx`. С хоста проверить `https://devops.local/app/health`, `https://devops.local/app/` и статический корень с `curl --cacert ~/devops.crt`. Контрольный снимок — `05-docker-compose`.
