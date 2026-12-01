-- =====================================================================
-- 04_seguranca.sql : papéis e privilégios mínimos (MariaDB 10.11)
-- Requer privilégios CREATE USER / GRANT OPTION. Em hospedagem compartilhada (ex.: Locaweb)
-- o usuário do banco costuma NÃO ter esses privilégios: nesse caso este arquivo serve como
-- PROJETO de controle de acesso para um servidor com privilégios de administração.
-- As views de sessão ("RLS" emulada) ficam em 03_views.sql e funcionam em qualquer permissão.
-- Os GRANTs sem prefixo valem para o banco atualmente selecionado.
-- =====================================================================
SET NAMES utf8mb4;

-- ---------------------------------------------------------------------
-- Papéis e privilégios (exige CREATE USER / GRANT OPTION)
-- ---------------------------------------------------------------------
CREATE ROLE IF NOT EXISTS ecoquest_app;        -- API/aplicação em nome de estudantes
CREATE ROLE IF NOT EXISTS ecoquest_professor;  -- professores (validação)
CREATE ROLE IF NOT EXISTS ecoquest_leitura;    -- analistas / parceiros (só indicadores agregados)
CREATE ROLE IF NOT EXISTS ecoquest_backup;     -- rotina de backup

-- professor herda tudo que a aplicação pode fazer
GRANT ecoquest_app TO ecoquest_professor;

-- Exemplos de contas de login (defina senhas fortes fora do repositório):
--   CREATE USER 'svc_ecoquest_api'@'10.0.1.%' IDENTIFIED BY '<definir-no-cofre>' WITH MAX_USER_CONNECTIONS 50;
--   GRANT ecoquest_app TO 'svc_ecoquest_api'@'10.0.1.%';
--   SET DEFAULT ROLE ecoquest_app FOR 'svc_ecoquest_api'@'10.0.1.%';

-- Catálogos (somente leitura) para a aplicação

GRANT SELECT ON instituicao TO ecoquest_app;
GRANT SELECT ON grupo TO ecoquest_app;
GRANT SELECT ON papel TO ecoquest_app;
GRANT SELECT ON nivel TO ecoquest_app;
GRANT SELECT ON categoria_habito TO ecoquest_app;
GRANT SELECT ON habito TO ecoquest_app;
GRANT SELECT ON fator_emissao TO ecoquest_app;
GRANT SELECT ON conquista TO ecoquest_app;
GRANT SELECT ON desafio TO ecoquest_app;
GRANT SELECT ON conteudo_educativo TO ecoquest_app;

-- Privilégio por COLUNA: a aplicação nunca lê e-mail, hash, nome completo ou nascimento
GRANT SELECT (usuario_id, papel_id, instituicao_id, grupo_id, apelido, ativo, criado_em) ON usuario TO ecoquest_app;
-- professor também precisa do nome completo para conferir evidências
GRANT SELECT (nome_completo) ON usuario TO ecoquest_professor;

-- Views de indicadores e de sessão

GRANT SELECT ON vw_ranking_usuarios TO ecoquest_app;
GRANT SELECT ON vw_ranking_grupos TO ecoquest_app;
GRANT SELECT ON vw_impacto_por_categoria TO ecoquest_app;
GRANT SELECT ON vw_impacto_comunidade TO ecoquest_app;
GRANT SELECT ON vw_progresso_desafio TO ecoquest_app;
GRANT SELECT ON vw_meus_registros TO ecoquest_app;
GRANT SELECT ON vw_minhas_conquistas TO ecoquest_app;
GRANT SELECT ON vw_meus_conteudos TO ecoquest_app;
GRANT SELECT ON vw_minhas_adesoes TO ecoquest_app;
GRANT SELECT ON vw_ranking_usuarios TO ecoquest_leitura;
GRANT SELECT ON vw_ranking_grupos TO ecoquest_leitura;
GRANT SELECT ON vw_impacto_por_categoria TO ecoquest_leitura;
GRANT SELECT ON vw_impacto_comunidade TO ecoquest_leitura;
GRANT SELECT ON vw_progresso_desafio TO ecoquest_leitura;
GRANT SELECT ON resumo_impacto_mensal TO ecoquest_leitura;
GRANT SELECT ON resumo_impacto_mensal TO ecoquest_app;
GRANT SELECT ON vw_fila_validacao TO ecoquest_professor;

-- Escritas somente via procedures (SQL SECURITY DEFINER): a regra de negócio não pode ser contornada
GRANT EXECUTE ON PROCEDURE sp_registrar_habito  TO ecoquest_app;
GRANT EXECUTE ON PROCEDURE sp_aderir_desafio    TO ecoquest_app;
GRANT EXECUTE ON PROCEDURE sp_concluir_conteudo TO ecoquest_app;
GRANT EXECUTE ON FUNCTION  fn_autenticar        TO ecoquest_app;
GRANT EXECUTE ON FUNCTION  fn_usuario_sessao    TO ecoquest_app;
GRANT EXECUTE ON FUNCTION  fn_co2_evitado_usuario TO ecoquest_app;
GRANT EXECUTE ON PROCEDURE sp_validar_registro  TO ecoquest_professor;

-- Backup lógico (mysqldump com rotinas e triggers)
GRANT SELECT, SHOW VIEW, TRIGGER, LOCK TABLES, EVENT ON *.* TO ecoquest_backup;
-- (em servidor próprio, restrinja ao banco:  ON ecoquest.*)

-- Auditoria: nenhum papel de aplicação recebe privilégio sobre auditoria_log (só o dono do banco lê).

