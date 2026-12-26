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
| 보안 그룹 | 80 ← `0.0.0.0/0`(누구나 웹), 22 ← **내 IP /32** 만(관리), 443 ← `0.0.0.0/0`(보너스 HTTPS), 그 밖의 포트 규칙 없음. 포트별 근거·위험은 [아래](#보안-그룹-규칙--용도-허용-범위-위험) | run-log 3-1·4·7 |
| 최소 권한 IAM | `deploy-user` 에 정책 1개 (서울 EC2·VPC·SG 만, t3.micro 외 거부), AdministratorAccess 없음. IAM·S3·다른 리전·t3.large **거부 확인** | run-log 1·2 |
| 바깥 확인 — **A(브라우저)와 B(`/health`) 둘 다 선택** | A: 내 PC Edge 캡처 `base-site.png` ↔ curl `/` `200` · B: `base-health.png` ↔ curl `/health` `200` (같은 시각 10:50:04 UTC). CloudShell(다른 IP)에서도 80 `200`, 22·3306 은 막힘 | run-log 6 |
| 아키텍처 그림 | `docs/architecture.png` (실제 자원 ID) | 아래 |
| 트러블슈팅 · 정리 | `docs/troubleshooting.md` (증상→가설→확인→조치→결과→재발 방지), `docs/cleanup-checklist.md` (EC2·EBS·EIP·IGW·VPC) | — |
| (보너스) HTTPS | `https://54-116-143-114.sslip.io` **200**, http→**301**, Let's Encrypt (2027-03-26 까지, 자동 갱신) | run-log 7 |
| (보너스) Docker | `codyssey-web:1.0` 컨테이너가 80번 응답, `/health` = `nginx-in-docker` | run-log 8 |
| 감사 로그 (CloudTrail) | `deploy-user` 호출 137건: 쓰기 30건 모두 성공, 거부는 정책 밖 동작뿐. 만든 것 ↔ 지운 것 짝 맞음 | run-log 10 |
| 과금 확인 | 12월 청구서 예상 **USD 0.00**(무료 플랜), 크레딧 US$120 중 사용 US$0.00, **17개 리전** 남은 과금 자원 0 | run-log 10·11 |

## 아키텍처

![architecture](docs/architecture.png)

그림과 같은 이름으로 적은 경로:

- **들어오는 길**: 누구나(인터넷) → 고정 공인 IP(EIP) `54.116.143.114` → **인터넷 게이트웨이** → **라우팅 테이블** `0.0.0.0/0` → **퍼블릭 서브넷** → **보안 그룹**(80/443 허용) → **EC2** Nginx
- **관리 길**: 내 PC → SSH 22 → 보안 그룹(내 IP `/32`만 허용) → EC2. 다른 곳(CloudShell)에서는 22번 연결이 시간 초과로 막혔다.
- **나가는 길**: EC2 → 서브넷 라우터(`default via 10.0.1.1`) → 라우팅 테이블 `0.0.0.0/0` → 인터넷 게이트웨이 → 인터넷 (`apt`, `git clone`, `curl https://example.com`)

**왜 바깥 통신이 이 경로를 타나**:
- 라우팅 테이블에는 `10.0.0.0/16 → local`과 `0.0.0.0/0 → IGW` 두 경로만 있다.
- VPC 밖 주소는 `local`에 맞지 않으니, 나머지를 모두 받는 기본 경로 `0.0.0.0/0`을 타고 인터넷 게이트웨이로 나간다.
- 이 경로가 없으면 EIP가 있어도 응답이 나갈 길이 없어 접속되지 않는다. 자세히는 [설계 노트 4장](docs/design-notes.md#4-라우팅--왜-바깥-통신이-00000--igw를-타나).

## 보안 그룹 규칙 — 용도, 허용 범위, 위험

| 포트 | 출발지 | 용도 | 왜 이 범위인가 | 노출 위험과 줄인 방법 |
| --- | --- | --- | --- | --- |
| 80 | `0.0.0.0/0` | 누구나 사이트·`/health` 보기 | 과제 목표가 "누구나 접속". 방문자 IP를 미리 알 수 없다 | 전 세계 스캔 대상이다 → 정적 파일만 제공. HTTPS를 켠 뒤로는 80을 301로 HTTPS에 보낸다 |
| 443 (보너스) | `0.0.0.0/0` | 같은 사이트를 암호화해서 제공 | 80과 같다. 인증서 발급이 끝난 뒤에 열었다 | 80과 같은 공격면 → Let's Encrypt 자동 갱신 |
| 22 | **내 IP `/32`** | 관리자(나)만 SSH | 관리는 한 사람, 한 곳에서만 한다 | 키가 새면 서버 권한이 넘어간다 → 키 로그인만, 개인 키는 PC에만. 다른 IP에서 막히는지 확인 |
| 3306·그 밖 | 허용 안 함 | — | 안 쓰는 포트는 열지 않는다. 보안 그룹은 허용 목록이라 적지 않으면 막힌다 | CloudShell에서 3306 막힘 확인 |

**`0.0.0.0/0`을 관리 포트(22, DB)에 열면 안 되는 이유**:
- 봇이 몇 분 안에 찾아내 무차별 대입을 시작한다.
- 취약점이 나오면 전 세계에서 공격받는다.
- 키가 새면 어디서든 접속된다.

**대안**: 내 IP `/32`(이번에 사용) → Session Manager(22번을 닫고 IAM으로 접속) → EC2 Instance Connect → 배스천·VPN. 웹은 ALB 뒤에 두고 인스턴스는 ALB 보안 그룹에서 오는 것만 받는다. 자세히는 [설계 노트 1·3장](docs/design-notes.md).

## 보안 그룹과 IAM — 무엇을 막나

| | 보안 그룹 | IAM 정책 |
| --- | --- | --- |
| 막는 것 | **네트워크 연결**: 어느 IP가 어느 포트로 들어오나 | **AWS 작업**: 누가 어떤 API(만들기·지우기·조회)를 부를 수 있나 |
| 막혔을 때 | 연결 **시간 초과** | `AccessDenied` / `UnauthorizedOperation` |
| 이번 예 | CloudShell에서 22번 → 시간 초과 (내 IP `/32`만 허용) | `deploy-user`로 `iam list-users` → AccessDenied, `t3.large` 실행 → 거부, 결제 콘솔 → "권한이 필요함" |

**둘 다 필요한 이유**:
- 보안 그룹만 있으면 "누가 규칙을 `0.0.0.0/0`으로 바꾸거나 서버를 지우나"를 막지 못한다.
- IAM만 있으면 "아무나 22번에 붙어 보는 것"을 막지 못한다.

## 이름·태그 규칙

모든 자원에 `Name=codyssey-web-<종류>`, `Project=codyssey-3-2` 태그를 붙였다. 생성 스크립트는 ID를 `~/codyssey32.env`에 남기고, 조회·정리 스크립트가 그 파일을 읽는다.

추적 순서: **태그로 찾기 → env 파일의 ID와 대조 → CloudTrail에서 만든 기록과 지운 기록 짝 맞추기 → 전 리전 재조회**. [설계 노트 5장](docs/design-notes.md#5-이름태그-규칙과-추적-방법)

## 사용자가 늘어나면 (확장 설계)

| 병목 | 해소 |
| --- | --- |
| t3.micro 한 대 (버스트 CPU, 1GiB 메모리) | **Auto Scaling 그룹** (최소 2·최대 4, 평균 CPU 50% 목표). 시작 템플릿에 지금의 `user-data.sh`를 그대로 쓴다 |
| 가용 영역 한 곳 | 서브넷을 2a·2c 두 곳에 두고 나눠 배치 |
| EIP 하나 = 서버 하나 | **ALB**를 고정 진입점으로(ACM 인증서). 헬스 체크는 이미 만든 `/health` |
| 80번을 한 프로세스만 씀 | ALB 대상 그룹을 교체하는 방식으로 무중단 배포 |
| 정적 파일도 서버가 직접 보냄 | S3 + CloudFront로 옮기면 서버 부하가 없다 |

인스턴스는 프라이빗 서브넷에 두고, 보안 그룹은 "80 ← ALB 보안 그룹만"으로 바꾼다. 관리는 Session Manager로 한다. ALB와 NAT는 켜 둔 시간만큼 과금되므로 이번에는 설계만 했다. [설계 노트 6장](docs/design-notes.md#6-사용자가-늘어나면--병목과-해소-방법)

## 과금 추적

- **결제 화면** (root, 2026-12-26 20:20 KST): 12월 청구서 예상 총합계 **USD 0.00**("무료 플랜 계정에는 요금이 청구되지 않음"). 크레딧 **US$120.00** 중 사용 **US$0.00**.
  - 크레딧 사용액은 약 24시간마다 갱신된다. 그래서 오늘 사용량은 다음 날 크레딧 화면에서 다시 본다.
- **의심 자원 조회**: 17개 리전 전체에서 인스턴스·볼륨·EIP·NAT·스냅샷·로드 밸런서·기본 외 VPC가 **모두 0**이다.
- **감사 기록**: CloudTrail로 만든 것마다 지운 기록이 있는지 확인했다.

자세히는 [cleanup-checklist 3-1장](docs/cleanup-checklist.md#3-1-과금-추적--확인-결과와-의심-자원-목록), run-log 10·11장.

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

