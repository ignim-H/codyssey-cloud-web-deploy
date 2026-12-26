#!/usr/bin/env bash
# CloudShell: 만든 자원의 식별자·연결 관계·생성 시각 조회 (아키텍처 그림과 정리표의 근거)
. ~/codyssey32.env; export AWS_REGION=ap-northeast-2 AWS_DEFAULT_REGION=ap-northeast-2
say() { echo; echo "\$ $*"; }
say "aws ec2 describe-vpcs --vpc-ids $VPC"; aws ec2 describe-vpcs --vpc-ids "$VPC" --query 'Vpcs[0].{VpcId:VpcId,Cidr:CidrBlock,State:State,IsDefault:IsDefault}' --output table
say "aws ec2 describe-subnets --subnet-ids $SUBNET"; aws ec2 describe-subnets --subnet-ids "$SUBNET" --query 'Subnets[0].{SubnetId:SubnetId,Cidr:CidrBlock,AZ:AvailabilityZone,MapPublicIp:MapPublicIpOnLaunch,FreeIps:AvailableIpAddressCount}' --output table
say "aws ec2 describe-internet-gateways --internet-gateway-ids $IGW"; aws ec2 describe-internet-gateways --internet-gateway-ids "$IGW" --query 'InternetGateways[0].{IgwId:InternetGatewayId,AttachedVpc:Attachments[0].VpcId,State:Attachments[0].State}' --output table
say "aws ec2 describe-route-tables --route-table-ids $RTB"; aws ec2 describe-route-tables --route-table-ids "$RTB" --query 'RouteTables[0].{Routes:Routes[].{Dest:DestinationCidrBlock,Target:GatewayId,State:State},Subnets:Associations[].SubnetId}' --output json
say "aws ec2 describe-security-group-rules --filters Name=group-id,Values=$SG"; aws ec2 describe-security-group-rules --filters Name=group-id,Values="$SG" --query 'SecurityGroupRules[].{Rule:SecurityGroupRuleId,Egress:IsEgress,Proto:IpProtocol,From:FromPort,To:ToPort,Cidr:CidrIpv4}' --output table
say "aws ec2 describe-instances --instance-ids $IID"; aws ec2 describe-instances --instance-ids "$IID" --query 'Reservations[0].Instances[0].{Id:InstanceId,Type:InstanceType,State:State.Name,Launch:LaunchTime,Subnet:SubnetId,PrivateIp:PrivateIpAddress,PublicIp:PublicIpAddress,Key:KeyName}' --output table
say "aws ec2 describe-volumes --volume-ids $VOL"; aws ec2 describe-volumes --volume-ids "$VOL" --query 'Volumes[0].{Vol:VolumeId,Size:Size,Type:VolumeType,Created:CreateTime,DeleteOnTermination:Attachments[0].DeleteOnTermination}' --output table
say "aws ec2 describe-addresses --allocation-ids $EIPALLOC"; aws ec2 describe-addresses --allocation-ids "$EIPALLOC" --query 'Addresses[0].{Alloc:AllocationId,Ip:PublicIp,Instance:InstanceId,Assoc:AssociationId}' --output table
say "aws ec2 describe-key-pairs --key-names $KEY"; aws ec2 describe-key-pairs --key-names "$KEY" --query 'KeyPairs[0].{Key:KeyName,Id:KeyPairId,Type:KeyType,Created:CreateTime}' --output table
