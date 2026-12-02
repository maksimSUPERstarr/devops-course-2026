#!/usr/bin/env bash
set -uo pipefail
export LC_ALL=C
passed=0
failed=0

check() {
    if [[ "$2" == "$3" ]]; then
        printf '[OK] %s\n' "$1"
        ((passed+=1))
    else
        printf '[FAIL] %s (expected %s, got %s)\n' "$1" "$2" "$3"
        ((failed+=1))
    fi
}

printf 'Configuration audit: %s, %s\n' "$(hostname -f)" "$(date -Is)"
ssh_config=$(sudo sshd -T) || exit 1
firewall=$(sudo env LC_ALL=C ufw status verbose) || exit 1
setting() { awk -v key="$1" '$1 == key {print $2}' <<< "$ssh_config"; }

echo '[1] SSH'
check 'Root login disabled' no "$(setting permitrootlogin)"
check 'Password authentication disabled' no "$(setting passwordauthentication)"
ports=$(setting port)
if [[ -n "$ports" ]] && ! grep -qx 22 <<< "$ports"; then
    check 'Nonstandard SSH port' yes yes
else
    check 'Nonstandard SSH port' yes no
fi
check 'Maximum authentication attempts' 3 "$(setting maxauthtries)"

echo '[2] Firewall'
check 'UFW active' active "$(awk '/^Status:/ {print $2}' <<< "$firewall")"
check 'Default incoming policy' deny "$(awk '/^Default:/ && $3 == "(incoming)," {print $2}' <<< "$firewall")"

echo '[3] User accounts'
awk -F: '$3 >= 1000 && $3 < 65534 {printf "  %s (uid=%s)\n", $1, $3}' /etc/passwd

echo '[4] Web server'
check 'Nginx is active' active "$(systemctl is-active nginx)"
if sudo nginx -t >/dev/null 2>&1; then
    check 'Nginx configuration is valid' yes yes
else
    check 'Nginx configuration is valid' yes no
fi
if openssl x509 -in /etc/ssl/certs/devops.crt -noout \
    -checkend "${CERT_MIN_SECONDS:-2592000}" >/dev/null 2>&1; then
    check 'Certificate meets the minimum validity period' yes yes
else
    check 'Certificate meets the minimum validity period' yes no
fi
if writable=$(sudo find /var/www/devops-site -perm -o+w -print -quit) &&
    [[ -z "$writable" && "$(sudo stat -c '%a' /etc/ssl/private/devops.key)" == 600 ]]; then
    check 'Site and private key permissions' yes yes
else
    check 'Site and private key permissions' yes no
fi

echo '[5] Containers'
check 'Docker is active' active "$(systemctl is-active docker)"
check 'PostgreSQL is healthy' healthy \
    "$(sudo docker inspect --format '{{.State.Health.Status}}' app-db-1 2>/dev/null)"
if listeners=$(ss -H -tln) &&
    awk '$4 ~ /:(5000|5432)$/ && $4 !~ /^127\.0\.0\.1:/ {bad=1}
         END {exit bad}' <<< "$listeners"; then
    check 'Application and database ports are limited to loopback' yes yes
else
    check 'Application and database ports are limited to loopback' yes no
fi
devops_home=$(getent passwd devops | cut -d: -f6)
check 'Application environment file has mode 600' 600 \
    "$(sudo stat -c '%a' "$devops_home/app/.env" 2>/dev/null)"
printf 'Passed: %d, failed: %d\n' "$passed" "$failed"
[[ $failed -eq 0 ]]
