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
printf 'Passed: %d, failed: %d\n' "$passed" "$failed"
[[ $failed -eq 0 ]]
