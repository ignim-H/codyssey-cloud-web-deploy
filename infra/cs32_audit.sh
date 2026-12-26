#!/usr/bin/env bash
# 3-2 사후 점검 (root 또는 CloudTrail·EC2 읽기 권한이 있는 사용자로 CloudShell 에서)
#  1) CloudTrail 이벤트 기록: deploy-user 가 한 일 / 거부된 일
#  2) 모든 리전에 과금 자원이 남았는지 (인스턴스·볼륨·EIP·NAT·스냅샷·LB·기본 외 VPC)
export AWS_PAGER=""
DAY=${1:-$(date -u +%Y-%m-%d)}
OUT=~/audit32; mkdir -p $OUT
for R in ap-northeast-2 us-east-1; do
  aws cloudtrail lookup-events --region $R --start-time ${DAY}T00:00:00Z \
    --lookup-attributes AttributeKey=Username,AttributeValue=deploy-user --output json |
  jq -r --arg R $R '.Events[].CloudTrailEvent|fromjson|[.eventTime,$R,(.eventSource|split(".")[0]),.eventName,(.errorCode//"-")]|@tsv'
done | sort > $OUT/ct.tsv
echo "== events: $(wc -l < $OUT/ct.tsv)"
echo "== count by service / action / errorCode"; cut -f3,4,5 $OUT/ct.tsv | sort | uniq -c | sort -k2
echo "== denied calls (errorCode)"; awk -F'\t' '$5!="-"' $OUT/ct.tsv
echo "== write calls (create/modify/delete, no reads)"; awk -F'\t' '$4!~/^(Describe|Get|List|Lookup)/ && $5=="-"' $OUT/ct.tsv | cut -f1,3,4
echo "== remaining resources in every region"
for r in $(aws ec2 describe-regions --query 'Regions[].RegionName' --output text); do
  i=$(aws ec2 describe-instances --region $r --filters Name=instance-state-name,Values=pending,running,stopping,stopped --query 'length(Reservations[].Instances[])')
  v=$(aws ec2 describe-volumes --region $r --query 'length(Volumes)')
  e=$(aws ec2 describe-addresses --region $r --query 'length(Addresses)')
  n=$(aws ec2 describe-nat-gateways --region $r --filter Name=state,Values=pending,available --query 'length(NatGateways)')
  s=$(aws ec2 describe-snapshots --region $r --owner-ids self --query 'length(Snapshots)')
  l=$(aws elbv2 describe-load-balancers --region $r --query 'length(LoadBalancers)' 2>/dev/null || echo "?")
  c=$(aws ec2 describe-vpcs --region $r --filters Name=is-default,Values=false --query 'length(Vpcs)')
  echo "$r inst=$i vol=$v eip=$e nat=$n snap=$s lb=$l vpc_nondefault=$c"
done | tee $OUT/sweep.txt
echo "== regions not all zero:"; grep -vE 'inst=0 vol=0 eip=0 nat=0 snap=0 lb=0 vpc_nondefault=0' $OUT/sweep.txt || echo "(none)"
