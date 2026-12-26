# 실행 기록 (run-log)

- 실행일: 2026-12-26 · 리전: 서울 `ap-northeast-2` · 시각은 UTC (한국 시간 = +9)
- 작업 계정: IAM 사용자 **`deploy-user`** (정책 `Codyssey32-EC2VPC-LeastPrivilege` 하나만, AdministratorAccess 없음)
- 모든 블록은 **실제로 실행한 명령의 출력 원문**이다. 공개 저장소라 계정 ID 가운데(`7755****5421`)와 집 공인 IP 뒤 두 자리(`x.x`)만 가렸다.

## 0. 한눈에 보기

| 시각 (UTC) | 한 일 | 결과 | 장 |
| --- | --- | --- | --- |
| 07:35 | root 로 최소 권한 정책 + `deploy-user` 생성 | 정책 1개만 연결, 그룹·인라인 0 | 1 |
| 10:40 | deploy-user 로 권한 확인 | EC2(서울) 허용 / IAM·S3·다른 리전·t3.micro 외 **거부** | 2 |
| 10:41 | VPC → 서브넷 → IGW → 라우팅 → 보안 그룹 → 키 페어 → EC2(user-data) → EIP | `54.116.143.114` | 3 |
| 10:44:58 | user-data 완료 (Nginx + 포트폴리오 + `/health`) | `USER-DATA DONE` | 5 |
| 10:45~10:49 | 노트북 SSH 시간 초과 → 원인(노트북 네트워크 변경) 확인 → 22번 규칙 교체 | 접속 성공 | 4 |
| 10:49 | 인스턴스 안: 라우팅·DNS·`curl https://example.com`·`curl localhost` | **200 / 200** | 5 |
| 10:50 | 바깥(내 PC·CloudShell): `http://IP/`, `/health` + Edge 캡처 | **200**, 22·3306 은 막힘 | 6 |
| 10:51~10:53 | (보너스) HTTPS: sslip.io + Let's Encrypt | `https://54-116-143-114.sslip.io` **200**, http→**301** | 7 |
| 10:53 | (보너스) Docker: 같은 사이트를 컨테이너로 | `nginx-in-docker` **200** | 8 |
| 10:56 | 정리 (EIP→EC2→키→SG→라우팅→IGW→서브넷→VPC) → 재조회 | 남은 자원 0 | 9 |

## 1. 최소 권한 IAM 준비 (root, CloudShell)

`iam/least-privilege-policy.json` 을 그대로 정책으로 만들고, 실습 전용 사용자 `deploy-user` 에 **그 정책 하나만** 붙였다.

```text
$ aws sts get-caller-identity --query Arn  # root 로 IAM 준비
arn:aws:iam::7755****5421:root
$ aws iam create-policy --policy-name Codyssey32-EC2VPC-LeastPrivilege --policy-document file://policy32.json
{
    "Name": "Codyssey32-EC2VPC-LeastPrivilege",
    "Arn": "arn:aws:iam::7755****5421:policy/Codyssey32-EC2VPC-LeastPrivilege",
    "Version": "v1",
    "Created": "2026-12-26T07:35:49+00:00"
}
$ aws iam create-user --user-name deploy-user
{
    "User": "deploy-user",
    "Arn": "arn:aws:iam::7755****5421:user/deploy-user",
    "Created": "2026-12-26T07:35:51+00:00"
}
$ aws iam attach-user-policy --user-name deploy-user --policy-arn .../Codyssey32-EC2VPC-LeastPrivilege
(attached)
$ aws iam list-attached-user-policies --user-name deploy-user
---------------------------------------------------------------------------------------
|                              ListAttachedUserPolicies                               |
+-------------------------------------------------------------------------------------+
||                                 AttachedPolicies                                  ||
|+------------+----------------------------------------------------------------------+|
||  PolicyArn |  arn:aws:iam::7755****5421:policy/Codyssey32-EC2VPC-LeastPrivilege   ||
||  PolicyName|  Codyssey32-EC2VPC-LeastPrivilege                                    ||
|+------------+----------------------------------------------------------------------+|
$ aws iam list-groups-for-user --user-name deploy-user --query "length(Groups)"
0
$ aws iam list-user-policies --user-name deploy-user --query "length(PolicyNames)"   # 인라인 정책 없음
0
```

정책 요점 (`iam/least-privilege-policy.json`):

| 문장(Sid) | 허용/거부 | 내용 | 조건 |
| --- | --- | --- | --- |
| ReadOnlyDescribeInSeoul | 허용 | `ec2:Describe*`, `ec2:GetConsoleOutput` | 서울 리전만 |
| VpcNetworkBuildAndCleanup | 허용 | VPC·서브넷·IGW·라우팅 테이블·경로 만들기/지우기, 태그 | 서울 리전만 |
| SecurityGroupRules | 허용 | 보안 그룹·규칙 만들기/지우기 | 서울 리전만 |
| OneWebInstanceAndItsIp | 허용 | 인스턴스 실행/종료/중지/시작, 키 페어 가져오기/삭제, EIP 할당/연결/해제 | 서울 리전만 |
| OnlyFreeTierInstanceType | **거부** | `RunInstances` 중 인스턴스 타입이 `t3.micro` 가 아닌 것 | 명시적 거부(다른 허용보다 우선) |
| CloudShellAsTheWorkTerminal | 허용 | CloudShell 접속에 필요한 동작만 | 작업 도구 (EC2·VPC 자원 아님) |

