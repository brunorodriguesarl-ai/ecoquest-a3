-- =====================================================================
-- 03_views.sql : views de relatório, indicadores e tabela de resumo (MariaDB 10.11)
-- As views expõem apenas o apelido (nunca nome completo / e-mail).
-- Requer MariaDB 10.2+ (funções de janela). Execute na aba SQL; não usa DELIMITER
-- exceto no bloco do procedimento ao final.
-- =====================================================================
SET NAMES utf8mb4;

-- Ranking individual de estudantes (nível calculado pela faixa de pontos)
CREATE OR REPLACE VIEW vw_ranking_usuarios AS
SELECT RANK() OVER (ORDER BY pu.pontos_totais DESC) AS posicao,
       u.usuario_id,
       u.apelido,
       i.nome                       AS instituicao,
       g.nome                       AS grupo,
       pu.pontos_totais,
       (SELECT nv.nome FROM nivel nv
         WHERE nv.pontos_minimos <= pu.pontos_totais
         ORDER BY nv.pontos_minimos DESC LIMIT 1) AS nivel,
       COALESCE(c.co2, 0)           AS co2_evitado_kg
FROM usuario u
JOIN papel pa              ON pa.papel_id = u.papel_id AND pa.nome = 'ESTUDANTE'
JOIN pontuacao_usuario pu  ON pu.usuario_id = u.usuario_id
JOIN instituicao i         ON i.instituicao_id = u.instituicao_id
LEFT JOIN grupo g          ON g.grupo_id = u.grupo_id
LEFT JOIN (
        SELECT r.usuario_id, SUM(r.co2_evitado_kg) AS co2
        FROM registro_habito r
        WHERE r.status = 'VALIDADO'
        GROUP BY r.usuario_id
     ) c ON c.usuario_id = u.usuario_id
WHERE u.ativo = 1;

-- Ranking coletivo por turma/grupo
CREATE OR REPLACE VIEW vw_ranking_grupos AS
SELECT RANK() OVER (ORDER BY SUM(pu.pontos_totais) DESC) AS posicao,
       g.grupo_id,
       g.nome                          AS grupo,
       i.nome                          AS instituicao,
       COUNT(u.usuario_id)             AS membros,
       SUM(pu.pontos_totais)           AS pontos_totais,
       ROUND(AVG(pu.pontos_totais), 1) AS media_pontos_por_membro,
       COALESCE(SUM(c.kg), 0)          AS co2_evitado_kg
FROM grupo g
JOIN instituicao i        ON i.instituicao_id = g.instituicao_id
JOIN usuario u            ON u.grupo_id = g.grupo_id AND u.ativo = 1
JOIN pontuacao_usuario pu ON pu.usuario_id = u.usuario_id
LEFT JOIN (
        SELECT usuario_id, SUM(co2_evitado_kg) AS kg
        FROM registro_habito
        WHERE status = 'VALIDADO'
        GROUP BY usuario_id
     ) c ON c.usuario_id = u.usuario_id
GROUP BY g.grupo_id, g.nome, i.nome;

-- Impacto por categoria de hábito
CREATE OR REPLACE VIEW vw_impacto_por_categoria AS
SELECT c.categoria_id,
       c.nome                                  AS categoria,
       COUNT(r.registro_id)                    AS registros_validados,
       COUNT(DISTINCT r.usuario_id)            AS usuarios,
       COALESCE(SUM(r.co2_evitado_kg), 0)      AS co2_evitado_kg,
       COALESCE(SUM(r.pontos_concedidos), 0)   AS pontos
FROM categoria_habito c
LEFT JOIN habito h          ON h.categoria_id = c.categoria_id
LEFT JOIN registro_habito r ON r.habito_id = h.habito_id AND r.status = 'VALIDADO'
GROUP BY c.categoria_id, c.nome;

-- Painel de impacto agregado da comunidade (uma linha, indicadores-chave)
CREATE OR REPLACE VIEW vw_impacto_comunidade AS
SELECT est.n                                              AS estudantes_ativos,
       eng.n30                                            AS estudantes_engajados_30d,
       ROUND(100 * eng.n30 / NULLIF(est.n, 0), 1)         AS taxa_engajamento_30d_pct,
       tot.regs                                           AS registros_validados,
       tot.co2                                            AS co2_evitado_kg,
       -- equivalência ilustrativa: ~22 kg de CO2 absorvidos por árvore/ano (referência didática)
       ROUND(tot.co2 / 22, 1)                             AS arvores_equivalentes_ano
FROM (SELECT COUNT(*) AS n
        FROM usuario u JOIN papel p ON p.papel_id = u.papel_id
       WHERE p.nome = 'ESTUDANTE' AND u.ativo = 1) est
CROSS JOIN (SELECT COUNT(DISTINCT r.usuario_id) AS n30
              FROM registro_habito r
             WHERE r.status = 'VALIDADO'
               AND r.data_ocorrencia >= CURDATE() - INTERVAL 30 DAY) eng
CROSS JOIN (SELECT COUNT(*) AS regs, COALESCE(SUM(co2_evitado_kg), 0) AS co2
              FROM registro_habito WHERE status = 'VALIDADO') tot;

