#!/usr/bin/env bash
# CloudShell (deploy-user, 서울): VPC → 퍼블릭 서브넷 → 인터넷 게이트웨이 → 라우팅(0.0.0.0/0→IGW) → 보안 그룹 → 키 페어 → EC2 + 고정 IP
#   bash infra/cs32_network.sh <내 공인 IP> <공개 키 파일>
set -euo pipefail
MYIP="$1"; PUB="$2"; N=codyssey-web; KEY=codyssey-web-key
export AWS_REGION=ap-northeast-2 AWS_DEFAULT_REGION=ap-northeast-2
tag() { echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=codyssey-3-2}]"; }
say() { echo; echo "\$ $*"; }
OUT=~/codyssey32.env; : > "$OUT"
say "aws ec2 create-vpc --cidr-block 10.0.0.0/16"
VPC=$(aws ec2 create-vpc --cidr-block 10.0.0.0/16 --tag-specifications "$(tag vpc $N-vpc)" --query Vpc.VpcId --output text); echo "$VPC"
aws ec2 modify-vpc-attribute --vpc-id "$VPC" --enable-dns-hostnames '{"Value":true}'
say "aws ec2 create-subnet --vpc-id $VPC --cidr-block 10.0.1.0/24 --availability-zone ap-northeast-2a"
SUBNET=$(aws ec2 create-subnet --vpc-id "$VPC" --cidr-block 10.0.1.0/24 --availability-zone ap-northeast-2a --tag-specifications "$(tag subnet $N-public-a)" --query Subnet.SubnetId --output text); echo "$SUBNET"
say "aws ec2 modify-subnet-attribute --subnet-id $SUBNET --map-public-ip-on-launch"
aws ec2 modify-subnet-attribute --subnet-id "$SUBNET" --map-public-ip-on-launch && echo "(퍼블릭 IP 자동 할당 켬)"
say "aws ec2 create-internet-gateway && aws ec2 attach-internet-gateway"
IGW=$(aws ec2 create-internet-gateway --tag-specifications "$(tag internet-gateway $N-igw)" --query InternetGateway.InternetGatewayId --output text); echo "$IGW"
aws ec2 attach-internet-gateway --internet-gateway-id "$IGW" --vpc-id "$VPC" && echo "(attached to $VPC)"
say "aws ec2 create-route-table --vpc-id $VPC; create-route 0.0.0.0/0 -> $IGW; associate-route-table $SUBNET"
RTB=$(aws ec2 create-route-table --vpc-id "$VPC" --tag-specifications "$(tag route-table $N-public-rt)" --query RouteTable.RouteTableId --output text); echo "$RTB"
aws ec2 create-route --route-table-id "$RTB" --destination-cidr-block 0.0.0.0/0 --gateway-id "$IGW" --output text
ASSOC=$(aws ec2 associate-route-table --route-table-id "$RTB" --subnet-id "$SUBNET" --query AssociationId --output text); echo "$ASSOC"
say "aws ec2 create-security-group $N-sg; 80 <- 0.0.0.0/0, 22 <- ${MYIP}/32"
SG=$(aws ec2 create-security-group --group-name $N-sg --description "codyssey 3-2 web: 80 from anywhere, 22 from my IP only" --vpc-id "$VPC" --tag-specifications "$(tag security-group $N-sg)" --query GroupId --output text); echo "$SG"
aws ec2 authorize-security-group-ingress --group-id "$SG" --ip-permissions \
  "IpProtocol=tcp,FromPort=80,ToPort=80,IpRanges=[{CidrIp=0.0.0.0/0,Description=http-anyone}]" \
  "IpProtocol=tcp,FromPort=22,ToPort=22,IpRanges=[{CidrIp=${MYIP}/32,Description=ssh-my-ip-only}]" \
  --query 'SecurityGroupRules[].{Rule:SecurityGroupRuleId,Port:FromPort,Cidr:CidrIpv4}' --output table
say "aws ec2 import-key-pair --key-name $KEY --public-key-material fileb://$PUB"
aws ec2 import-key-pair --key-name "$KEY" --public-key-material "fileb://$PUB" --tag-specifications "$(tag key-pair $KEY)" --query '{KeyName:KeyName,KeyPairId:KeyPairId}' --output text
AMI=$(aws ec2 describe-images --owners 099720109477 --filters "Name=name,Values=ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*" "Name=state,Values=available" --query 'sort_by(Images,&CreationDate)[-1].ImageId' --output text)
say "aws ec2 run-instances --image-id $AMI (Ubuntu 24.04) --instance-type t3.micro --subnet-id $SUBNET --security-group-ids $SG --user-data file://server/user-data.sh"
IID=$(aws ec2 run-instances --image-id "$AMI" --instance-type t3.micro --key-name "$KEY" --subnet-id "$SUBNET" --security-group-ids "$SG" \
  --user-data file://server/user-data.sh --credit-specification CpuCredits=standard --metadata-options HttpTokens=required \
  --block-device-mappings '[{"DeviceName":"/dev/sda1","Ebs":{"VolumeSize":8,"VolumeType":"gp3","DeleteOnTermination":true}}]' \
  --tag-specifications "$(tag instance $N-ec2)" "$(tag volume $N-root)" --query 'Instances[0].InstanceId' --output text); echo "$IID"
aws ec2 wait instance-running --instance-ids "$IID" && echo "(running)"
say "aws ec2 allocate-address && associate-address   # 고정 공인 IP (HTTPS 도메인이 IP 에 묶이므로)"
read -r EIPALLOC EIP < <(aws ec2 allocate-address --domain vpc --tag-specifications "$(tag elastic-ip $N-eip)" --query '[AllocationId,PublicIp]' --output text); echo "$EIPALLOC $EIP"
EIPASSOC=$(aws ec2 associate-address --allocation-id "$EIPALLOC" --instance-id "$IID" --query AssociationId --output text); echo "$EIPASSOC"
VOL=$(aws ec2 describe-instances --instance-ids "$IID" --query 'Reservations[0].Instances[0].BlockDeviceMappings[0].Ebs.VolumeId' --output text)
printf 'VPC=%s\nSUBNET=%s\nIGW=%s\nRTB=%s\nASSOC=%s\nSG=%s\nKEY=%s\nIID=%s\nVOL=%s\nEIPALLOC=%s\nEIPASSOC=%s\nIP=%s\n' "$VPC" "$SUBNET" "$IGW" "$RTB" "$ASSOC" "$SG" "$KEY" "$IID" "$VOL" "$EIPALLOC" "$EIPASSOC" "$EIP" | tee "$OUT"
