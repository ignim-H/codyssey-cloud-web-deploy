#!/usr/bin/env bash
# CloudShell (deploy-user): 최소 권한 확인 - 필요한 건 되고, 범위 밖은 거부되는지
export AWS_REGION=ap-northeast-2 AWS_DEFAULT_REGION=ap-northeast-2
say() { echo; echo "\$ $*"; }
say "aws sts get-caller-identity"; aws sts get-caller-identity
say "aws ec2 describe-vpcs --query 'length(Vpcs)'   # 허용"; aws ec2 describe-vpcs --query 'length(Vpcs)' 2>&1
say "aws iam list-users   # IAM 권한 없음 → 거부되어야 함"; aws iam list-users 2>&1 | tail -n 1
say "aws s3 ls   # S3 권한 없음 → 거부"; aws s3 ls 2>&1 | tail -n 1
say "aws ec2 describe-vpcs --region us-east-1   # 서울 외 리전 → 거부"; aws ec2 describe-vpcs --region us-east-1 2>&1 | tail -n 1
say "aws ec2 run-instances --instance-type t3.large --dry-run ...   # t3.micro 외 → 거부"
aws ec2 run-instances --dry-run --instance-type t3.large --image-id "$(aws ec2 describe-images --owners 099720109477 --filters 'Name=name,Values=ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*' --query 'sort_by(Images,&CreationDate)[-1].ImageId' --output text)" 2>&1 | tail -n 1 | cut -c1-160
