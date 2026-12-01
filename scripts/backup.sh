#!/usr/bin/env bash
# Backup lógico diário do EcoQuest (MariaDB) com retenção e verificação.
# Uso: DB=ecoquest DB_USER=svc_backup ./backup.sh   (senha via ~/.my.cnf, nunca na linha de comando)
# Em hospedagem compartilhada, sem acesso ao shell, use o phpMyAdmin: Exportar > Personalizado >
# marcar "Adicionar CREATE PROCEDURE / FUNCTION / EVENT" e "Adicionar CREATE TRIGGER".
set -euo pipefail

DB="${DB:-ecoquest}"
DEST="${DEST:-/var/backups/ecoquest}"
RETENCAO_DIAS="${RETENCAO_DIAS:-14}"
STAMP="$(date +%Y%m%d_%H%M%S)"
ARQ="${DEST}/${DB}_${STAMP}.sql.gz"

mkdir -p "${DEST}"
# --single-transaction: cópia consistente do InnoDB sem bloquear escritas
# --routines/--triggers/--events: inclui procedures, funções, triggers e eventos
# --master-data=2: grava a posição do binlog (base para recuperação até um instante)
mariadb-dump --single-transaction --routines --triggers --events --master-data=2 \
             --default-character-set=utf8mb4 "${DB}" | gzip -6 > "${ARQ}"

# verifica integridade do arquivo compactado
gzip -t "${ARQ}"
sha256sum "${ARQ}" > "${ARQ}.sha256"

# retenção
find "${DEST}" -name "${DB}_*.sql.gz*" -mtime +"${RETENCAO_DIAS}" -delete
echo "Backup concluído: ${ARQ}"