IAM·S3·결제 등은 **아예 적지 않아서** 자동으로 거부된다.

## 2. 최소 권한 확인 (deploy-user, CloudShell)

```text
$ aws sts get-caller-identity
{
    "UserId": "AIDA3JEGYXCOUGOFOIBNK",
    "Account": "7755****5421",
    "Arn": "arn:aws:iam::7755****5421:user/deploy-user"
}

$ aws ec2 describe-vpcs --query 'length(Vpcs)'   # 허용
1

$ aws iam list-users   # IAM 권한 없음 → 거부되어야 함
aws: [ERROR]: An error occurred (AccessDenied) when calling the ListUsers operation: User: arn:aws:iam::7755****5421:user/deploy-user is not authorized to perform: iam:ListUsers on resource: arn:aws:iam::7755****5421:user/ because no identity-based policy allows the iam:ListUsers action. Go to https://us-east-1.console.aws.amazon.com/iam/home?region=us-east-1#/authorization-details/5am08y1pept5eqe6qkygjw02g for complete details, or call the GetRequestAuthorizationDetails API with the following authorization id: 5am08y1pept5eqe6qkygjw02g

$ aws s3 ls   # S3 권한 없음 → 거부
aws: [ERROR]: An error occurred (AccessDenied) when calling the ListBuckets operation: User: arn:aws:iam::7755****5421:user/deploy-user is not authorized to perform: s3:ListAllMyBuckets because no identity-based policy allows the s3:ListAllMyBuckets action

$ aws ec2 describe-vpcs --region us-east-1   # 서울 외 리전 → 거부
aws: [ERROR]: An error occurred (UnauthorizedOperation) when calling the DescribeVpcs operation: You are not authorized to perform this operation. User: arn:aws:iam::7755****5421:user/deploy-user is not authorized to perform: ec2:DescribeVpcs because no identity-based policy allows the ec2:DescribeVpcs action. Go to https://us-east-1.console.aws.amazon.com/iam/home?region=us-east-1#/authorization-details/d9ohssmp4mx4zdgfb1fit84ue for complete details, or call the GetRequestAuthorizationDetails API with the following authorization id: d9ohssmp4mx4zdgfb1fit84ue

$ aws ec2 run-instances --instance-type t3.large --dry-run ...   # t3.micro 외 → 거부
aws: [ERROR]: An error occurred (UnauthorizedOperation) when calling the RunInstances operation: You are not authorized to perform this operation. User: arn:aws
(스크립트가 이 줄을 160자에서 자름 - 인코딩된 상세 메시지가 매우 길어서)
```

| 시도 | 기대 | 결과 |
| --- | --- | --- |
| 내 신원 | `user/deploy-user` | ✅ |
| 서울 VPC 조회 | 허용 | ✅ `1` (기본 VPC) |
| IAM 사용자 목록 | 거부 | ✅ `AccessDenied ... iam:ListUsers` |
| S3 목록 | 거부 | ✅ `AccessDenied ... s3:ListAllMyBuckets` |
| 버지니아(us-east-1) VPC 조회 | 거부 | ✅ `UnauthorizedOperation` (리전 조건) |
| t3.large 실행(--dry-run) | 거부 | ✅ `UnauthorizedOperation` (명시적 Deny) |

## 3. 네트워크 + 인스턴스 만들기 (deploy-user, CloudShell `infra/cs32_network.sh`)

```text
$ aws ec2 create-vpc --cidr-block 10.0.0.0/16
vpc-0add29e6a7a700edf

$ aws ec2 create-subnet --vpc-id vpc-0add29e6a7a700edf --cidr-block 10.0.1.0/24 --availability-zone ap-northeast-2a
subnet-01fbef774e7b9e3b9

$ aws ec2 modify-subnet-attribute --subnet-id subnet-01fbef774e7b9e3b9 --map-public-ip-on-launch
(퍼블릭 IP 자동 할당 켬)

$ aws ec2 create-internet-gateway && aws ec2 attach-internet-gateway
igw-0646655abfcc664ed
(attached to vpc-0add29e6a7a700edf)

$ aws ec2 create-route-table --vpc-id vpc-0add29e6a7a700edf; create-route 0.0.0.0/0 -> igw-0646655abfcc664ed; associate-route-table subnet-01fbef774e7b9e3b9
rtb-066d011c4882ed119
True
rtbassoc-07ff69a3bc8512280

$ aws ec2 create-security-group codyssey-web-sg; 80 <- 0.0.0.0/0, 22 <- 211.234.x.x/32
sg-022a8a6b9c37322b8
--------------------------------------------------------
|             AuthorizeSecurityGroupIngress            |
+--------------------+-------+-------------------------+
|        Cidr        | Port  |          Rule           |
+--------------------+-------+-------------------------+
|  0.0.0.0/0         |  80   |  sgr-05ca737454af56e02  |
|  211.234.x.x/32 |  22   |  sgr-0bad70e105cea7460  |
+--------------------+-------+-------------------------+

$ aws ec2 import-key-pair --key-name codyssey-web-key --public-key-material fileb:///home/cloudshell-user/web.pub
codyssey-web-key        key-06b5663f13009d8a6

$ aws ec2 run-instances --image-id ami-02b1f54355f068a87 (Ubuntu 24.04) --instance-type t3.micro --subnet-id subnet-01fbef774e7b9e3b9 --security-group-ids sg-022a8a6b9c37322b8 --user-data file://server/user-data.sh
i-004ca2b24608b6cf8
(running)

$ aws ec2 allocate-address && associate-address   # 고정 공인 IP (HTTPS 도메인이 IP 에 묶이므로)
eipalloc-0bda67518cdd27245 54.116.143.114
eipassoc-08c049124ef83787f
VPC=vpc-0add29e6a7a700edf
SUBNET=subnet-01fbef774e7b9e3b9
IGW=igw-0646655abfcc664ed
RTB=rtb-066d011c4882ed119
ASSOC=rtbassoc-07ff69a3bc8512280
SG=sg-022a8a6b9c37322b8
KEY=codyssey-web-key
IID=i-004ca2b24608b6cf8
VOL=vol-00289b5cd809e8a39
EIPALLOC=eipalloc-0bda67518cdd27245
EIPASSOC=eipassoc-08c049124ef83787f
IP=54.116.143.114
```

