#!/usr/bin/env bash
# CloudShell: 의존 관계 역순으로 정리 (EC2→EBS 자동 삭제, EIP 해제, 키 페어, SG, 라우팅, IGW, 서브넷, VPC) 후 다시 조회
. ~/codyssey32.env; export AWS_REGION=ap-northeast-2 AWS_DEFAULT_REGION=ap-northeast-2
say() { echo; echo "\$ $*"; }
say "aws ec2 disassociate-address --association-id $EIPASSOC && aws ec2 release-address --allocation-id $EIPALLOC"
aws ec2 disassociate-address --association-id "$EIPASSOC" && aws ec2 release-address --allocation-id "$EIPALLOC" && echo "(EIP 해제)"
say "aws ec2 terminate-instances --instance-ids $IID"; aws ec2 terminate-instances --instance-ids "$IID" --query 'TerminatingInstances[0].CurrentState.Name' --output text
aws ec2 wait instance-terminated --instance-ids "$IID" && echo "(terminated)"
say "aws ec2 delete-key-pair --key-name $KEY"; aws ec2 delete-key-pair --key-name "$KEY" --query Return --output text
say "aws ec2 delete-security-group --group-id $SG"; aws ec2 delete-security-group --group-id "$SG" --query Return --output text
say "aws ec2 disassociate-route-table --association-id $ASSOC && aws ec2 delete-route-table --route-table-id $RTB"
aws ec2 disassociate-route-table --association-id "$ASSOC" && aws ec2 delete-route-table --route-table-id "$RTB" && echo "(route table 삭제)"
say "aws ec2 detach-internet-gateway --internet-gateway-id $IGW --vpc-id $VPC && aws ec2 delete-internet-gateway --internet-gateway-id $IGW"
aws ec2 detach-internet-gateway --internet-gateway-id "$IGW" --vpc-id "$VPC" && aws ec2 delete-internet-gateway --internet-gateway-id "$IGW" && echo "(IGW 삭제)"
say "aws ec2 delete-subnet --subnet-id $SUBNET"; aws ec2 delete-subnet --subnet-id "$SUBNET" && echo "(subnet 삭제)"
say "aws ec2 delete-vpc --vpc-id $VPC"; aws ec2 delete-vpc --vpc-id "$VPC" && echo "(VPC 삭제)"
echo; echo "===== 정리 후 다시 조회 ====="
say "aws ec2 describe-instances --instance-ids $IID"; aws ec2 describe-instances --instance-ids "$IID" --query 'Reservations[0].Instances[0].State.Name' --output text
say "aws ec2 describe-volumes --volume-ids $VOL"; aws ec2 describe-volumes --volume-ids "$VOL" 2>&1 | tail -n 1
say "aws ec2 describe-addresses --query 'length(Addresses)'"; aws ec2 describe-addresses --query 'length(Addresses)'
say "aws ec2 describe-internet-gateways --filters Name=tag:Project,Values=codyssey-3-2 --query 'length(InternetGateways)'"; aws ec2 describe-internet-gateways --filters Name=tag:Project,Values=codyssey-3-2 --query 'length(InternetGateways)'
say "aws ec2 describe-vpcs --filters Name=tag:Project,Values=codyssey-3-2 --query 'length(Vpcs)'"; aws ec2 describe-vpcs --filters Name=tag:Project,Values=codyssey-3-2 --query 'length(Vpcs)'
say "aws ec2 describe-key-pairs --query 'length(KeyPairs)'"; aws ec2 describe-key-pairs --query 'length(KeyPairs)'
say "aws ec2 describe-volumes --query 'length(Volumes)'"; aws ec2 describe-volumes --query 'length(Volumes)'
