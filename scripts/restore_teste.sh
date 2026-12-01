#!/usr/bin/env bash
# Teste mensal de restauração: restaura o último dump em um banco temporário e confere contagens.
set -euo pipefail

DB_TESTE="ecoquest_restore_teste"
DEST="${DEST:-/var/backups/ecoquest}"
ULTIMO="$(ls -1t "${DEST}"/ecoquest_*.sql.gz | head -n 1)"

sha256sum -c "${ULTIMO}.sha256"
mariadb -e "DROP DATABASE IF EXISTS ${DB_TESTE}; CREATE DATABASE ${DB_TESTE} CHARACTER SET utf8mb4;"
gunzip -c "${ULTIMO}" | mariadb "${DB_TESTE}"

mariadb -N "${DB_TESTE}" -e "SELECT CONCAT('usuarios=', COUNT(*)) FROM usuario;
                              SELECT CONCAT('registros=', COUNT(*)) FROM registro_habito;
                              SELECT CONCAT('rotinas=', COUNT(*)) FROM information_schema.ROUTINES
                               WHERE ROUTINE_SCHEMA = DATABASE();"
mariadb -e "DROP DATABASE ${DB_TESTE};"
echo "Restauração validada a partir de ${ULTIMO}"
