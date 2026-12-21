# Мониторинг devops-vm (практика № 14)

Стек для выделенной учебной Ubuntu Server с Docker Engine (rootful, `/var/lib/docker`) и Compose V2. Используются Prometheus, Grafana, Node Exporter, cAdvisor и изолированный `monitoring-demo` с лимитами CPU 0.5 и RAM 128 МиБ.

Для cAdvisor дополнительно отключены метрики disk и diskIO: на внешнем диске длительный подсчёт использования файловой системы задерживал обновление счётчиков CPU. Метрики CPU и памяти включены, интервалы опроса сохранены.

Перенесите файлы в `~/monitoring` на VM и выполните:

```sh
cd ~/monitoring
sudo docker compose pull
sudo docker compose config -q
sudo docker compose run --rm --no-deps --entrypoint /bin/promtool prometheus check config /etc/prometheus/prometheus.yml
sudo docker compose up -d
sudo docker compose ps
sudo ss -tlnp | grep -E ':(3000|9090|9100|18080)\b'
curl --fail http://127.0.0.1:9090/-/ready
```

Откройте SSH-туннель на управляющем узле с параметрами подключения вашей VM:

```sh
ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:9090:127.0.0.1:9090 -L 127.0.0.1:3000:127.0.0.1:3000 devops@192.168.56.101
```

Prometheus доступен на http://127.0.0.1:9090, Grafana на http://127.0.0.1:3000. При первом входе в Grafana смените пароль `admin`. Источник данных создаётся автоматически с UID `prometheus-lab`. Импортируйте `dashboard.json` в Grafana. В нём пять графиков и факультативный индикатор отказа cAdvisor.

Для проверки нагрузки запустите из каталога проекта на VM:

```sh
sudo docker compose exec -T -d demo python -c 'import time; buf=bytearray(64*1024*1024); exec("for i in range(0,len(buf),4096):\n    buf[i]=1"); end=time.monotonic()+120; exec("while time.monotonic()<end:\n    pass")'
sudo docker stats --no-stream monitoring-demo
```

Проверка инцидента: `sudo docker compose stop node-exporter`, дождитесь значения `up{job="node"}=0`, затем выполните `sudo docker compose start node-exporter` и дождитесь восстановления. Для проверки сохранности данных используйте `sudo docker compose down` и `sudo docker compose up -d`. После завершения остановите учебный стек `sudo docker compose down`. Именованные тома сохраняются, пароль Grafana и данные томов в Git не включаются.
