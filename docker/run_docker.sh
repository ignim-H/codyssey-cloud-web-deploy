#!/usr/bin/env bash
# 인스턴스 안에서 (보너스): Docker 설치 → 이미지 빌드 → 호스트 Nginx 대신 컨테이너가 80번을 받도록 교체
set -u
c() { echo "\$ $*"; eval "$@"; local rc=$?; echo; return $rc; }
c "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q docker.io > /tmp/docker_install.log 2>&1 && docker --version"
c "sudo systemctl is-active docker"
mkdir -p ~/web-docker/site && cp ~/docker/Dockerfile ~/docker/nginx.conf ~/web-docker/
c "sudo cp -r /var/www/html/. ~/web-docker/site/ && ls ~/web-docker ~/web-docker/site"
c "cd ~/web-docker && sudo docker build -t codyssey-web:1.0 . 2>&1 | tail -n 4"
c "sudo docker images codyssey-web"
c "sudo systemctl stop nginx && sudo systemctl disable nginx 2>&1 | tail -n 1; systemctl is-active nginx"
c "sudo docker run -d --name codyssey-web --restart unless-stopped -p 80:80 codyssey-web:1.0"
sleep 3
c "sudo docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'"
c "curl -sI http://localhost | head -n 3"
c "curl -s http://localhost/health"
