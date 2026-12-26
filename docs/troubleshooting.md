# 트러블슈팅

실제로 겪은 문제를 모두 같은 순서로 적었다: **증상 → 가설 → 확인 → 조치 → 결과 → 재발 방지**. 출력 원문은 `run-log.md`에 있다.

## 한눈에 보기

| # | 증상 | 핵심 증거 (한 줄) | 결과 |
| --- | --- | --- | --- |
| 1 | 노트북 SSH 시간 초과 (22번) | `checkip` → `112.166.x.x` (규칙의 IP와 다름), 교체 후 `$SSH_CLIENT`가 새 `/32`와 같음 | SSH 성공 |
| 2 | CloudShell 명령이 먹지 않음 | 화면에 `...skipping...`·`~` (less 페이저) | `AWS_PAGER=""` 후 정상 |
| 3 | HTTPS 단계 `docker: command not found` | Docker 설치 전 실행 (`command -v docker` 없음) | HTTPS 200, http→301 |
| 4 | 최소 권한이 막는지 시험 | `iam:ListUsers`·`s3:ListBuckets`·us-east-1·t3.large 거부, CloudTrail에도 기록 | 4건 모두 거부 |
| 5 | Docker를 켜면 HTTPS 멈춤 | `ss -tlnp :80` 한 프로세스만, `systemctl stop nginx` 뒤 `nginx/1.27.5` | 둘 다 200으로 기록 |
| 6 | (절차) 바깥 접속 점검 순서 | 8단계 표 + 체크리스트, 1번 장애에서 3단계(보안 그룹 출발지)로 좁혀짐 | — |
| 7 | (절차) 권한 요구 분석 → 검증 | 쓰기 30건 성공 / 거부는 정책 밖뿐 (CloudTrail 137건) | 빠진 권한·넓은 권한 없음 |

---

## 1. 노트북에서 SSH가 계속 시간 초과

- **증상**: 인스턴스는 정상이었다. CloudShell에서 `curl http://54.116.143.114/health`를 보내면 `{"status":"ok",...}`가 왔고, 상태 검사도 `running ok ok`였다. 그런데 노트북 원클릭의 SSH만 `아직 준비 중... (1/24 ... 13/24)`으로 계속 실패했다.
- **가설 1**: 3-1 때처럼 통신사 공유 IP(CGNAT) 안에서 SSH 출발지 IP가 바뀌었다. 3-1에서 확인한 SSH 출발지 `/32`를 그대로 넣었기 때문이다.
- **확인 1**: 사용자 승인을 받아 22번을 통신사 대역 `211.234.0.0/16`에 잠깐 열었다(`aws ec2 authorize-security-group-ingress --group-id sg-022a8a6b9c37322b8 --ip-permissions tcp/22 211.234.0.0/16`). 그래도 **여전히 시간 초과**였다. → 가설 1 기각. 출발지가 그 대역 밖이다.
- **가설 2**: 노트북 네트워크 자체가 바뀌었다.
- **확인 2**: 노트북 브라우저로 `checkip.amazonaws.com`을 열자(명령으로는 `curl -s https://checkip.amazonaws.com`) **`112.166.x.x`**가 나왔다. 앞자리가 아예 다른 망(다른 통신사)이다. → 가설 2 확인.
- **조치**: 임시 `/16` 규칙과 예전 `/32` 규칙을 `revoke`하고(`aws ec2 revoke-security-group-ingress --group-id ... --security-group-rule-ids ...`), 새 IP `112.166.x.x/32`(설명 `ssh-my-ip-only`)를 추가했다(run-log 4장).
- **결과**:
  - 바로 다음 재시도에서 SSH가 성공했다.
  - 인스턴스 안 `echo $SSH_CLIENT` → `112.166.x.x 62333 22`로, 규칙의 IP와 **같았다**(run-log 5장).
  - 최종 보안 그룹은 80 ← 전체, 443 ← 전체(보너스), 22 ← `112.166.x.x/32` 하나다(run-log 3-1).
- **재발 방지**:
  - 보안 그룹을 만들기 **직전에** 지금 IP를 확인하고, 접속 후 `$SSH_CLIENT`로 한 번 더 맞춰 본다. 서버 쪽 값이 가장 정확하다.
  - 와이파이·핫스팟을 바꾸면 IP도 바뀐다. 작업 중에는 네트워크를 바꾸지 않는다.
  - 자주 바뀌는 망에서 오래 쓸 서버라면 22번을 열지 않는 **Session Manager**(SSM 에이전트 + IAM 역할)를 쓴다.