- **VPC** `10.0.0.0/16` → **퍼블릭 서브넷** `10.0.1.0/24`(ap-northeast-2a, 공인 IP 자동 할당) → **인터넷 게이트웨이** 연결 → **라우팅 테이블**에 `0.0.0.0/0 → IGW` + 서브넷 연결.
- **보안 그룹**: 80 ← `0.0.0.0/0`, 22 ← 내 IP `/32`. **전체 포트 규칙 없음.**
- EC2 는 `--user-data file://server/user-data.sh` 로 첫 부팅 때 Nginx 설치·포트폴리오 배포·`/health` 설정까지 자동으로 한다 (SSH 로 손으로 설치하지 않음).
- HTTPS 인증서가 도메인(=IP)에 묶이므로 **Elastic IP** 를 붙였다 (재시작해도 주소 유지).

### 3-1. 만든 자원 조회 (연결 관계·생성 시각)

```text
$ aws ec2 describe-vpcs --vpc-ids vpc-0add29e6a7a700edf
--------------------------------------------------------------------
|                           DescribeVpcs                           |
+-------------+------------+------------+--------------------------+
|    Cidr     | IsDefault  |   State    |          VpcId           |
+-------------+------------+------------+--------------------------+
|  10.0.0.0/16|  False     |  available |  vpc-0add29e6a7a700edf   |
+-------------+------------+------------+--------------------------+

$ aws ec2 describe-subnets --subnet-ids subnet-01fbef774e7b9e3b9
---------------------------------------------
|              DescribeSubnets              |
+--------------+----------------------------+
|  AZ          |  ap-northeast-2a           |
|  Cidr        |  10.0.1.0/24               |
|  FreeIps     |  250                       |
|  MapPublicIp |  True                      |
|  SubnetId    |  subnet-01fbef774e7b9e3b9  |
+--------------+----------------------------+

$ aws ec2 describe-internet-gateways --internet-gateway-ids igw-0646655abfcc664ed
-----------------------------------------------------------------
|                   DescribeInternetGateways                    |
+------------------------+-------------------------+------------+
|       AttachedVpc      |          IgwId          |   State    |
+------------------------+-------------------------+------------+
|  vpc-0add29e6a7a700edf |  igw-0646655abfcc664ed  |  available |
+------------------------+-------------------------+------------+

$ aws ec2 describe-route-tables --route-table-ids rtb-066d011c4882ed119
{
    "Routes": [
        {
            "Dest": "10.0.0.0/16",
            "Target": "local",
            "State": "active"
        },
        {
            "Dest": "0.0.0.0/0",
            "Target": "igw-0646655abfcc664ed",
            "State": "active"
        }
    ],
    "Subnets": [
        "subnet-01fbef774e7b9e3b9"
    ]
}

$ aws ec2 describe-security-group-rules --filters Name=group-id,Values=sg-022a8a6b9c37322b8
----------------------------------------------------------------------------------
|                           DescribeSecurityGroupRules                           |
+--------------------+---------+-------+--------+-------------------------+------+
|        Cidr        | Egress  | From  | Proto  |          Rule           | To   |
+--------------------+---------+-------+--------+-------------------------+------+
|  0.0.0.0/0         |  True   |  -1   |  -1    |  sgr-0009b4bca8901fa43  |  -1  |
|  0.0.0.0/0         |  False  |  80   |  tcp   |  sgr-05ca737454af56e02  |  80  |
|  0.0.0.0/0         |  False  |  443  |  tcp   |  sgr-078f5a41a0c1c916c  |  443 |
|  112.166.x.x/32    |  False  |  22   |  tcp   |  sgr-09637984475fe6a90  |  22  |
+--------------------+---------+-------+--------+-------------------------+------+

$ aws ec2 describe-instances --instance-ids i-004ca2b24608b6cf8
--------------------------------------------
|             DescribeInstances            |
+------------+-----------------------------+
|  Id        |  i-004ca2b24608b6cf8        |
|  Key       |  codyssey-web-key           |
|  Launch    |  2026-12-26T10:41:58+00:00  |
|  PrivateIp |  10.0.1.216                 |
|  PublicIp  |  54.116.143.114             |
|  State     |  running                    |
|  Subnet    |  subnet-01fbef774e7b9e3b9   |
|  Type      |  t3.micro                   |
+------------+-----------------------------+

$ aws ec2 describe-volumes --volume-ids vol-00289b5cd809e8a39
-------------------------------------------------------------
|                      DescribeVolumes                      |
+----------------------+------------------------------------+
|  Created             |  2026-12-26T10:41:59.816000+00:00  |
|  DeleteOnTermination |  True                              |
|  Size                |  8                                 |
|  Type                |  gp3                               |
|  Vol                 |  vol-00289b5cd809e8a39             |
+----------------------+------------------------------------+

$ aws ec2 describe-addresses --allocation-ids eipalloc-0bda67518cdd27245
--------------------------------------------
|             DescribeAddresses            |
+-----------+------------------------------+
|  Alloc    |  eipalloc-0bda67518cdd27245  |
|  Assoc    |  eipassoc-08c049124ef83787f  |
|  Instance |  i-004ca2b24608b6cf8         |
|  Ip       |  54.116.143.114              |
+-----------+------------------------------+

$ aws ec2 describe-key-pairs --key-names codyssey-web-key
-------------------------------------------------
|               DescribeKeyPairs                |
+---------+-------------------------------------+
|  Created|  2026-12-26T10:41:56.013000+00:00   |
|  Id     |  key-06b5663f13009d8a6              |
|  Key    |  codyssey-web-key                   |
|  Type   |  ed25519                            |
+---------+-------------------------------------+
```

