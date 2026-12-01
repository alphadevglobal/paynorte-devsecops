#!/usr/bin/env bash
# DEMO: mostra o gate de SCA barrando uma dependência com CVE crítica.
# Injeta log4j-core 2.14.1 (Log4Shell, CVE-2021-44228, CVSS 10) numa CÓPIA do projeto
# e roda o mesmo comando do pipeline. O repositório não é alterado.
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cp "$ROOT/app/pom.xml" "$TMP/pom.xml"
perl -0pi -e 's#<dependencies>#<dependencies>\n    <dependency>\n      <groupId>org.apache.logging.log4j</groupId>\n      <artifactId>log4j-core</artifactId>\n      <version>2.14.1</version>\n    </dependency>#' "$TMP/pom.xml"

echo ">>> Dependência injetada na cópia temporária:"
grep -A3 'log4j-core' "$TMP/pom.xml"
echo
echo ">>> Rodando o gate do pipeline: trivy fs --severity CRITICAL --ignore-unfixed --exit-code 1"
trivy fs --scanners vuln --severity CRITICAL --ignore-unfixed --exit-code 1 --quiet "$TMP"
rc=$?
echo
if [ $rc -ne 0 ]; then
  echo "❌ PIPELINE FALHOU (exit $rc): dependência com vulnerabilidade CRÍTICA bloqueada antes do build da imagem."
else
  echo "⚠️  O gate não falhou — verifique a base do Trivy."
fi
exit $rc