## 2. CloudShell에서 명령이 먹지 않음 (페이저 / 화면 폭)

- **증상**: `aws ec2 describe-instance-status ...` 다음에 입력한 명령이 실행되지 않았다. 화면에는 `...skipping...`과 `~` 줄만 보였다.
  - 그 전에 CloudShell 페이지가 `Unable to load content`로 한 번 실패해서 다시 불러온 일도 있었다. 다시 불러온 뒤에는 브라우저 창 폭이 매우 좁아져 있었다.
- **가설**: AWS CLI v2는 결과가 길면 `less` 페이저로 보여 준다. 페이저가 열린 상태라서 다음에 입력한 글자가 셸이 아니라 페이저로 들어갔다.
- **확인**: 화면 첫 줄이 `less`의 표시(`...skipping...`, `~`)였다. `echo $AWS_PAGER`가 비어 있어 기본 페이저가 쓰이는 상태였다.
- **조치**:
  - `q`로 페이저를 닫고 `export AWS_PAGER=""`로 페이저를 껐다.
  - 화면 크기를 1000×900으로 다시 맞췄다. 작업이 끝나고 원래대로 돌렸다.
- **결과**: 같은 명령이 바로 결과를 냈다. `/health` 응답과 `running ok ok`를 확인했다.
- **재발 방지**: CloudShell 스크립트는 결과를 `tee` 파일로 남기고, 대화형으로 칠 때는 `AWS_PAGER=""`를 먼저 설정한다. 스크립트(`infra/*.sh`)는 파이프로 출력하기 때문에 원래 페이저가 뜨지 않는다.

## 3. HTTPS 단계 첫 줄의 `sudo: docker: command not found`

- **증상**: HTTPS 원클릭 기록의 첫 명령 `sudo docker rm -f codyssey-web`이 `command not found`였다.
- **가설**: HTTPS 단계는 "Docker 보너스 뒤"를 전제로 컨테이너를 먼저 지우게 짜여 있다. 그런데 원클릭을 **Docker보다 먼저** 눌렀다.
- **확인**: 그 시점에는 Docker를 설치하는 `run_docker.sh`를 아직 실행하지 않았다(`command -v docker` → 없음). 다음 줄 `systemctl enable --now nginx`는 `active`이고, `/health`도 정상이었다.
- **조치**:
  - 지울 컨테이너가 없을 뿐이라 그대로 진행했다.
  - 인증서는 HTTP-01 방식이라 **80번**으로 발급된다. 443번은 발급과 동시에 CloudShell에서 열었다(`sgr-078f5a41a0c1c916c`). 그 뒤에 바깥 확인을 했다.
- **결과**:
  - `Successfully deployed certificate for 54-116-143-114.sslip.io`
  - 내 PC에서 `https://...sslip.io/` **200**, `http://` → **301**
- **재발 방지**: `back_to_host.sh`가 Docker가 없으면 컨테이너 지우기를 건너뛰게 고쳤고(`command -v docker` 확인), 원클릭은 이름의 순서 번호대로(4 도커 → 5 HTTPS) 실행한다.

## 4. 최소 권한이 정말 막는지 (일부러 시도)

- **증상(목표)**: 정책이 "필요한 것만" 허용하는지 실제로 확인하고 싶었다.
- **가설**: 서울 리전 EC2·VPC·보안 그룹 말고는 모두 거부되고, `t3.micro`가 아닌 타입은 명시적 Deny에 걸린다.
- **확인**(run-log 2장):
  - `iam list-users` → `AccessDenied`
  - `s3 ls` → `AccessDenied`
  - `--region us-east-1 describe-vpcs` → `UnauthorizedOperation`
  - `run-instances --instance-type t3.large --dry-run` → `UnauthorizedOperation`
- **조치**: 없음. 정책대로 동작했다.
- **결과**: 같은 사용자로 VPC부터 EC2·EIP까지 만들고 지우는 데는 막힘이 없었다. 필요한 권한은 빠짐없이 들어 있었다.
- **재발 방지**:
  - 권한이 부족해 막히면 그 동작 하나만 정책에 추가한다. AdministratorAccess 같은 큰 권한으로 넘어가지 않는다. 절차는 7번에 정리했다.
  - 3-1의 `ssm:GetParameter` 경험 때문에 3-2는 처음부터 `describe-images`로 AMI를 찾게 했다.