라우팅 테이블에 `10.0.0.0/16 → local`, **`0.0.0.0/0 → igw-0646655abfcc664ed`** 두 경로가 `active` 이고, 서브넷이 연결돼 있다 → 이 서브넷이 "퍼블릭" 인 이유.

## 4. SSH 22번 규칙 보정 (troubleshooting 1)

처음 22번에 넣은 IP 는 3-1 때 노트북의 SSH 출발지였는데, 그 사이 노트북이 **다른 네트워크(다른 통신사)** 로 바뀌어 있었다. 임시 확인 → 새 IP `/32` 로 교체:

```text
$ aws ec2 authorize-security-group-ingress --group-id sg-022a8a6b9c37322b8 --ip-permissions tcp/22 211.234.0.0/16 (임시: 통신사 NAT 확인용, 사용자 승인)
---------------------------------------------
|       AuthorizeSecurityGroupIngress       |
+-----------------+-------------------------+
|      Cidr       |          Rule           |
+-----------------+-------------------------+
|  211.234.0.0/16 |  sgr-051b8c99ee89bc4e8  |
+-----------------+-------------------------+
$ (노트북 네트워크가 바뀜: 지금 공인 IP 112.166.x.x) → 임시 /16 과 예전 /32 삭제, 새 IP/32 추가
$ aws ec2 revoke-security-group-ingress --group-id sg-022a8a6b9c37322b8 --security-group-rule-ids sgr-051b8c99ee89bc4e8 sgr-0bad70e105cea7460
True
------------------------------------------------
|         AuthorizeSecurityGroupIngress        |
+--------------------+-------------------------+
|        Cidr        |          Rule           |
+--------------------+-------------------------+
|  112.166.x.x/32    |  sgr-09637984475fe6a90  |
+--------------------+-------------------------+
$ aws ec2 describe-security-group-rules (인바운드)
--------------------------------------------------------------------------
|                       DescribeSecurityGroupRules                       |
+--------------------+-----------------+-------+-------------------------+
|        Cidr        |      Desc       | Port  |          Rule           |
+--------------------+-----------------+-------+-------------------------+
|  0.0.0.0/0         |  http-anyone    |  80   |  sgr-05ca737454af56e02  |
|  112.166.x.x/32    |  ssh-my-ip-only |  22   |  sgr-09637984475fe6a90  |
+--------------------+-----------------+-------+-------------------------+
```

## 5. 인스턴스 안에서 확인 (내 PC → SSH, `server/verify_inside.sh`)

