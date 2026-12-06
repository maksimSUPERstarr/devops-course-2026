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

## 10. Ansible

Практика № 11 начинается со снимка `01-clean-install`. Проект находится в `ansible/`. Управляющий узел — Linux или WSL с Ansible, управляемый — `devops-vm` на Ubuntu Server 24.04 amd64. Для практики используется Host-only и порт SSH 22.

- `inventory/bootstrap.ini` использует `student` и интерактивные пароли SSH и sudo.
- `inventory/prod.ini` использует `devops`, ключ `~/.ssh/devops_vm` на управляющем узле и неинтерактивный sudo.
- `base` устанавливает системные зависимости и Docker из официального репозитория. `ssh` настраивает ключ, sudo, SSH и UFW. `nginx` публикует reverse proxy на порту 80. `app` загружает проверенный образ, запускает контейнер и проверяет `/health`.
- Образ — `ghcr.io/maksimsuperstarr/devops-ci-app:4052589e1a2359b61a858cbbb0b5f21ee9f972f0`. Порт контейнера опубликован на `127.0.0.1:5000` VM. С управляющего узла проверяется `http://192.168.56.101/health`. После восстановления снимка адрес необходимо сверить с фактическим адресом Host-only.

```sh
cd ansible
ansible-galaxy collection install -r requirements.yml
ansible-playbook -i inventory/bootstrap.ini site.yml --ask-pass --ask-become-pass
ansible-playbook site.yml
ansible-playbook verify.yml
```