-- Progresso dos desafios (coletivo: soma contra a meta; individual: quantos atingiram a meta)
CREATE OR REPLACE VIEW vw_progresso_desafio AS
SELECT d.desafio_id,
       d.titulo,
       d.tipo,
       d.meta_co2_kg,
       d.data_inicio,
       d.data_fim,
       CASE WHEN CURDATE() < d.data_inicio THEN 'AGENDADO'
            WHEN CURDATE() > d.data_fim    THEN 'ENCERRADO'
            ELSE 'EM_ANDAMENTO' END                                       AS situacao,
       COUNT(p.usuario_id)                                                AS participantes,
       COALESCE(SUM(p.co2), 0)                                            AS co2_total_kg,
       CASE WHEN d.tipo = 'COLETIVO'
            THEN ROUND(100 * COALESCE(SUM(p.co2), 0) / d.meta_co2_kg, 1) END AS pct_meta_coletiva,
       SUM(CASE WHEN p.co2 >= d.meta_co2_kg THEN 1 ELSE 0 END)            AS participantes_que_atingiram_meta
FROM desafio d
LEFT JOIN (
        SELECT d2.desafio_id, dp.usuario_id, COALESCE(SUM(r.co2_evitado_kg), 0) AS co2
        FROM desafio d2
        JOIN desafio_participante dp ON dp.desafio_id = d2.desafio_id
        LEFT JOIN registro_habito r
               ON r.usuario_id = dp.usuario_id
              AND r.status = 'VALIDADO'
              AND r.data_ocorrencia BETWEEN d2.data_inicio AND d2.data_fim
              AND (d2.categoria_id IS NULL
                   OR EXISTS (SELECT 1 FROM habito h
                               WHERE h.habito_id = r.habito_id AND h.categoria_id = d2.categoria_id))
        GROUP BY d2.desafio_id, dp.usuario_id
     ) p ON p.desafio_id = d.desafio_id
GROUP BY d.desafio_id, d.titulo, d.tipo, d.meta_co2_kg, d.data_inicio, d.data_fim;

-- Fila de validação dos professores
CREATE OR REPLACE VIEW vw_fila_validacao AS
SELECT r.registro_id,
       u.instituicao_id,
       u.apelido,
       h.nome            AS habito,
       r.quantidade,
       h.unidade_medida,
       r.data_ocorrencia,
       r.evidencia_url,
       r.registrado_em
FROM registro_habito r
JOIN usuario u ON u.usuario_id = r.usuario_id
JOIN habito h  ON h.habito_id = r.habito_id
WHERE r.status = 'PENDENTE'
ORDER BY r.registrado_em;

-- ---------------------------------------------------------------------
-- "Row-Level Security" emulada: views filtradas pelo usuário da sessão.
-- O MariaDB não possui RLS nativa. O backend faz  SET @app_usuario_id = <id>;  após o login,
-- e a aplicação consulta APENAS estas views (nunca as tabelas), vendo só as próprias linhas.
-- ---------------------------------------------------------------------
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_meus_registros AS
SELECT r.registro_id, r.usuario_id, h.nome AS habito, r.quantidade, h.unidade_medida,
       r.data_ocorrencia, r.status, r.pontos_concedidos, r.co2_evitado_kg, r.observacao
FROM registro_habito r
JOIN habito h ON h.habito_id = r.habito_id
WHERE r.usuario_id = fn_usuario_sessao();

CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_minhas_conquistas AS
SELECT uc.usuario_id, c.nome AS conquista, c.descricao, c.pontos_bonus, uc.data_obtencao
FROM usuario_conquista uc
JOIN conquista c ON c.conquista_id = uc.conquista_id
WHERE uc.usuario_id = fn_usuario_sessao();

CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_meus_conteudos AS
SELECT ucn.usuario_id, ce.titulo, ce.tipo, ucn.nota, ucn.concluido_em
FROM usuario_conteudo ucn
JOIN conteudo_educativo ce ON ce.conteudo_id = ucn.conteudo_id
WHERE ucn.usuario_id = fn_usuario_sessao();

CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_minhas_adesoes AS
SELECT dp.usuario_id, d.titulo, d.tipo, d.data_inicio, d.data_fim, dp.data_adesao
FROM desafio_participante dp
JOIN desafio d ON d.desafio_id = dp.desafio_id
WHERE dp.usuario_id = fn_usuario_sessao();


-- ---------------------------------------------------------------------
-- Tabela de resumo (substitui a visão materializada, que o MariaDB não possui).
-- É uma tabela DERIVADA (cache): pode ser apagada e recalculada a qualquer momento.
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS resumo_impacto_mensal;
CREATE TABLE resumo_impacto_mensal (
    mes             DATE          NOT NULL,
    categoria_id    INT           NOT NULL,
    categoria       VARCHAR(40)   NOT NULL,
    registros       INT           NOT NULL,
    usuarios        INT           NOT NULL,
    co2_evitado_kg  DECIMAL(14,3) NOT NULL,
    pontos          BIGINT        NOT NULL,
    atualizado_em   DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (mes, categoria_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

DELIMITER $$
CREATE OR REPLACE PROCEDURE sp_atualizar_resumo_mensal()
BEGIN
    DELETE FROM resumo_impacto_mensal;
    INSERT INTO resumo_impacto_mensal (mes, categoria_id, categoria, registros, usuarios, co2_evitado_kg, pontos)
    SELECT CAST(DATE_FORMAT(r.data_ocorrencia, '%Y-%m-01') AS DATE),
           c.categoria_id,
           c.nome,
           COUNT(*),
           COUNT(DISTINCT r.usuario_id),
           SUM(r.co2_evitado_kg),
           SUM(r.pontos_concedidos)
      FROM registro_habito r
      JOIN habito h           ON h.habito_id = r.habito_id
      JOIN categoria_habito c ON c.categoria_id = h.categoria_id
     WHERE r.status = 'VALIDADO'
     GROUP BY CAST(DATE_FORMAT(r.data_ocorrencia, '%Y-%m-01') AS DATE), c.categoria_id, c.nome;
END$$
DELIMITER ;