```text
$ ssh -i ~/.ssh/codyssey-web-key ubuntu@54.116.143.114 'bash -s' < server/verify_inside.sh
$ hostname
ip-10-0-1-216

$ echo $SSH_CLIENT   # 이 SSH 접속의 출발지 공인 IP (통신사 공유 IP 확인용)
112.166.x.x 62333 22

$ (메타데이터) instance-id / local-ipv4 / public-ipv4 / subnet
i-004ca2b24608b6cf8
10.0.1.216
54.116.143.114
subnet-01fbef774e7b9e3b9
vpc-0add29e6a7a700edf

$ ip -4 addr show scope global | grep inet
    inet 10.0.1.216/24 metric 100 brd 10.0.1.255 scope global dynamic ens5

$ ip route
default via 10.0.1.1 dev ens5 proto dhcp src 10.0.1.216 metric 100 
10.0.0.2 via 10.0.1.1 dev ens5 proto dhcp src 10.0.1.216 metric 100 
10.0.1.0/24 dev ens5 proto kernel scope link src 10.0.1.216 metric 100 
10.0.1.1 dev ens5 proto dhcp scope link src 10.0.1.216 metric 100 

$ resolvectl query example.com | head -n 3
example.com: 2606:4700:10::6814:179a                        -- link: ens5
             2606:4700:10::ac42:93f3                        -- link: ens5
             172.66.147.243                                 -- link: ens5

$ curl -sS -o /dev/null -w 'HTTP %{http_code}  (%{time_total}s)\n' https://example.com
HTTP 200  (0.049113s)

$ curl -sSI https://example.com | head -n 5
HTTP/2 200 
date: Sat, 26 Dec 2026 10:49:27 GMT
content-type: text/html; charset=utf-8
server: cloudflare
last-modified: Wed, 23 Dec 2026 16:49:07 GMT

$ tail -n 2 /var/log/codyssey-user-data.log
+ echo 'USER-DATA DONE 2026-12-26T10:44:58Z'
USER-DATA DONE 2026-12-26T10:44:58Z

$ systemctl is-active nginx; systemctl is-enabled nginx
active
enabled

$ sudo ss -tlnp | grep -E ':(80|443|22) '
LISTEN 0      4096         0.0.0.0:22        0.0.0.0:*    users:(("sshd",pid=1713,fd=3),("systemd",pid=1,fd=188))                        
LISTEN 0      511          0.0.0.0:80        0.0.0.0:*    users:(("nginx",pid=1686,fd=5),("nginx",pid=1685,fd=5),("nginx",pid=1469,fd=5))
LISTEN 0      4096            [::]:22           [::]:*    users:(("sshd",pid=1713,fd=4),("systemd",pid=1,fd=189))                        
LISTEN 0      511             [::]:80           [::]:*    users:(("nginx",pid=1686,fd=6),("nginx",pid=1685,fd=6),("nginx",pid=1469,fd=6))

$ curl -sI http://localhost
HTTP/1.1 200 OK
Server: nginx/1.24.0 (Ubuntu)
Date: Sat, 26 Dec 2026 10:49:27 GMT
Content-Type: text/html
Content-Length: 9638
Last-Modified: Sat, 26 Dec 2026 10:44:51 GMT
Connection: keep-alive
ETag: "6b2f9aa3-25a6"
Accept-Ranges: bytes


$ curl -s http://localhost/health
{"status":"ok","server":"nginx","host":"ip-10-0-1-216","time":"2026-12-26T10:49:27+00:00"}
$ curl -s http://localhost | grep -o '<title>[^<]*</title>'
<title>ignim | 포트폴리오</title>
```

| 확인 | 결과 | 의미 |
| --- | --- | --- |
| `$SSH_CLIENT` | `112.166.x.x` | 22번 규칙(/32)의 IP 와 같은 곳에서 접속 |
| 메타데이터 subnet / vpc | `subnet-01fbef774e7b9e3b9` / `vpc-0add29e6a7a700edf` | 직접 만든 VPC·서브넷 안 |
| `ip route` | `default via 10.0.1.1` | 서브넷 라우터로 나감 → 라우팅 테이블의 IGW 경로 |
| `resolvectl query example.com` | 주소 응답 | VPC DNS 동작 |
| **`curl https://example.com`** | **HTTP 200** (`HTTP/2 200`) | IGW 를 통해 바깥 HTTPS 가 된다 |
| user-data 로그 | `USER-DATA DONE 2026-12-26T10:44:58Z` | 첫 부팅 자동 설치 완료 (git clone 도 IGW 경유) |
| nginx | `active` / `enabled`, 0.0.0.0:80 LISTEN | 80번에서 대기, 재부팅 시 자동 시작 |
| **`curl -I http://localhost`** | **HTTP/1.1 200 OK** | 웹 서버 정상 |
| `/health` | `{"status":"ok",...}` | 상태 확인 경로 |
| `<title>` | `ignim | 포트폴리오` | 1-1 미션 사이트가 배포됨 |

## 6. 바깥에서 확인

### 6-1. 내 PC (집 인터넷)에서 curl + Microsoft Edge 캡처

```text
$ curl -sS -i http://54.116.143.114/   # 내 PC(집 인터넷)에서
HTTP/1.1 200 OK
Server: nginx/1.24.0 (Ubuntu)
Date: Sat, 26 Dec 2026 10:50:04 GMT
Content-Type: text/html
Content-Length: 9638
Last-Modified: Sat, 26 Dec 2026 10:44:51 GMT
Connection: keep-alive
ETag: "6b2f9aa3-25a6"
Accept-Ranges: bytes

<!DOCTYPE html>
<html lang="ko">


$ curl -sS -i http://54.116.143.114/health   # 내 PC(집 인터넷)에서
HTTP/1.1 200 OK
Server: nginx/1.24.0 (Ubuntu)
Date: Sat, 26 Dec 2026 10:50:04 GMT
Content-Type: application/json
Content-Length: 90
Connection: keep-alive
Cache-Control: no-store

{"status":"ok","server":"nginx","host":"ip-10-0-1-216","time":"2026-12-26T10:50:04+00:00"}

[캡처] http://54.116.143.114/ → HTTP 200 → shots/base-site.png
[캡처] http://54.116.143.114/health → HTTP 200 → shots/base-health.png
```

