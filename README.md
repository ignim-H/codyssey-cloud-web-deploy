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
| `infra/cs32_audit.sh` | CloudShell(root): CloudTrail 감사 기록(누가 무엇을, 무엇이 거부됐나) + **전 리전** 남은 과금 자원 조회 |
| `server/user-data.sh` | 첫 부팅 때 Nginx 설치 → 포트폴리오 배포 → `/health` 추가 |
| `server/verify_inside.sh` | 인스턴스 안: 라우팅·DNS·`curl https://example.com`·`curl localhost` |
| `docker/` | 보너스: 같은 사이트를 Docker(nginx:alpine) 이미지로 실행 |
| `https/enable_https.sh` | 보너스: 무료 도메인(sslip.io) + Let's Encrypt 로 HTTPS |
| `docs/architecture.png` | 아키텍처 그림 (실제 자원 ID 기준) |
| `docs/design-notes.md` | 설계 노트: 포트별 허용 근거·위험, 보안 그룹 vs IAM, `0.0.0.0/0` 위험과 대안, 라우팅 원리, 태그 규칙, 확장(ALB·오토 스케일링) |
| `docs/troubleshooting.md` | 증상 → 가설 → 확인 → 조치 → 결과 → 재발 방지 + **바깥 접속 점검 순서** + **권한 요구 분석과 감사 로그 검증** |
| `docs/cleanup-checklist.md` | EC2·EBS·EIP·IGW·VPC 정리 확인 + **결제 화면 확인 결과**와 의심 자원 목록 |
| `docs/run-log.md` | 실행 기록 (명령 + 출력 원문, 순서대로) |
| `docs/images/` | 바깥 접속 화면 캡처 (Edge) |

## 결과 요약

