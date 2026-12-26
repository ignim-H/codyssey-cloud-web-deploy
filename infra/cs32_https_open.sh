#!/usr/bin/env bash
# CloudShell (보너스): HTTPS 용 443 번 열기
. ~/codyssey32.env; export AWS_REGION=ap-northeast-2
echo "\$ aws ec2 authorize-security-group-ingress --group-id $SG --protocol tcp --port 443 --cidr 0.0.0.0/0"
aws ec2 authorize-security-group-ingress --group-id "$SG" --ip-permissions "IpProtocol=tcp,FromPort=443,ToPort=443,IpRanges=[{CidrIp=0.0.0.0/0,Description=https-anyone}]" --query 'SecurityGroupRules[].{Rule:SecurityGroupRuleId,Port:FromPort,Cidr:CidrIpv4}' --output table
