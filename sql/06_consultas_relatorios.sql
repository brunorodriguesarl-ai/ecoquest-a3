-- =====================================================================
-- 06_consultas_relatorios.sql : consultas de relatório, procedures e transações
-- Execute bloco a bloco no phpMyAdmin (aba SQL) para demonstrar na apresentação.
-- (Há blocos de TESTE NEGATIVO que devem falhar de propósito: ficam comentados.)
-- =====================================================================
SET NAMES utf8mb4;

-- ---------------------------------------------------------------------
-- R1. Top 10 do ranking individual
-- ---------------------------------------------------------------------
SELECT * FROM vw_ranking_usuarios ORDER BY posicao, apelido LIMIT 10;

-- R2. Ranking por turma/grupo (desafios coletivos)
SELECT * FROM vw_ranking_grupos ORDER BY posicao;

-- R3. Painel de impacto da comunidade (KPIs do projeto)
SELECT * FROM vw_impacto_comunidade;

-- R4. Impacto por categoria de hábito
SELECT * FROM vw_impacto_por_categoria ORDER BY co2_evitado_kg DESC;

-- R5. Evolução mensal do CO2 evitado com variação percentual (função de janela LAG)
SELECT mes,
       SUM(co2_evitado_kg) AS co2_kg,
       ROUND(100 * (SUM(co2_evitado_kg) - LAG(SUM(co2_evitado_kg)) OVER (ORDER BY mes))
                 / NULLIF(LAG(SUM(co2_evitado_kg)) OVER (ORDER BY mes), 0), 1) AS variacao_pct
FROM resumo_impacto_mensal
GROUP BY mes
ORDER BY mes;

-- R6. Progresso dos desafios
SELECT desafio_id, titulo, tipo, situacao, participantes, co2_total_kg, meta_co2_kg,
       pct_meta_coletiva, participantes_que_atingiram_meta
FROM vw_progresso_desafio
ORDER BY desafio_id;

-- R7. Estudantes sem nenhum hábito validado nos últimos 14 dias (alerta de evasão)
SELECT u.usuario_id, u.apelido, i.nome AS instituicao
FROM usuario u
JOIN papel p        ON p.papel_id = u.papel_id AND p.nome = 'ESTUDANTE'
JOIN instituicao i  ON i.instituicao_id = u.instituicao_id
WHERE u.ativo = 1
  AND NOT EXISTS (SELECT 1 FROM registro_habito r
                  WHERE r.usuario_id = u.usuario_id
                    AND r.status = 'VALIDADO'
                    AND r.data_ocorrencia >= CURDATE() - INTERVAL 14 DAY);

-- R8. Hábito mais praticado em cada grupo (ROW_NUMBER no lugar de DISTINCT ON)
SELECT grupo, habito, vezes
FROM (
    SELECT g.nome AS grupo, h.nome AS habito, COUNT(*) AS vezes,
           ROW_NUMBER() OVER (PARTITION BY g.grupo_id ORDER BY COUNT(*) DESC, h.nome) AS rn
    FROM registro_habito r
    JOIN usuario u ON u.usuario_id = r.usuario_id
    JOIN grupo g   ON g.grupo_id = u.grupo_id
    JOIN habito h  ON h.habito_id = r.habito_id
    WHERE r.status = 'VALIDADO'
    GROUP BY g.grupo_id, g.nome, h.habito_id, h.nome
) t
WHERE rn = 1
ORDER BY grupo;

-- R9. Conquistas de cada estudante (GROUP_CONCAT no lugar de string_agg)
SELECT u.apelido,
       COUNT(uc.conquista_id) AS qtd_conquistas,
       GROUP_CONCAT(c.nome ORDER BY uc.data_obtencao SEPARATOR ', ') AS conquistas
FROM usuario u
JOIN papel p                   ON p.papel_id = u.papel_id AND p.nome = 'ESTUDANTE'
LEFT JOIN usuario_conquista uc ON uc.usuario_id = u.usuario_id
LEFT JOIN conquista c          ON c.conquista_id = uc.conquista_id
GROUP BY u.usuario_id, u.apelido
ORDER BY qtd_conquistas DESC, u.apelido;

-- R10. Relatório para gestores: impacto por instituição
SELECT i.nome                            AS instituicao,
       i.tipo,
       COUNT(DISTINCT u.usuario_id)      AS participantes,
       COUNT(r.registro_id)              AS registros_validados,
       COALESCE(SUM(r.co2_evitado_kg),0) AS co2_evitado_kg
FROM instituicao i
LEFT JOIN usuario u ON u.instituicao_id = i.instituicao_id
LEFT JOIN registro_habito r ON r.usuario_id = u.usuario_id AND r.status = 'VALIDADO'
GROUP BY i.instituicao_id, i.nome, i.tipo
ORDER BY co2_evitado_kg DESC;

-- R11. Taxa de rejeição por hábito (indicador antifraude)
SELECT h.nome AS habito,
       COUNT(*)                                                 AS avaliados,
       SUM(CASE WHEN r.status = 'REJEITADO' THEN 1 ELSE 0 END)  AS rejeitados,
       ROUND(100.0 * SUM(CASE WHEN r.status = 'REJEITADO' THEN 1 ELSE 0 END) / COUNT(*), 1) AS taxa_rejeicao_pct
FROM registro_habito r
JOIN habito h ON h.habito_id = r.habito_id
WHERE r.status <> 'PENDENTE' AND r.validado_por IS NOT NULL
GROUP BY h.habito_id, h.nome
ORDER BY taxa_rejeicao_pct DESC;