![외부 브라우저 접속](images/base-site.png)
![/health](images/base-health.png)

### 6-2. CloudShell (AWS 쪽, 우리 집이 아닌 공인 IP)에서

```text
$ curl -s https://checkip.amazonaws.com   # 지금 이 CloudShell 의 공인 IP (내 집 IP 아님)
3.39.223.88

$ curl -sI http://54.116.143.114/
HTTP/1.1 200 OK
Server: nginx/1.24.0 (Ubuntu)
Date: Sat, 26 Dec 2026 10:50:36 GMT
Content-Type: text/html
Content-Length: 9638

$ curl -s http://54.116.143.114/health
{"status":"ok","server":"nginx","host":"ip-10-0-1-216","time":"2026-12-26T10:50:36+00:00"}

$ timeout 8 bash -c '</dev/tcp/54.116.143.114/22'   # 22번(SSH)은 내 IP 만 허용했으므로 여기선 막혀야 함
연결 안 됨 (exit 124) - 보안 그룹이 막음

$ timeout 8 bash -c '</dev/tcp/54.116.143.114/3306'   # 열지 않은 포트
연결 안 됨 (exit 124)
```

- **누구나**: 우리 집과 다른 IP(`3.39.223.88`)에서도 80번 `200`, `/health` 정상.
- **22번은 내 IP 만**: CloudShell 에서 22번 연결은 시간 초과(`exit 124`) → 보안 그룹이 막는다. 열지 않은 3306 도 막힘.

## 7. (보너스) HTTPS — 무료 도메인 + Let's Encrypt

```text
$ aws ec2 authorize-security-group-ingress --group-id sg-022a8a6b9c37322b8 --protocol tcp --port 443 --cidr 0.0.0.0/0
------------------------------------------------
|         AuthorizeSecurityGroupIngress        |
+------------+-------+-------------------------+
|    Cidr    | Port  |          Rule           |
+------------+-------+-------------------------+
|  0.0.0.0/0 |  443  |  sgr-078f5a41a0c1c916c  |
+------------+-------+-------------------------+
```

```text
$ ssh ubuntu@54.116.143.114 'bash -s' < docker/back_to_host.sh
$ sudo docker rm -f codyssey-web
sudo: docker: command not found

$ sudo systemctl enable --now nginx 2>&1 | tail -n 1; systemctl is-active nginx
Executing: /usr/lib/systemd/systemd-sysv-install enable nginx
active

$ curl -s http://localhost/health
{"status":"ok","server":"nginx","host":"ip-10-0-1-216","time":"2026-12-26T10:51:16+00:00"}
$ ssh ubuntu@54.116.143.114 'bash enable_https.sh 54.116.143.114'
$ sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q certbot python3-certbot-nginx > /tmp/certbot_install.log 2>&1 && certbot --version
certbot 2.9.0
(exit 0)

$ dig +short 54-116-143-114.sslip.io || getent hosts 54-116-143-114.sslip.io
54.116.143.114
(exit 0)

nginx: configuration file /etc/nginx/nginx.conf test is successful
$ sudo certbot --nginx -d 54-116-143-114.sslip.io --non-interactive --agree-tos --register-unsafely-without-email --redirect 2>&1 | tail -n 12
These files will be updated when the certificate renews.
Certbot has set up a scheduled task to automatically renew this certificate in the background.

Deploying certificate
Successfully deployed certificate for 54-116-143-114.sslip.io to /etc/nginx/sites-enabled/default
Congratulations! You have successfully enabled HTTPS on https://54-116-143-114.sslip.io

- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
If you like Certbot, please consider supporting our work by:
 * Donating to ISRG / Let's Encrypt:   https://letsencrypt.org/donate
 * Donating to EFF:                    https://eff.org/donate-le
- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
(exit 0)

DOMAIN=54-116-143-114.sslip.io
$ sudo certbot certificates 2>&1 | grep -E 'Certificate Name|Domains|Expiry'
  Certificate Name: 54-116-143-114.sslip.io
    Domains: 54-116-143-114.sslip.io
    Expiry Date: 2027-03-26 09:53:04+00:00 (VALID: 89 days)
(exit 0)

$ curl -sSI https://54-116-143-114.sslip.io | head -n 3
HTTP/1.1 200 OK
Server: nginx/1.24.0 (Ubuntu)
Date: Sat, 26 Dec 2026 10:52:48 GMT
(exit 0)

$ curl -sSI http://54-116-143-114.sslip.io | head -n 3
HTTP/1.1 301 Moved Permanently
Server: nginx/1.24.0 (Ubuntu)
Date: Sat, 26 Dec 2026 10:52:48 GMT
(exit 0)

$ curl -s https://54-116-143-114.sslip.io/health
{"status":"ok","server":"nginx","host":"ip-10-0-1-216","time":"2026-12-26T10:52:48+00:00"}(exit 0)

$ echo | openssl s_client -connect 54-116-143-114.sslip.io:443 -servername 54-116-143-114.sslip.io 2>/dev/null | openssl x509 -noout -subject -issuer -dates
subject=CN = 54-116-143-114.sslip.io
issuer=C = US, O = Let's Encrypt, CN = YE2
notBefore=Dec 26 09:53:05 2026 GMT
notAfter=Mar 26 09:53:04 2027 GMT
(exit 0)

$ systemctl list-timers certbot.timer --no-pager | head -n 2
NEXT                        LEFT LAST PASSED UNIT          ACTIVATES
Sat 2026-12-26 21:29:58 UTC  10h -         - certbot.timer certbot.service
(exit 0)
```

