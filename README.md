# 내가 만든 웹사이트를 인터넷에 올려 누구나 쓰게 하기 (Codyssey 3-2)

AWS 서울 리전에 **네트워크부터 직접** 만들고(VPC → 퍼블릭 서브넷 → 인터넷 게이트웨이 → 라우팅),
그 위의 EC2(t3.micro, Ubuntu 24.04)에서 Nginx 로 **1-1 미션에서 만든 포트폴리오 사이트**를 공개한 기록입니다.
누구나 `http://<공인 IP>/` 로 사이트를, `/health` 로 상태 확인 JSON 을 볼 수 있게 했고, 끝난 뒤 자원을 모두 정리했습니다.

> 명령 출력은 모두 실제 실행 원문입니다. 공개 저장소이므로 계정 ID 일부와 집 공인 IP 뒤 두 자리는 가렸습니다.

## 저장소 구성

| 경로 | 내용 |
| --- | --- |
| `iam/least-privilege-policy.json` | 작업용 IAM 사용자(deploy-user)에 붙인 **최소 권한** 정책 |
| `infra/cs32_network.sh` | CloudShell: VPC·서브넷·IGW·라우팅·보안 그룹·키 페어·EC2·고정 IP 생성 |
| `infra/cs32_describe.sh` | CloudShell: 만든 자원의 ID·연결 관계·생성 시각 조회 |
| `infra/cs32_verify_outside.sh` | CloudShell(우리 집이 아닌 망): 80 은 열리고 22 는 막히는지 |
| `infra/cs32_iam_check.sh` | CloudShell: 최소 권한 확인 (허용/거부) |
| `infra/cs32_https_open.sh` | CloudShell(보너스): 443 열기 |
| `infra/cs32_cleanup.sh` | CloudShell: 의존 관계 역순 정리 + 남은 자원 0 확인 |
| `server/user-data.sh` | 첫 부팅 때 Nginx 설치 → 포트폴리오 배포 → `/health` 추가 |
| `server/verify_inside.sh` | 인스턴스 안: 라우팅·DNS·`curl https://example.com`·`curl localhost` |
| `docker/` | 보너스: 같은 사이트를 Docker(nginx:alpine) 이미지로 실행 |
| `https/enable_https.sh` | 보너스: 무료 도메인(sslip.io) + Let's Encrypt 로 HTTPS |
| `docs/architecture.png` | 아키텍처 그림 (실제 자원 ID 기준) |
| `docs/troubleshooting.md` | 증상 → 가설 → 확인 → 조치 → 결과 → 재발 방지 |
| `docs/cleanup-checklist.md` | EC2·EBS·EIP·IGW·VPC 정리 확인 |

<!-- RESULT -->
