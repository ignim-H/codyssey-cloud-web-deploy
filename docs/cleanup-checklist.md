# 정리 체크리스트 (cleanup-checklist)

실습이 끝난 뒤 **의존 관계의 역순**으로 자원을 지우고, 다시 조회해서 남은 것이 없는지 확인했다. 출력 원문은 `run-log.md` 9장(정리)과 3·3-1장(생성)에 있다.

- 리전: 서울 `ap-northeast-2`
- 작업 계정: `deploy-user`
- 시각: UTC (한국 시간 = +9시간)

## 1. 자원표 — 생성 방식 · 과금 · 정리 후 상태

| 자원 | 식별자 | 생성 방식 | 생성 시각 (UTC) | 과금 | 정리 방법 (순서) | 정리 후 재조회 |
| --- | --- | --- | --- | --- | --- | --- |
| **Elastic IP** | `eipalloc-0bda67518cdd27245` / 54.116.143.114 (연결 `eipassoc-08c049124ef83787f`) | 직접 (`allocate-address` + `associate-address`) | 10:42 | **시간 단위**. 인스턴스에 연결돼 있어도, 연결이 끊겨 놀고 있어도 과금 | ① `disassociate-address` → `release-address` | `describe-addresses` 개수 **0** |
| **EC2 인스턴스** (t3.micro, Ubuntu 24.04) | `i-004ca2b24608b6cf8` | 직접 (`run-instances`, user-data 포함) | 10:41:58 (`LaunchTime`) | 실행 중 **초 단위** (최소 60초) | ② `terminate-instances` → `wait instance-terminated` | **terminated** |
| **EBS 루트 볼륨** (gp3 8GiB) | `vol-00289b5cd809e8a39` | 동반 (인스턴스 생성 때 자동, `DeleteOnTermination: True`) | 10:41:59.816 | **GB-월**. 인스턴스를 중지해도 과금 | ② 인스턴스 종료와 함께 자동 삭제 | `describe-volumes --volume-ids` → **InvalidVolume.NotFound**, 전체 **0** |
| 키 페어 (ed25519) | `codyssey-web-key` / `key-06b5663f13009d8a6` | 직접 (`import-key-pair`, 공개 키만) | 10:41:56.013 | 무료 | ③ `delete-key-pair` → `True` | `describe-key-pairs` **0** |
| 보안 그룹 | `codyssey-web-sg` / `sg-022a8a6b9c37322b8` (규칙: 80·443 전체, 22 내 IP /32) | 직접 | 10:41 | 무료 | ④ 인스턴스 종료 후 `delete-security-group` → `True` | 삭제됨 |
| 라우팅 테이블 | `rtb-066d011c4882ed119` (연결 `rtbassoc-07ff69a3bc8512280`, 경로 `0.0.0.0/0 → IGW`) | 직접 | 10:41 | 무료 | ⑤ `disassociate-route-table` → `delete-route-table` | 삭제됨 |
| **인터넷 게이트웨이** | `igw-0646655abfcc664ed` | 직접 (`create` + `attach`) | 10:41 | 무료. 다만 IGW로 나가는 데이터 전송은 GB 단위 과금 대상 | ⑥ `detach-internet-gateway` → `delete-internet-gateway` | 태그 기준 개수 **0** |
| 퍼블릭 서브넷 | `subnet-01fbef774e7b9e3b9` (10.0.1.0/24, 2a) | 직접 | 10:41 | 무료 | ⑦ `delete-subnet` | 삭제됨 |
| **VPC** | `vpc-0add29e6a7a700edf` (10.0.0.0/16) | 직접 (`create-vpc`) | 10:41 | 무료 | ⑧ `delete-vpc` | 태그 기준 개수 **0**. 남은 VPC는 계정 기본 `vpc-0479715f42545fb0b` 하나 |
| (참고) 인스턴스가 받은 자동 공인 IP | 서브넷 자동 할당 → EIP 연결 시 반납 | 동반 | 10:41 | 시간 단위 (EIP를 붙이기 전 몇 초) | EIP 연결과 함께 반납 | — |
| (참고) Let's Encrypt 인증서 | `54-116-143-114.sslip.io` | 직접 (certbot, 인스턴스 안) | 09:53 (`notBefore`) | 무료 | 인스턴스·볼륨 삭제와 함께 사라짐. 만료 2027-03-26 | — |

## 2. 왜 이 순서로 지웠나

| 순서 | 지운 것 | 먼저 지워야 하는 이유 |
| --- | --- | --- |
| ① | EIP | 인스턴스를 지우면 연결이 끊긴 EIP가 남는다. EIP는 **따로 해제하지 않으면 계속 과금**된다. 그래서 가장 먼저 해제했다 |
| ② | 인스턴스 (+EBS) | 보안 그룹·서브넷이 "사용 중"이라 인스턴스부터 없어져야 한다. `wait instance-terminated`로 완전히 끝날 때까지 기다렸다 |
| ③ | 키 페어 | 의존 관계는 없지만 남기지 않는다 |
| ④ | 보안 그룹 | 인스턴스 네트워크 인터페이스가 사라진 뒤에야 지울 수 있다 |
| ⑤ | 라우팅 테이블 | 서브넷 연결을 먼저 끊어야 지울 수 있다 |
| ⑥ | IGW | VPC에서 분리(detach)한 뒤에야 지울 수 있다 |
| ⑦ | 서브넷 | 안에 인터페이스가 없어야 지울 수 있다 |
| ⑧ | VPC | 위 자원이 모두 없어야 지울 수 있다 (기본 보안 그룹·기본 라우팅 테이블·기본 ACL은 함께 삭제) |

## 3. 체크리스트

- [x] **EC2**: `terminated`
- [x] **EBS**: 볼륨 NotFound, 전체 0개 (`DeleteOnTermination: True`)
- [x] **EIP**: 연결 해제 → 해제, 개수 0
- [x] **IGW**: 분리 → 삭제, 개수 0
- [x] **VPC**: 서브넷·라우팅 테이블·보안 그룹을 먼저 지운 뒤 삭제, 개수 0 (계정 기본 VPC만 남음)
- [x] 키 페어 0개. 개인 키는 내 PC `~/.ssh/codyssey-web-key`에만 있다.
- [x] 진단용 임시 SSH 규칙(`211.234.0.0/16`)은 원인을 확인한 즉시 `revoke`했다. 그 보안 그룹도 결국 삭제했다.
- [x] IAM: `deploy-user`와 정책은 실습용으로 남겨 두었다. 다음 실습이 없으면 root로 콘솔 접속을 끄거나 사용자를 삭제한다.
- [ ] (계정 단위) root 결제 화면에서 이번 사용량(인스턴스·EIP 약 15분)의 청구액과 크레딧 처리를 확인한다.

## 4. 다시 할 때 쓰는 명령

`infra/cs32_cleanup.sh` 하나로 위 ①~⑧과 재조회를 한 번에 한다. CloudShell 홈의 `~/codyssey32.env`(생성 스크립트가 남긴 ID 목록)를 읽어서 지운다.