## 5. Docker로 바꾸면 HTTPS가 멈춤

- **증상**: Docker 보너스를 실행하자 호스트 Nginx가 `inactive`가 됐다. 그동안은 `https://` 사이트도 응답하지 않는 상태가 된다.
- **가설**: 80번 포트는 한 번에 한 프로세스만 쓸 수 있다. 컨테이너가 `-p 80:80`으로 80을 쓰려면 호스트 Nginx를 멈춰야 한다.
- **확인**: `sudo ss -tlnp | grep :80`으로 80번을 누가 쓰는지 보고, `run_docker.sh` 기록을 보면 `systemctl stop nginx` 다음에 `docker run -p 80:80`이 오고, 응답이 `Server: nginx/1.27.5`, `nginx-in-docker`로 바뀌었다.
- **조치**: HTTPS 확인과 캡처를 **먼저** 끝내고 Docker로 바꿨다. 둘을 동시에 쓰려면 컨테이너를 내부 포트(예: 8080)로 띄우고 호스트 Nginx가 프록시하게 하면 된다.
- **결과**: 같은 사이트의 HTTPS(호스트 Nginx) 실행과 Docker(컨테이너) 실행을 둘 다 바깥에서 200으로 확인하고 캡처했다(run-log 7·8장).
- **재발 방지**: 같은 포트를 쓰는 서비스를 바꿀 때는 무엇이 멈추는지 먼저 적어 두고, 확인이 필요한 것을 먼저 끝낸다.

## 6. 바깥 접속 점검 순서 — "사이트가 안 열린다"를 어디부터 보나

바깥에서 안 열릴 때 **바깥 → AWS 네트워크 → 서버 안** 순서로, 한 단계에 명령 하나씩 확인한다. 앞 단계가 통과해야 다음 단계가 의미 있다. 오른쪽 칸은 이번 실습에서 실제로 나온 정상값이다(run-log 장 번호).

| 단계 | 확인할 것 | 명령 (어디서) | 정상일 때 (이번 실습) | 이상하면 |
| --- | --- | --- | --- | --- |
| 1 | 인스턴스가 살아 있나 | `aws ec2 describe-instance-status --instance-ids <ID>` (CloudShell) | `running ok ok` (troubleshooting 2) | 중지됐으면 시작. 상태 검사 실패면 `get-console-output`으로 부팅 로그 확인 |
| 2 | 공인 주소가 붙어 있나 | `aws ec2 describe-addresses` / 인스턴스 `PublicIpAddress` | EIP `54.116.143.114` ↔ `i-004ca2b24608b6cf8` (run-log 3-1) | EIP 연결, 또는 서브넷 공인 IP 자동 할당 켜기 |
| 3 | 보안 그룹이 그 포트와 출발지를 허용하나 | `aws ec2 describe-security-group-rules --filters Name=group-id,Values=<SG>` | 80 ← `0.0.0.0/0`, 22 ← 내 IP `/32` (run-log 3-1·4) | 포트나 출발지를 고친다. 내 IP가 바뀌었는지 `curl -s https://checkip.amazonaws.com`으로 먼저 본다 |
| 4 | 라우팅에 IGW 경로가 있고 서브넷이 연결돼 있나 | `aws ec2 describe-route-tables --route-table-ids <RTB>` | `0.0.0.0/0 → igw-...` active, 서브넷 연결 (run-log 3-1) | 경로 추가(`create-route`), 서브넷 연결(`associate-route-table`) |
| 5 | 네트워크 ACL이 막지 않나 | `aws ec2 describe-network-acls --filters Name=vpc-id,Values=<VPC>` | 기본 ACL(전체 허용) 그대로 — 바꾸지 않았다 | 인바운드 80과 아웃바운드 임시 포트(1024-65535)를 허용 |
| 6 | 서버 프로세스가 떠 있나 | `systemctl is-active nginx` (SSH) | `active`, `enabled` (run-log 5-3) | `sudo systemctl start nginx`, `sudo nginx -t`로 설정 오류 확인 |
| 7 | 그 포트에서 기다리나, 안에서는 응답하나 | `sudo ss -tlnp \| grep :80` → `curl -sI http://localhost` (SSH) | `0.0.0.0:80` LISTEN, `HTTP/1.1 200 OK` (run-log 5-4·5-5) | 127.0.0.1에서만 기다리면 `listen 80;`으로. 다른 프로세스가 80을 쓰고 있지 않은지 확인 (troubleshooting 5) |
| 8 | 로그에 요청이 찍히나 | `sudo tail -n 20 /var/log/nginx/access.log`, `error.log`, `journalctl -u nginx --since "10 min ago"` (SSH) | (이번 실습에서는 로그를 따로 받지 않았다) 정상이면 바깥 curl을 보낸 시각에 요청 한 줄이 생긴다 | 요청이 **안 찍히면** 1~5단계(네트워크) 문제, **찍히는데 오류면** 6~7단계(서버) 문제다 |