| 과제 항목 | 결과 | 근거 |
| --- | --- | --- |
| VPC · 퍼블릭 서브넷 · IGW · 라우팅 | `vpc-0add29e6a7a700edf`(10.0.0.0/16) · `subnet-01fbef774e7b9e3b9`(10.0.1.0/24, 공인 IP 자동) · `igw-0646655abfcc664ed` 연결 · `rtb-066d011c4882ed119` 에 **`0.0.0.0/0 → IGW`** | run-log 3·3-1 |
| EC2 + Nginx | t3.micro Ubuntu 24.04, user-data 로 Nginx 설치 + 1-1 포트폴리오 배포 + `/health` | run-log 3·5 |
| 인스턴스 안 (SSH · 서비스 · 포트 · 응답) | SSH 출발지 = 22번 규칙 IP · nginx `active`/`enabled` · `0.0.0.0:80` LISTEN · `curl localhost` **200** · `curl https://example.com` **200** | run-log 5 |
| 보안 그룹 | 80·443 ← `0.0.0.0/0`, 22 ← **내 IP /32** 만, 그 밖의 포트 규칙 없음 → [규칙별 위험](#보안-그룹-규칙--용도-허용-범위-위험) | run-log 3-1·4·7 |
| 최소 권한 IAM | `deploy-user` 에 정책 1개 (서울 EC2·VPC·SG 만, t3.micro 외 거부), AdministratorAccess 없음. IAM·S3·다른 리전·t3.large **거부 확인** | run-log 1·2 |
| 바깥 확인 | **A(브라우저)와 B(`/health`) 둘 다** → [검증 방법과 증빙](#검증-방법과-증빙-한곳에) | run-log 6 |
| 아키텍처 그림 | `docs/architecture.png` (실제 자원 ID) | 아래 |
| 트러블슈팅 · 정리 | `docs/troubleshooting.md` (증상→가설→확인→조치→결과→재발 방지), `docs/cleanup-checklist.md` (EC2·EBS·EIP·IGW·VPC) | — |
| (보너스) HTTPS | `https://54-116-143-114.sslip.io` **200**, http→**301**, Let's Encrypt (2027-03-26 까지, 자동 갱신) | run-log 7 |
| (보너스) Docker | `codyssey-web:1.0` 컨테이너가 80번 응답, `/health` = `nginx-in-docker` | run-log 8 |
| 정리 · 감사 · 과금 | → [정리·과금 최종 점검](#정리과금-최종-점검) | run-log 9~11 |

## 만든 순서 한 장 요약

`infra/cs32_network.sh` 한 번 실행으로 아래 순서대로 만들었다. 각 명령의 출력 원문은 run-log 3장, 연결 관계 조회는 3-1장.

| 순서 | 만든 것 | 명령 (요지) | 결과 ID |
| --- | --- | --- | --- |
| 1 | VPC | `create-vpc --cidr-block 10.0.0.0/16` (+ DNS 호스트 이름 켬) | `vpc-0add29e6a7a700edf` |
| 2 | 퍼블릭 서브넷 | `create-subnet 10.0.1.0/24 --availability-zone ap-northeast-2a` + `--map-public-ip-on-launch` | `subnet-01fbef774e7b9e3b9` |
| 3 | 인터넷 게이트웨이 | `create-internet-gateway` → `attach-internet-gateway` | `igw-0646655abfcc664ed` |
| 4 | 라우팅 테이블 | `create-route-table` → `create-route 0.0.0.0/0 → IGW` → `associate-route-table` (서브넷) | `rtb-066d011c4882ed119` |
| 5 | 보안 그룹 | `create-security-group` → 80 전체, 22 내 IP `/32` | `sg-022a8a6b9c37322b8` |
| 6 | 키 페어 | `import-key-pair` (공개 키만) | `codyssey-web-key` |
| 7 | EC2 | `describe-images`(Ubuntu 24.04) → `run-instances t3.micro --user-data server/user-data.sh` | `i-004ca2b24608b6cf8` |
| 8 | 고정 공인 IP | `allocate-address` → `associate-address` | `54.116.143.114` |

## 아키텍처

```text
한 줄 흐름:  인터넷 ─▶ EIP 54.116.143.114 ─▶ 인터넷 게이트웨이 ─▶ 라우팅 테이블(0.0.0.0/0) ─▶ 퍼블릭 서브넷 ─▶ 보안 그룹(80/443) ─▶ EC2 Nginx:80
```

![architecture](docs/architecture.png)

그림과 같은 이름으로 적은 경로:

- **들어오는 길**: 누구나(인터넷) → 고정 공인 IP(EIP) `54.116.143.114` → **인터넷 게이트웨이** → **라우팅 테이블** `0.0.0.0/0` → **퍼블릭 서브넷** → **보안 그룹**(80/443 허용) → **EC2** Nginx
- **관리 길**: 내 PC → SSH 22 → 보안 그룹(내 IP `/32`만 허용) → EC2. 다른 곳(CloudShell)에서는 22번 연결이 시간 초과로 막혔다.
- **나가는 길**: EC2 → 서브넷 라우터(`default via 10.0.1.1`) → 라우팅 테이블 `0.0.0.0/0` → 인터넷 게이트웨이 → 인터넷 (`apt`, `git clone`, `curl https://example.com`)

### 라우팅 테이블 예시와 원리 (`rtb-066d011c4882ed119`, run-log 3-1)

| 목적지 | 대상 | 상태 | 이 경로를 타는 예 |
| --- | --- | --- | --- |
| `10.0.0.0/16` | `local` | active | VPC 안끼리 (예: 인스턴스 → VPC DNS `10.0.0.2`) |
| `0.0.0.0/0` | `igw-0646655abfcc664ed` | active | 그 밖의 모든 주소 (예: `example.com` 172.66.x.x, 방문자에게 보내는 응답) |

- 라우터는 맞는 경로 가운데 **가장 구체적인 것**을 고른다. VPC 밖 주소는 `local`에 맞지 않으니, 나머지를 모두 받는 `0.0.0.0/0`을 타고 인터넷 게이트웨이로 나간다.
- 이 경로가 없으면 EIP가 있어도 응답이 나갈 길이 없어 접속되지 않는다.
- 자세히는 [설계 노트 4장](docs/design-notes.md#4-라우팅--왜-바깥-통신이-00000--igw를-타나).

## 보안 그룹 규칙 — 용도, 허용 범위, 위험

| 포트 | 출발지 | 용도 | 왜 이 범위인가 | 위험 (이 설정에서) | 줄인 방법 | `0.0.0.0/0`으로 열었다면 |
| --- | --- | --- | --- | --- | --- | --- |
| 80 | `0.0.0.0/0` | 누구나 사이트·`/health` 보기 | 과제 목표가 "누구나 접속". 방문자 IP를 미리 알 수 없다 | **중간**: 전 세계 스캔 대상, 평문 | 정적 파일만 제공. HTTPS를 켠 뒤로는 301로 HTTPS에 보냄 | (이미 전체 — 목적상 필요) |
| 443 (보너스) | `0.0.0.0/0` | 같은 사이트를 암호화해서 제공 | 80과 같다. 인증서 발급이 끝난 뒤에 열었다 | **중간**: 80과 같은 공격면 | Let's Encrypt 자동 갱신 | (이미 전체 — 목적상 필요) |
| 22 | **내 IP `/32`** | 관리자(나)만 SSH | 관리는 한 사람, 한 곳에서만 한다 | **낮음**: 내 IP에서만 접속 가능 | 키 로그인만, 개인 키는 PC에만. 다른 IP에서 막히는지 확인 | **높음**: 몇 분 안에 봇의 무차별 대입, 키가 새면 어디서든 접속 |
| 3306·그 밖 | 허용 안 함 | — | 안 쓰는 포트는 열지 않는다. 적지 않으면 막힌다 | **없음** | CloudShell에서 3306 막힘 확인 | **높음**: DB가 웹을 거치지 않고 바로 노출 |

**관리 포트를 전체에 열지 않는 대안 — 우선순위**:
1. **특정 IP `/32`만 허용** — 가장 간단하다. 이번에 사용했다. IP가 바뀌면 다시 맞춘다.
2. **Session Manager** — 22번을 닫고 IAM 권한으로 접속한다. IP가 자주 바뀌는 환경에 맞다.
3. **VPN / 배스천** — 서버가 여러 대일 때 관리 통로를 하나로 모은다.
4. **웹은 ALB 뒤로** — 인스턴스의 80은 ALB 보안 그룹에서 오는 것만 받는다. 인터넷에는 ALB만 열린다.

자세히는 [설계 노트 1·3장](docs/design-notes.md).

## 보안 그룹과 IAM — 무엇을 막나

| | 보안 그룹 | IAM 정책 |
| --- | --- | --- |
| 막는 것 | **네트워크 연결**: 어느 IP가 어느 포트로 들어오나 | **AWS 작업**: 누가 어떤 API(만들기·지우기·조회)를 부를 수 있나 |
| 막혔을 때 | 연결 **시간 초과** | `AccessDenied` / `UnauthorizedOperation` |
| 이번 예 | CloudShell에서 22번 → 시간 초과 (내 IP `/32`만 허용) | `deploy-user`로 `iam list-users` → AccessDenied, `t3.large` 실행 → 거부, 결제 콘솔 → "권한이 필요함" |

> **한 줄 요약: 보안 그룹은 "어디서 서버에 들어오나"를, IAM은 "누가 AWS 자원을 바꾸나"를 막는다.** 보안 그룹만 있으면 규칙 자체를 바꾸는 사람을 못 막고, IAM만 있으면 인터넷에서 붙어 보는 사람을 못 막는다.

## 검증 방법과 증빙 (한곳에)

**선택: A(브라우저)와 B(`/health`) 둘 다.** 같은 시각(2026-12-26 10:50:04 UTC), 같은 주소에 대해 curl 출력과 Edge 캡처를 한 쌍씩 남겼다.

| 방법 | 어디서 | 주소 | 응답 (curl) | 캡처 | 원문 |
| --- | --- | --- | --- | --- | --- |
| A. 브라우저 | 내 PC (집 인터넷) | `http://54.116.143.114/` | `HTTP/1.1 200 OK`, 9638 bytes | [base-site.png](docs/images/base-site.png) | run-log 6-1 |
| B. `/health` | 내 PC (집 인터넷) | `http://54.116.143.114/health` | `200`, `{"status":"ok",...}` | [base-health.png](docs/images/base-health.png) | run-log 6-1 |
| 다른 망 | CloudShell (`3.39.223.88`) | `/`, `/health` | `200` / `{"status":"ok"}` | — | run-log 6-2 |
| 막힘 확인 | CloudShell | 22, 3306 | 연결 시간 초과 (`exit 124`) | — | run-log 6-2 |
| 안쪽 | 인스턴스 (SSH) | `localhost`, `example.com` | `200` / `200` | — | run-log 5 |
| (보너스) HTTPS | 내 PC | `https://54-116-143-114.sslip.io/` | `HTTP/2 200`, http→`301` | [https-site.png](docs/images/https-site.png) · [https-health.png](docs/images/https-health.png) | run-log 7 |
| (보너스) Docker | 내 PC | `http://54.116.143.114/` | `Server: nginx/1.27.5`, `nginx-in-docker` | [docker-site.png](docs/images/docker-site.png) · [docker-health.png](docs/images/docker-health.png) | run-log 8 |

| A. 브라우저 (`/`) | B. `/health` |
| --- | --- |
| ![외부 브라우저 접속](docs/images/base-site.png) | ![/health](docs/images/base-health.png) |

## 이름·태그 규칙 (한 표)

| 자원 | `Name` 태그 | `Project` 태그 | `~/codyssey32.env` 키 | 이번 ID |
| --- | --- | --- | --- | --- |
| VPC | `codyssey-web-vpc` | `codyssey-3-2` | `VPC` | `vpc-0add29e6a7a700edf` |
| 서브넷 | `codyssey-web-public-a` | `codyssey-3-2` | `SUBNET` | `subnet-01fbef774e7b9e3b9` |
| 인터넷 게이트웨이 | `codyssey-web-igw` | `codyssey-3-2` | `IGW` | `igw-0646655abfcc664ed` |
| 라우팅 테이블 | `codyssey-web-public-rt` | `codyssey-3-2` | `RTB`, `ASSOC` | `rtb-066d011c4882ed119` |
| 보안 그룹 | `codyssey-web-sg` | `codyssey-3-2` | `SG` | `sg-022a8a6b9c37322b8` |
| 키 페어 | `codyssey-web-key` | `codyssey-3-2` | `KEY` | `codyssey-web-key` |
| EC2 | `codyssey-web-ec2` | `codyssey-3-2` | `IID` | `i-004ca2b24608b6cf8` |
| EBS | `codyssey-web-root` | `codyssey-3-2` | `VOL` | `vol-00289b5cd809e8a39` |
| EIP | `codyssey-web-eip` | `codyssey-3-2` | `EIPALLOC`, `EIPASSOC`, `IP` | `eipalloc-0bda67518cdd27245` |

추적 순서: **태그로 찾기 → env 파일의 ID와 대조 → CloudTrail에서 만든 기록과 지운 기록 짝 맞추기 → 전 리전 재조회**.

## 사용자가 늘어나면 (확장 설계)

| 병목 | 왜 막히나 | 해소책 | 구성 요소 · 설정값 |
| --- | --- | --- | --- |
| 서버 한 대 | t3.micro: 버스트 CPU(크레딧), 1GiB 메모리 | 같은 서버를 여러 대로 늘린다 | **Auto Scaling 그룹** 최소 2·최대 4, 평균 CPU 50% 목표. 시작 템플릿 = 지금의 `user-data.sh` |
| 가용 영역 한 곳 | 2a 장애 = 사이트 중단 | 두 영역에 나눠 둔다 | 서브넷 2a·2c |
| 진입점 = EIP 하나 | 서버를 바꾸면 주소도 바뀐다 | 고정 진입점을 로드 밸런서로 | **ALB** (DNS 이름, ACM 인증서), 헬스 체크 `GET /health` → 200 |
| 80번 단일 프로세스 | 새 버전과 기존 버전을 동시에 띄울 수 없다 | 대상 그룹을 바꿔 무중단 배포 | ALB 대상 그룹 교체 |
| 서버가 인터넷에 직접 노출 | 공격면이 서버마다 생긴다 | 서버는 안쪽으로 | 프라이빗 서브넷 + 보안 그룹 "80 ← ALB 보안 그룹만" + NAT(밖으로) + Session Manager(관리) |
| 정적 파일도 서버가 보냄 | 요청마다 서버 자원을 쓴다 | 캐시로 분산 | S3 + CloudFront (+ WAF) |

ALB와 NAT는 켜 둔 시간만큼 과금되므로 이번에는 설계만 했다. 구성도는 [설계 노트 6장](docs/design-notes.md#6-사용자가-늘어나면--병목과-해소-방법).

## 정리·과금 최종 점검

삭제 순서: **EIP → EC2(+EBS) → 키 페어 → 보안 그룹 → 라우팅 테이블 → IGW → 서브넷 → VPC** (의존 관계 역순)

| 점검 | 방법 | 결과 |
| --- | --- | --- |
| ✅ 실습 자원 정리 | `cs32_cleanup.sh` 뒤 재조회 (run-log 9) | EC2 `terminated`, EBS·EIP·키·IGW·VPC **0**, 기본 VPC만 남음 |
| ✅ 만든 것 ↔ 지운 것 | CloudTrail 쓰기 호출 (run-log 10) | 만들기 15건마다 정리 호출이 짝으로 있음 |
| ✅ 권한 검증 | CloudTrail 거부 기록 (run-log 10) | 쓰기 30건 모두 성공, 거부는 정책 밖 동작뿐 |
| ✅ 의심 자원 (과금될 수 있는 것) | 17개 리전: 인스턴스·볼륨·EIP·NAT·스냅샷·LB·기본 외 VPC (run-log 10) | **모두 0** |
| ✅ 청구서 | root 결제 화면, 2026-12-26 20:20 KST (run-log 11) | 12월 예상 총합계 **USD 0.00** (무료 플랜) |
| ✅ 크레딧 | root 크레딧 화면 (run-log 11) | US$120.00 중 사용 **US$0.00** |
| ⏳ 다음 날 재확인 | 크레딧은 약 24시간마다 갱신 | 오늘 약 15분 사용량이 반영됐는지 "사용된 총 금액" 다시 보기 |

자세한 표는 [cleanup-checklist](docs/cleanup-checklist.md).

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

# 정리 뒤 root (또는 CloudTrail·EC2 읽기 권한 사용자) CloudShell 에서 사후 점검
bash infra/cs32_audit.sh $(date -u +%Y-%m-%d)
```