-- R12. Maiores sequências de dias consecutivos com hábitos validados (gaps and islands)
WITH dias AS (
    SELECT DISTINCT usuario_id, data_ocorrencia AS dia
    FROM registro_habito WHERE status = 'VALIDADO'
), numeradas AS (
    SELECT usuario_id, dia,
           ROW_NUMBER() OVER (PARTITION BY usuario_id ORDER BY dia) AS rn
    FROM dias
), ilhas AS (
    SELECT usuario_id, dia, DATE_SUB(dia, INTERVAL rn DAY) AS ilha
    FROM numeradas
)
SELECT u.apelido, MIN(i.dia) AS inicio, MAX(i.dia) AS fim, COUNT(*) AS dias_seguidos
FROM ilhas i JOIN usuario u ON u.usuario_id = i.usuario_id
GROUP BY u.apelido, i.usuario_id, i.ilha
ORDER BY dias_seguidos DESC, u.apelido
LIMIT 5;

-- R13. Fila de validação (visão do professor)
SELECT * FROM vw_fila_validacao WHERE instituicao_id = 1 LIMIT 10;

-- ---------------------------------------------------------------------
-- P. Uso das procedures e das regras de negócio
-- ---------------------------------------------------------------------
-- P1. Estudante 4 registra 12,5 km de transporte público (validação automática)
CALL sp_registrar_habito(4, 2, 12.5, CURDATE(), NULL, @id);
SELECT @id AS registro_criado;

-- P2. Professora Ana (id 2) valida o registro pendente mais antigo da instituição 1
SELECT MIN(r.registro_id) INTO @rid
  FROM registro_habito r JOIN usuario u ON u.usuario_id = r.usuario_id
 WHERE r.status = 'PENDENTE' AND u.instituicao_id = 1;
SELECT @rid AS registro_a_validar;
CALL sp_validar_registro(@rid, 2, TRUE, 'Evidência conferida');

-- P3. Autenticação (retorna o usuario_id ou NULL)
SELECT fn_autenticar('ana.souza@exemplo.com', 'Senha@123')    AS login_ok,
       fn_autenticar('ana.souza@exemplo.com', 'senha-errada') AS login_falho;

-- P4. CO2 evitado por um usuário em um período
SELECT fn_co2_evitado_usuario(4, CURDATE() - INTERVAL 30 DAY, CURDATE()) AS co2_ultimos_30_dias;

-- ---------------------------------------------------------------------
-- T. Transações, SAVEPOINT e integridade (demonstrar na apresentação)
-- ---------------------------------------------------------------------
-- T1. Falha parcial: o savepoint desfaz só o registro inválido
START TRANSACTION;
    CALL sp_registrar_habito(5, 1, 8.0, CURDATE(), NULL, @id1);        -- válido
    SAVEPOINT apos_primeiro;
    -- CALL sp_registrar_habito(5, 1, 999, CURDATE(), NULL, @id2);     -- ERRO: excede o máximo
    ROLLBACK TO SAVEPOINT apos_primeiro;                                -- desfaz apenas o inválido
COMMIT;                                                                 -- o primeiro permanece
-- (descomente a linha com ERRO para ver a mensagem: no InnoDB a instrução que falha é desfeita
--  e a transação continua, então o primeiro registro permanece)

-- T2. Relatório consistente: REPEATABLE READ (padrão do InnoDB) enxerga um "retrato" único
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;
START TRANSACTION;
    SELECT COUNT(*) AS registros_validados, SUM(co2_evitado_kg) AS co2
      FROM registro_habito WHERE status = 'VALIDADO';
    SELECT * FROM vw_impacto_por_categoria;
COMMIT;

-- T3. Concorrência (rodar em DUAS sessões/abas):
--   Sessão A: START TRANSACTION; CALL sp_validar_registro(<id>, 2, TRUE, NULL);   -- (não finalize)
--   Sessão B: CALL sp_validar_registro(<id>, 2, TRUE, NULL);                      -- espera o lock da linha
--   Sessão A: COMMIT;
--   Sessão B: falha com "Registro já foi processado" -> pontos nunca são creditados em duplicidade.

-- T4. Regras de integridade que DEVEM falhar (testes negativos; execute um por vez)
--   Autovalidação:        UPDATE registro_habito SET validado_por = usuario_id WHERE registro_id = 1;
--   Alterar quantidade:   UPDATE registro_habito SET quantidade = 99 WHERE registro_id = 1;
--   Data futura:          CALL sp_registrar_habito(4, 2, 1, CURDATE() + INTERVAL 1 DAY, NULL, @x);
--   Apagar log:           DELETE FROM auditoria_log;
--   Grupo de outra inst.: UPDATE usuario SET grupo_id = 3 WHERE usuario_id = 4;          -- FK composta
--   Vigência sobreposta:  INSERT INTO fator_emissao (habito_id, kg_co2_por_unidade, vigencia_inicio, fonte)
--                         VALUES (1, 0.2, '2026-01-01', 'teste');

-- T5. "RLS" por views: estudante 4 só enxerga os próprios registros
SET @app_usuario_id = 4;
SELECT DISTINCT usuario_id FROM vw_meus_registros;      -- retorna somente 4
SET @app_usuario_id = NULL;

-- ---------------------------------------------------------------------
-- X. Plano de execução (mostrar o uso dos índices)
-- ---------------------------------------------------------------------
EXPLAIN
SELECT registro_id, data_ocorrencia, co2_evitado_kg
FROM registro_habito
WHERE usuario_id = 4
ORDER BY data_ocorrencia DESC
LIMIT 20;                                   -- usa idx_registro_usuario_data (sem filesort)

ANALYZE
SELECT * FROM vw_fila_validacao LIMIT 20;   -- ANALYZE executa a consulta e mostra linhas lidas reais