**체크리스트로 다시 묶으면** (위에서부터 하나씩 체크):

- [ ] 1. 인스턴스 `running`, 상태 검사 `ok ok`
- [ ] 2. 공인 IP / EIP가 붙어 있다
- [ ] 3. 보안 그룹에 그 포트 + **지금 내 출발지 IP**가 있다
- [ ] 4. 라우팅 테이블에 `0.0.0.0/0 → igw-...`가 있고 서브넷이 연결돼 있다
- [ ] 5. 네트워크 ACL이 그 포트와 임시 포트를 막지 않는다
- [ ] 6. 서버 프로세스 `active` (`systemctl is-active nginx`)
- [ ] 7. `0.0.0.0:80` LISTEN, 안에서 `curl localhost` 200
- [ ] 8. 바깥 요청이 `access.log`에 찍힌다 (안 찍히면 1~5단계, 찍히는데 오류면 6~7단계)

마지막으로 **다른 망에서** `curl -sv http://<IP>/`를 보낸다. 내 PC와 CloudShell 두 곳에서 확인했다(run-log 6-1·6-2).

**1번 장애에 적용하면**:
- 1단계: CloudShell에서 `running ok ok`. 통과.
- 2단계: EIP 연결됨. 통과.
- 같은 서버의 80번이 CloudShell에서 `200`이었다. 그래서 4·5단계(라우팅·ACL)와 6·7단계(서버)도 정상이다.
- 22번만 안 되니 남는 곳은 **3단계(보안 그룹의 22번 출발지)**뿐이다. 출발지 IP를 확인했더니 바뀌어 있었다.

점검 순서를 따르면 "서버가 죽었나?"를 의심하며 시간을 쓰지 않고 바로 범위를 좁힐 수 있다.

## 7. 권한은 어떻게 정했나 — 요구 권한 분석 → 정책 → 감사 로그 검증

**절차**: ① 스크립트의 명령마다 필요한 API 동작을 적는다 → ② 그 동작만 정책 문장(Sid)에 넣는다. 리전과 인스턴스 타입은 조건으로 묶는다 → ③ 범위 밖 동작을 일부러 시도해 거부되는지 본다 → ④ CloudTrail에서 실제 호출과 거부를 확인한다 → ⑤ 막히면 그 동작 하나만 추가하고 ③~④를 다시 한다.

**한 흐름으로 보면**:

```text
① 분석: 스크립트 명령 → 필요한 API 동작 (아래 표)
      │
② 부여: 그 동작만 정책 6문장에 넣음 (서울 리전 조건 + t3.micro 외 Deny)
      │
③ 시험: 범위 밖 4가지를 일부러 호출 → 4건 모두 거부 (run-log 2)
      │
④ 검증: CloudTrail 137건 → 쓰기 30건 성공, 거부는 정책 밖뿐 (run-log 10)
      │
⑤ 막히면: 그 동작 하나만 추가하고 ③~④ 반복
   (실제 예: 3-1에서 ssm:GetParameter 거부 → 권한을 늘리지 않고 이미 있는 ec2:DescribeImages로 바꿈)
```

**① 요구 권한 분석표**:

