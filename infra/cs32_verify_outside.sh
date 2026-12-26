#!/usr/bin/env bash
# CloudShell (내 집 네트워크가 아닌 AWS 밖 공용 망에서): 80번은 누구나 열리고, 22번은 내 IP 가 아니면 막히는지
. ~/codyssey32.env
say() { echo; echo "\$ $*"; }
say "curl -s https://checkip.amazonaws.com   # 지금 이 CloudShell 의 공인 IP (내 집 IP 아님)"; curl -s https://checkip.amazonaws.com
say "curl -sI http://$IP/"; curl -sI -m 10 "http://$IP/" | head -n 5
say "curl -s http://$IP/health"; curl -s -m 10 "http://$IP/health"; echo
say "timeout 8 bash -c '</dev/tcp/$IP/22'   # 22번(SSH)은 내 IP 만 허용했으므로 여기선 막혀야 함"
if timeout 8 bash -c "</dev/tcp/$IP/22" 2>/dev/null; then echo "열림 (예상과 다름!)"; else echo "연결 안 됨 (exit $?) - 보안 그룹이 막음"; fi
say "timeout 8 bash -c '</dev/tcp/$IP/3306'   # 열지 않은 포트"
if timeout 8 bash -c "</dev/tcp/$IP/3306" 2>/dev/null; then echo "열림 (예상과 다름!)"; else echo "연결 안 됨 (exit $?)"; fi
