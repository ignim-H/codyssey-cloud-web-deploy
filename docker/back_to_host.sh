#!/usr/bin/env bash
# 인스턴스 안에서: 컨테이너를 멈추고 호스트 Nginx 로 되돌림 (HTTPS 보너스는 호스트 Nginx + certbot 으로 진행)
c() { echo "\$ $*"; eval "$@"; echo; }
c "sudo docker rm -f codyssey-web"
c "sudo systemctl enable --now nginx 2>&1 | tail -n 1; systemctl is-active nginx"
c "curl -s http://localhost/health"