| 단계 (스크립트) | 실행하는 명령 | 필요한 API 동작 | 정책 문장 (Sid) |
| --- | --- | --- | --- |
| 네트워크 만들기 (`cs32_network.sh`) | create-vpc, modify-vpc-attribute, create-subnet, modify-subnet-attribute, create/attach-internet-gateway, create-route-table, create-route, associate-route-table, 태그 | `ec2:CreateVpc` `ModifyVpcAttribute` `CreateSubnet` `ModifySubnetAttribute` `CreateInternetGateway` `AttachInternetGateway` `CreateRouteTable` `CreateRoute` `AssociateRouteTable` `CreateTags` | VpcNetworkBuildAndCleanup |
| 보안 그룹 | create-security-group, authorize/revoke-security-group-ingress | `ec2:CreateSecurityGroup` `AuthorizeSecurityGroupIngress` `RevokeSecurityGroupIngress` | SecurityGroupRules |
| 서버 | import-key-pair, describe-images(AMI 찾기), run-instances, allocate/associate-address | `ec2:ImportKeyPair` `DescribeImages` `RunInstances` `AllocateAddress` `AssociateAddress` | OneWebInstanceAndItsIp, ReadOnlyDescribeInSeoul |
| 타입 제한 | run-instances 중 t3.micro 아닌 것 | `ec2:RunInstances` + 조건 `ec2:InstanceType ≠ t3.micro` | OnlyFreeTierInstanceType (**Deny**) |
| 조회 (`cs32_describe.sh`) | describe-vpcs/subnets/route-tables/… , describe-instance-status | `ec2:Describe*` | ReadOnlyDescribeInSeoul |
| 정리 (`cs32_cleanup.sh`) | disassociate/release-address, terminate-instances, delete-key-pair, delete-security-group, disassociate/delete-route-table, detach/delete-internet-gateway, delete-subnet, delete-vpc | 위 만들기 동작의 짝 (`Release*`, `Terminate*`, `Delete*`, `Detach*`, `Disassociate*`) | 각 문장에 만들기와 짝으로 넣음 |
| 작업 터미널 | CloudShell 접속 | `cloudshell:CreateSession` `PutCredentials` 등 | CloudShellAsTheWorkTerminal |
| (필요 없음) | IAM, S3, 결제, 다른 리전 | — | **넣지 않음** → 자동 거부 |

**과거 경험에서 나온 결정**: 3-1에서는 AMI를 `ssm:GetParameter`로 찾으려다 `AccessDenied`를 받았다. 그 권한을 더하는 대신 **이미 있는 `ec2:DescribeImages`로 바꿨다**(Canonical 소유자 `099720109477` 필터). 3-2는 처음부터 그 방식이라 SSM 권한이 필요 없다.

**④ 감사 로그로 검증** (run-log 10장, CloudTrail 이벤트 기록, root로 조회):
- 오늘 `deploy-user` 호출 **137건**.
- 쓰기 호출 30건(만들기 15 + 규칙 변경 4 + 정리 11)은 **모두 errorCode 없이 성공**했다 → 빠진 권한이 없다.
- 거부 기록은 모두 정책 밖 동작이다. 일부러 한 시험 4건(`iam:ListUsers`, `s3:ListBuckets`, us-east-1 `DescribeVpcs`, t3.large `RunInstances`)과, 콘솔이 자동으로 부른 결제·알림·상태 API다 → **넓게 열린 곳이 없다**.
- 결제 콘솔도 `deploy-user`로는 "권한이 필요함"이었다(run-log 11장). 결제 확인은 root로 했다.

**정책을 더 좁힐 수 있는 곳** (다음에 할 일):
- `ec2:Describe*` 와일드카드를 CloudTrail에 실제로 찍힌 12종(`DescribeAddresses`, `DescribeImages`, `DescribeInstances`, `DescribeInstanceStatus`, `DescribeInternetGateways`, `DescribeKeyPairs`, `DescribeRegions`, `DescribeRouteTables`, `DescribeSecurityGroupRules`, `DescribeSubnets`, `DescribeVolumes`, `DescribeVpcs`)으로 바꿀 수 있다.
- `Delete*`·`Terminate*`에 조건 `aws:ResourceTag/Project = codyssey-3-2`를 걸면 이 실습 자원만 지울 수 있다.
- CloudTrail 기록을 보면 쓰지 않은 동작(`StopInstances`, `RebootInstances`, `ModifySecurityGroupRules`, Egress 규칙 등)을 찾아 뺄 수 있다. IAM Access Analyzer의 "정책 생성" 기능이 이 작업을 자동으로 해 준다.
