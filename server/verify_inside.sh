#!/usr/bin/env bash
# 인스턴스 안에서: 네트워크 경로(라우팅·DNS·바깥 HTTPS) + 웹 서버 상태 확인
TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 60")
md() { curl -s -H "X-aws-ec2-metadata-token: $TOKEN" "http://169.254.169.254/latest/meta-data/$1"; }
c() { echo "\$ $*"; eval "$@"; echo; }
c hostname
echo "\$ echo \$SSH_CLIENT   # 이 SSH 접속의 출발지 공인 IP (통신사 공유 IP 확인용)"; echo "$SSH_CLIENT"; echo
echo "\$ (메타데이터) instance-id / local-ipv4 / public-ipv4 / subnet"; md instance-id; echo; md local-ipv4; echo; md public-ipv4; echo
MAC=$(md mac); md "network/interfaces/macs/$MAC/subnet-id"; echo; md "network/interfaces/macs/$MAC/vpc-id"; echo; echo
c "ip -4 addr show scope global | grep inet"
c "ip route"
c "resolvectl query example.com | head -n 3"
c "curl -sS -o /dev/null -w 'HTTP %{http_code}  (%{time_total}s)\n' https://example.com"
c "curl -sSI https://example.com | head -n 5"
c "tail -n 2 /var/log/codyssey-user-data.log"
c "systemctl is-active nginx; systemctl is-enabled nginx"
c "sudo ss -tlnp | grep -E ':(80|443|22) '"
c "curl -sI http://localhost"
c "curl -s http://localhost/health"
c "curl -s http://localhost | grep -o '<title>[^<]*</title>'"
