#!/usr/bin/env bash
# 인스턴스 안에서: 컨테이너를 멈추고 호스트 Nginx 로 되돌림 (HTTPS 보너스는 호스트 Nginx + certbot 으로 진행)
c() { echo "\$ $*"; eval "$@"; echo; }
if command -v docker >/dev/null 2>&1; then c "sudo docker rm -f codyssey-web"
else echo "(Docker 가 설치되어 있지 않음 - 지울 컨테이너 없음, 건너뜀)"; echo; fi
c "sudo systemctl enable --now nginx 2>&1 | tail -n 1; systemctl is-active nginx"
c "curl -s http://localhost/health"
