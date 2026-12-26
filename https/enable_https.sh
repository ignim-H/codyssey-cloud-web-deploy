#!/usr/bin/env bash
# 인스턴스 안에서 (보너스): 무료 도메인(공인 IP 를 이름으로 바꿔 주는 sslip.io / nip.io) + Let's Encrypt 인증서
#   bash enable_https.sh <공인 IP> [메일 주소]
set -u
IP="$1"; MAIL="${2:-}"
c() { echo "\$ $*"; eval "$@"; local rc=$?; echo "(exit $rc)"; echo; return $rc; }
c "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q certbot python3-certbot-nginx > /tmp/certbot_install.log 2>&1 && certbot --version"
for SUFFIX in sslip.io nip.io; do
  DOMAIN="${IP//./-}.$SUFFIX"
  c "dig +short $DOMAIN || getent hosts $DOMAIN"
  sudo sed -i "s/server_name .*;/server_name $DOMAIN;/" /etc/nginx/sites-available/default && sudo nginx -t 2>&1 | tail -n 1 && sudo systemctl reload nginx
  if [ -n "$MAIL" ]; then M="-m $MAIL"; else M="--register-unsafely-without-email"; fi
  if c "sudo certbot --nginx -d $DOMAIN --non-interactive --agree-tos $M --redirect 2>&1 | tail -n 12"; then
    sudo test -d "/etc/letsencrypt/live/$DOMAIN" && { echo "DOMAIN=$DOMAIN" | tee ~/https_domain.env; break; }
  fi
  echo "[!] $SUFFIX 로 인증서 발급 실패 - 다음 후보로"
done
[ -f ~/https_domain.env ] || { echo "[!] HTTPS 인증서 발급 실패"; exit 1; }
. ~/https_domain.env
c "sudo certbot certificates 2>&1 | grep -E 'Certificate Name|Domains|Expiry'"
c "curl -sSI https://$DOMAIN | head -n 3"
c "curl -sSI http://$DOMAIN | head -n 3"
c "curl -s https://$DOMAIN/health"
c "echo | openssl s_client -connect $DOMAIN:443 -servername $DOMAIN 2>/dev/null | openssl x509 -noout -subject -issuer -dates"
c "systemctl list-timers certbot.timer --no-pager | head -n 2"