> 첫 줄의 `sudo: docker: command not found` 는 원클릭 순서를 바꿔 HTTPS 를 Docker 보다 먼저 실행해서 생긴 것(아직 Docker 설치 전이라 지울 컨테이너가 없음). 영향 없음 — troubleshooting 3.

```text
$ curl -sS -i https://54-116-143-114.sslip.io/   # 내 PC(집 인터넷)에서
HTTP/1.1 200 OK
Server: nginx/1.24.0 (Ubuntu)
Date: Sat, 26 Dec 2026 10:52:50 GMT
Content-Type: text/html
Content-Length: 9638
Last-Modified: Sat, 26 Dec 2026 10:44:51 GMT
Connection: keep-alive
ETag: "6b2f9aa3-25a6"
Accept-Ranges: bytes

<!DOCTYPE html>
<html lang="ko">


$ curl -sS -i https://54-116-143-114.sslip.io/health   # 내 PC(집 인터넷)에서
HTTP/1.1 200 OK
Server: nginx/1.24.0 (Ubuntu)
Date: Sat, 26 Dec 2026 10:52:50 GMT
Content-Type: application/json
Content-Length: 90
Connection: keep-alive
Cache-Control: no-store

{"status":"ok","server":"nginx","host":"ip-10-0-1-216","time":"2026-12-26T10:52:50+00:00"}

$ curl -sSI http://54-116-143-114.sslip.io/   # http 로 오면 https 로 돌려보내는지
HTTP/1.1 301 Moved Permanently
Server: nginx/1.24.0 (Ubuntu)
Date: Sat, 26 Dec 2026 10:52:51 GMT
Content-Type: text/html

[캡처] https://54-116-143-114.sslip.io/ → HTTP 200 → shots/https-site.png
[캡처] https://54-116-143-114.sslip.io/health → HTTP 200 → shots/https-health.png
```

![HTTPS 접속](images/https-site.png)

- 도메인: `54-116-143-114.sslip.io` (IP 를 이름으로 바꿔 주는 무료 DNS, 따로 가입 없음)
- 인증서: Let's Encrypt `YE2` 발급, 유효 `2026-12-26 ~ 2027-03-26`, `certbot.timer` 로 자동 갱신 예약
- `http://` 로 오면 **301** 로 `https://` 로 보낸다 (`--redirect`)

## 8. (보너스) Docker — 같은 사이트를 컨테이너로

```text
$ ssh ubuntu@54.116.143.114 'bash -s' < docker/run_docker.sh
$ sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q docker.io > /tmp/docker_install.log 2>&1 && docker --version
Docker version 29.1.3, build 29.1.3-0ubuntu3~24.04.2

$ sudo systemctl is-active docker
active

$ sudo cp -r /var/www/html/. ~/web-docker/site/ && ls ~/web-docker ~/web-docker/site
/home/ubuntu/web-docker:
Dockerfile
nginx.conf
site

/home/ubuntu/web-docker/site:
css
images
index.html
js

$ cd ~/web-docker && sudo docker build -t codyssey-web:1.0 . 2>&1 | tail -n 4
 ---> Removed intermediate container 07d23743161e
 ---> 72c4bbb25606
Successfully built 72c4bbb25606
Successfully tagged codyssey-web:1.0

$ sudo docker images codyssey-web
IMAGE              ID             DISK USAGE   CONTENT SIZE   EXTRA
codyssey-web:1.0   72c4bbb25606       73.7MB           21MB        
WARNING: This output is designed for human readability. For machine-readable output, please use --format.

$ sudo systemctl stop nginx && sudo systemctl disable nginx 2>&1 | tail -n 1; systemctl is-active nginx
Removed "/etc/systemd/system/multi-user.target.wants/nginx.service".
inactive

$ sudo docker run -d --name codyssey-web --restart unless-stopped -p 80:80 codyssey-web:1.0
5eec94854f6cd505d80e01b88ed197163c5a19dd670aa9a986e563c88b53d547

$ sudo docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
NAMES          IMAGE              STATUS                            PORTS
codyssey-web   codyssey-web:1.0   Up 3 seconds (health: starting)   0.0.0.0:80->80/tcp, [::]:80->80/tcp

$ curl -sI http://localhost | head -n 3
HTTP/1.1 200 OK
Server: nginx/1.27.5
Date: Sat, 26 Dec 2026 10:53:40 GMT

$ curl -s http://localhost/health
{"status":"ok","server":"nginx-in-docker","host":"5eec94854f6c","time":"2026-12-26T10:53:40+00:00"}
```

