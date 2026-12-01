-- =====================================================================
-- 07_monitoramento.sql : consultas de monitoramento para o DBA (MariaDB 10.11)
-- Algumas consultas exigem privilégio PROCESS; em hospedagem compartilhada podem retornar
-- apenas as próprias sessões.
-- =====================================================================
SET NAMES utf8mb4;

-- 1. Conexões e consultas em execução há mais de 30 s
SHOW GLOBAL STATUS LIKE 'Threads_connected';
SHOW VARIABLES LIKE 'max_connections';
SELECT id, user, db, command, time AS segundos, state, LEFT(info, 120) AS consulta
  FROM information_schema.PROCESSLIST
 WHERE command <> 'Sleep' AND time > 30
 ORDER BY time DESC;

-- 2. Sessões bloqueadas e quem bloqueia (InnoDB)
SELECT r.trx_id AS trx_bloqueada, r.trx_mysql_thread_id AS sessao_bloqueada,
       b.trx_mysql_thread_id AS sessao_bloqueadora, LEFT(r.trx_query, 80) AS consulta_bloqueada
  FROM information_schema.INNODB_LOCK_WAITS w
  JOIN information_schema.INNODB_TRX b ON b.trx_id = w.blocking_trx_id
  JOIN information_schema.INNODB_TRX r ON r.trx_id = w.requesting_trx_id;

-- 3. Tamanho das tabelas e índices (planejamento de capacidade)
SELECT table_name AS tabela,
       ROUND(data_length  / 1024 / 1024, 2) AS dados_mb,
       ROUND(index_length / 1024 / 1024, 2) AS indices_mb,
       table_rows AS linhas_estimadas
  FROM information_schema.TABLES
 WHERE table_schema = DATABASE() AND table_type = 'BASE TABLE'
 ORDER BY data_length + index_length DESC;

-- 4. Índices por tabela (conferir redundâncias)
SELECT table_name, index_name, GROUP_CONCAT(column_name ORDER BY seq_in_index) AS colunas
  FROM information_schema.STATISTICS
 WHERE table_schema = DATABASE()
 GROUP BY table_name, index_name
 ORDER BY table_name, index_name;

-- 5. Taxa de acerto do buffer pool do InnoDB (alvo > 99%)
SELECT ROUND(100 * (1 - rd.v / NULLIF(rq.v, 0)), 2) AS buffer_pool_hit_pct
  FROM (SELECT variable_value + 0 AS v FROM information_schema.GLOBAL_STATUS
         WHERE variable_name = 'INNODB_BUFFER_POOL_READS') rd,
       (SELECT variable_value + 0 AS v FROM information_schema.GLOBAL_STATUS
         WHERE variable_name = 'INNODB_BUFFER_POOL_READ_REQUESTS') rq;

-- 6. Log de consultas lentas (ativar com o administrador do servidor)
SHOW VARIABLES LIKE 'slow_query_log%';
SHOW VARIABLES LIKE 'long_query_time';

-- 7. Auditoria: atividade por tabela nas últimas 24 h
SELECT tabela, operacao, COUNT(*) AS eventos
  FROM auditoria_log
 WHERE ocorrido_em > NOW() - INTERVAL 24 HOUR
 GROUP BY tabela, operacao
 ORDER BY eventos DESC;

-- 8. Atualização da tabela de resumo (agendar com EVENT ou cron, ex.: a cada hora)
--    CALL sp_atualizar_resumo_mensal();
--    -- com EVENT (exige event_scheduler=ON e privilégio EVENT):
--    -- CREATE EVENT ev_resumo_mensal ON SCHEDULE EVERY 1 HOUR DO CALL sp_atualizar_resumo_mensal();
