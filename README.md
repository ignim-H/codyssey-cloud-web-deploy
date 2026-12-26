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
| `docs/run-log.md` | 실행 기록 (명령 + 출력 원문, 순서대로) |
| `docs/images/` | 바깥 접속 화면 캡처 (Edge) |

## 결과 요약

> **바깥에서 접속한 화면** (내 PC 의 Microsoft Edge, 2026-12-26 19:50 KST, `http://54.116.143.114/` → HTTP 200)
>
> ![외부 브라우저 접속](docs/images/base-site.png)
>
> `/health` (같은 시각, 바깥에서):
>
> ![/health](docs/images/base-health.png)

| 과제 항목 | 결과 | 근거 |
| --- | --- | --- |
| VPC · 퍼블릭 서브넷 · IGW · 라우팅 | `vpc-0add29e6a7a700edf`(10.0.0.0/16) · `subnet-01fbef774e7b9e3b9`(10.0.1.0/24, 공인 IP 자동) · `igw-0646655abfcc664ed` 연결 · `rtb-066d011c4882ed119` 에 **`0.0.0.0/0 → IGW`** | run-log 3·3-1 |
| EC2 + Nginx | t3.micro Ubuntu 24.04, user-data 로 Nginx 설치 + 1-1 포트폴리오 배포 + `/health` | run-log 3·5 |
| 인스턴스 안 `curl https://example.com` | **HTTP 200** (`HTTP/2 200`, IGW 경유) | run-log 5 |
| 인스턴스 안 `curl localhost` | **HTTP/1.1 200 OK** | run-log 5 |
| 보안 그룹 | 80 ← `0.0.0.0/0`, 22 ← **내 IP /32** 만, 전체 포트 규칙 없음 (보너스로 443 추가) | run-log 3-1 |
| 최소 권한 IAM | `deploy-user` 에 정책 1개 (서울 EC2·VPC·SG 만, t3.micro 외 거부), AdministratorAccess 없음. IAM·S3·다른 리전·t3.large **거부 확인** | run-log 1·2 |
| 바깥 확인 (A: 브라우저, B: `/health`) | 내 PC Edge 캡처 + CloudShell(다른 IP)에서 80 `200`, 22·3306 은 막힘 | run-log 6 |
| 아키텍처 그림 | `docs/architecture.png` (실제 자원 ID) | 아래 |
| 트러블슈팅 · 정리 | `docs/troubleshooting.md` (증상→가설→확인→조치→결과→재발 방지), `docs/cleanup-checklist.md` (EC2·EBS·EIP·IGW·VPC) | — |
| (보너스) HTTPS | `https://54-116-143-114.sslip.io` **200**, http→**301**, Let's Encrypt (2027-03-26 까지, 자동 갱신) | run-log 7 |
| (보너스) Docker | `codyssey-web:1.0` 컨테이너가 80번 응답, `/health` = `nginx-in-docker` | run-log 8 |

## 아키텍처

![architecture](docs/architecture.png)

- **들어오는 길**: 인터넷 → (EIP) → IGW → 라우팅 테이블 `0.0.0.0/0` → 퍼블릭 서브넷 → 보안 그룹(80/443 허용) → EC2 Nginx
- **관리 길**: 내 PC → SSH 22 (보안 그룹이 내 IP/32 만 허용) — 다른 곳(CloudShell)에서는 22번 연결 시간 초과로 막힘을 확인
- **나가는 길**: EC2 → 서브넷 기본 경로 → IGW → 인터넷 (`apt`, `git clone`, `curl https://example.com`)

## 보너스 화면

| HTTPS (`https://54-116-143-114.sslip.io/`) | Docker (`Server: nginx/1.27.5`) |
| --- | --- |
| ![https](docs/images/https-site.png) | ![docker](docs/images/docker-site.png) |

## 왜 이렇게 했나

| 선택 | 이유 |
| --- | --- |
| 기본 VPC 대신 **직접 만든 VPC** | 퍼블릭 서브넷이 "퍼블릭"이 되는 조건(IGW 연결 + `0.0.0.0/0 → IGW` 경로 + 공인 IP)을 하나씩 만들어 확인하려고 |
| **user-data** 로 서버 설정 | 손으로 SSH 설치하지 않아도 첫 부팅에 같은 결과가 나온다 (다시 만들어도 동일). SSH 는 확인용으로만 |
| **Elastic IP** | HTTPS 인증서가 도메인(=IP)에 묶이므로 재시작해도 주소가 바뀌지 않게 |
| **sslip.io** | IP 를 이름으로 바꿔 주는 무료 DNS — 가입 없이 Let's Encrypt 인증서를 받을 수 있음 |
| **IAM `deploy-user` + 최소 권한** | 3-1 의 `practice-user`(EC2FullAccess)보다 좁게: 서울 리전, EC2·VPC·SG 동작만, t3.micro 만. 실수·유출 피해 범위가 작다 |

## 다시 해 보려면

```bash
# root (1회): 정책 + 사용자
aws iam create-policy --policy-name Codyssey32-EC2VPC-LeastPrivilege --policy-document file://iam/least-privilege-policy.json
aws iam create-user --user-name deploy-user
aws iam attach-user-policy --user-name deploy-user --policy-arn arn:aws:iam::<계정>:policy/Codyssey32-EC2VPC-LeastPrivilege

# deploy-user 로 CloudShell (서울)
git clone https://github.com/ignim-H/codyssey-cloud-web-deploy && cd codyssey-cloud-web-deploy
bash infra/cs32_iam_check.sh
bash infra/cs32_network.sh <내 공인 IP> ~/web.pub     # 끝나면 ~/codyssey32.env 에 ID 목록
bash infra/cs32_describe.sh
bash infra/cs32_verify_outside.sh

# 내 PC
ssh -i ~/.ssh/<키> ubuntu@<EIP> 'bash -s' < server/verify_inside.sh

# 끝나면 반드시
bash infra/cs32_cleanup.sh
```

