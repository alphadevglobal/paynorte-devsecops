#!/usr/bin/env bash
# Cria (de forma idempotente) o bucket S3 de estado do Terraform de UMA conta.
# É o "ovo e galinha" do Terraform: o bucket que guarda o estado não pode ser gerenciado
# pelo mesmo estado, por isso nasce aqui, com os controles mínimos:
#   versionamento (recupera estado corrompido) · criptografia · bloqueio público ·
#   só HTTPS · donos de objeto = bucket · versões antigas expiram em 90 dias.
# O lock de concorrência é o nativo do S3 (use_lockfile no backend), sem DynamoDB.
#
# Uso: scripts/bootstrap-tfstate.sh <perfil-aws> [regiao]
set -euo pipefail
PROFILE=${1:?informe o perfil AWS (ex.: paynorte-mgmt)}
REGION=${2:-sa-east-1}
ACCOUNT=$(aws sts get-caller-identity --profile "$PROFILE" --query Account --output text)
BUCKET="paynorte-tfstate-${ACCOUNT}"
aws_() { aws --profile "$PROFILE" --region "$REGION" "$@"; }

if aws_ s3api head-bucket --bucket "$BUCKET" 2>/dev/null; then
  echo "Bucket $BUCKET já existe; reaplicando controles."
else
  aws_ s3api create-bucket --bucket "$BUCKET" --create-bucket-configuration LocationConstraint="$REGION" >/dev/null
  echo "Bucket $BUCKET criado."
fi

aws_ s3api put-public-access-block --bucket "$BUCKET" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
aws_ s3api put-bucket-ownership-controls --bucket "$BUCKET" \
  --ownership-controls 'Rules=[{ObjectOwnership=BucketOwnerEnforced}]'
aws_ s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled
aws_ s3api put-bucket-encryption --bucket "$BUCKET" --server-side-encryption-configuration \
  '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"aws:kms"},"BucketKeyEnabled":true}]}'
aws_ s3api put-bucket-lifecycle-configuration --bucket "$BUCKET" --lifecycle-configuration \
  '{"Rules":[{"ID":"expira-versoes-antigas","Status":"Enabled","Filter":{},"NoncurrentVersionExpiration":{"NoncurrentDays":90},"AbortIncompleteMultipartUpload":{"DaysAfterInitiation":7}}]}'
aws_ s3api put-bucket-policy --bucket "$BUCKET" --policy "{
  \"Version\": \"2012-10-17\",
  \"Statement\": [{
    \"Sid\": \"DenyInsecureTransport\", \"Effect\": \"Deny\", \"Principal\": \"*\", \"Action\": \"s3:*\",
    \"Resource\": [\"arn:aws:s3:::${BUCKET}\", \"arn:aws:s3:::${BUCKET}/*\"],
    \"Condition\": {\"Bool\": {\"aws:SecureTransport\": \"false\"}}
  }]
}"
echo "OK: $BUCKET ($REGION) pronto para backend do Terraform."
