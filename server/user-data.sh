#!/bin/bash
# EC2 첫 부팅 때 한 번 실행 (cloud-init): Nginx 설치 → 내 포트폴리오(1-1) 배포 → /health 응답 추가
set -euxo pipefail
exec > /var/log/codyssey-user-data.log 2>&1
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q nginx git
# 1-1 미션에서 만든 정적 포트폴리오 사이트를 그대로 배포 (인터넷 게이트웨이를 통한 바깥 연결도 함께 확인됨)
rm -rf /tmp/site && git clone --depth 1 https://github.com/ignim-H/codyssey-portfolio.git /tmp/site
rm -rf /var/www/html/* && cp -r /tmp/site/index.html /tmp/site/css /tmp/site/js /tmp/site/images /var/www/html/
cat > /etc/nginx/sites-available/default <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /var/www/html;
    index index.html;

    # 상태 확인용: 사이트가 살아 있으면 200 + JSON
    location = /health {
        default_type application/json;
        add_header Cache-Control "no-store";
        return 200 '{"status":"ok","server":"nginx","host":"$hostname","time":"$time_iso8601"}';
    }

    location / {
        try_files $uri $uri/ =404;
    }
}
NGINX
nginx -t
systemctl enable --now nginx
systemctl reload nginx
echo "USER-DATA DONE $(date -u +%FT%TZ)"