```text
$ curl -sS -i http://54.116.143.114/   # 내 PC(집 인터넷)에서
HTTP/1.1 200 OK
Server: nginx/1.27.5
Date: Sat, 26 Dec 2026 10:53:41 GMT
Content-Type: text/html
Content-Length: 9638
Last-Modified: Sat, 26 Dec 2026 10:53:30 GMT
Connection: keep-alive
ETag: "6b2f9caa-25a6"
Accept-Ranges: bytes

<!DOCTYPE html>
<html lang="ko">


$ curl -sS -i http://54.116.143.114/health   # 내 PC(집 인터넷)에서
HTTP/1.1 200 OK
Server: nginx/1.27.5
Date: Sat, 26 Dec 2026 10:53:41 GMT
Content-Type: application/json
Content-Length: 99
Connection: keep-alive
Cache-Control: no-store

{"status":"ok","server":"nginx-in-docker","host":"5eec94854f6c","time":"2026-12-26T10:53:41+00:00"}

[캡처] http://54.116.143.114/ → HTTP 200 → shots/docker-site.png
[캡처] http://54.116.143.114/health → HTTP 200 → shots/docker-health.png
```

![Docker 컨테이너가 응답](images/docker-site.png)

- 호스트 Nginx 를 멈추고(`inactive`) 컨테이너 `codyssey-web:1.0`(nginx:1.27-alpine 기반, 73.7MB)이 `-p 80:80` 으로 받는다. 응답 헤더가 `Server: nginx/1.27.5`, `/health` 가 `nginx-in-docker` 로 바뀐 것이 증거.
- `--restart unless-stopped` + `HEALTHCHECK` (`/health` 를 30초마다 확인).
- 컨테이너가 80번을 쓰는 동안은 호스트 Nginx 의 HTTPS(443)는 쉬는 상태다 — 둘 중 하나만 80번을 쓸 수 있기 때문.

## 9. 정리와 확인 (deploy-user, CloudShell `infra/cs32_cleanup.sh`)

```text
$ aws ec2 disassociate-address --association-id eipassoc-08c049124ef83787f && aws ec2 release-address --allocation-id eipalloc-0bda67518cdd27245
(EIP 해제)

$ aws ec2 terminate-instances --instance-ids i-004ca2b24608b6cf8
shutting-down
(terminated)

$ aws ec2 delete-key-pair --key-name codyssey-web-key
True

$ aws ec2 delete-security-group --group-id sg-022a8a6b9c37322b8
True

$ aws ec2 disassociate-route-table --association-id rtbassoc-07ff69a3bc8512280 && aws ec2 delete-route-table --route-table-id rtb-066d011c4882ed119
(route table 삭제)

$ aws ec2 detach-internet-gateway --internet-gateway-id igw-0646655abfcc664ed --vpc-id vpc-0add29e6a7a700edf && aws ec2 delete-internet-gateway --internet-gateway-id igw-0646655abfcc664ed
(IGW 삭제)

$ aws ec2 delete-subnet --subnet-id subnet-01fbef774e7b9e3b9
(subnet 삭제)

$ aws ec2 delete-vpc --vpc-id vpc-0add29e6a7a700edf
(VPC 삭제)

===== 정리 후 다시 조회 =====

$ aws ec2 describe-instances --instance-ids i-004ca2b24608b6cf8
terminated

$ aws ec2 describe-volumes --volume-ids vol-00289b5cd809e8a39
aws: [ERROR]: An error occurred (InvalidVolume.NotFound) when calling the DescribeVolumes operation: The volume 'vol-00289b5cd809e8a39' does not exist.

$ aws ec2 describe-addresses --query 'length(Addresses)'
0

$ aws ec2 describe-internet-gateways --filters Name=tag:Project,Values=codyssey-3-2 --query 'length(InternetGateways)'
0

$ aws ec2 describe-vpcs --filters Name=tag:Project,Values=codyssey-3-2 --query 'length(Vpcs)'
0

$ aws ec2 describe-key-pairs --query 'length(KeyPairs)'
0

$ aws ec2 describe-volumes --query 'length(Volumes)'
0

$ aws ec2 describe-vpcs --query 'Vpcs[].{Id:VpcId,Default:IsDefault}'   # 남은 VPC 는 계정 기본 VPC 하나
--------------------------------------
|            DescribeVpcs            |
+----------+-------------------------+
|  Default |           Id            |
+----------+-------------------------+
|  True    |  vpc-0479715f42545fb0b  |
+----------+-------------------------+
```

의존 관계 **역순**(EIP → 인스턴스 → 키 페어 → 보안 그룹 → 라우팅 테이블 → IGW → 서브넷 → VPC)으로 지웠고, 재조회에서 인스턴스 `terminated`, 볼륨·EIP·키 페어·IGW·VPC(태그 기준) 모두 `0`, 남은 VPC 는 계정 기본 VPC 하나뿐이다. 자원별 표는 `cleanup-checklist.md`.
