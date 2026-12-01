-- =====================================================================
-- 02_funcoes_triggers.sql : regras de negócio no banco (MariaDB 10.11)
-- Usa DELIMITER: no phpMyAdmin execute pela aba SQL (ele reconhece DELIMITER)
-- ou importe o arquivo. No cliente de linha de comando: mysql < arquivo.
-- Se aparecer o erro 1419 ("You do not have the SUPER privilege and binary logging
-- is enabled"), peça ao suporte para habilitar log_bin_trust_function_creators=1
-- ou execute o projeto em um MariaDB local/Docker.
-- =====================================================================
SET NAMES utf8mb4;
DELIMITER $$

-- ---------------------------------------------------------------------
-- A. Utilitários de sessão e senha
-- ---------------------------------------------------------------------
-- O backend informa o usuário logado:  SET @app_usuario_id = <id>;
CREATE OR REPLACE FUNCTION fn_usuario_sessao() RETURNS BIGINT
    NOT DETERMINISTIC NO SQL
    RETURN @app_usuario_id$$

-- Impede que uma sessão autenticada como X aja em nome de Y
CREATE OR REPLACE PROCEDURE sp_validar_sessao(IN p_usuario BIGINT)
BEGIN
    IF @app_usuario_id IS NOT NULL AND @app_usuario_id <> p_usuario THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Sessão não autorizada a agir em nome de outro usuário';
    END IF;
END$$

-- Hash com salt aleatório, no formato  salt$sha256hex.
-- ATENÇÃO: SHA-256 com salt serve para demonstração. Em produção o hash deve ser gerado
-- na aplicação com bcrypt/Argon2 e apenas armazenado nesta coluna.
CREATE OR REPLACE FUNCTION fn_hash_senha(p_senha VARCHAR(200)) RETURNS VARCHAR(200)
    NOT DETERMINISTIC NO SQL
BEGIN
    DECLARE v_salt CHAR(16);
    SET v_salt = SUBSTRING(MD5(UUID()), 1, 16);
    RETURN CONCAT(v_salt, '$', SHA2(CONCAT(v_salt, p_senha), 256));
END$$

-- Autenticação: o hash nunca sai do banco. Retorna o usuario_id ou NULL.
CREATE OR REPLACE FUNCTION fn_autenticar(p_email VARCHAR(160), p_senha VARCHAR(200)) RETURNS BIGINT
    NOT DETERMINISTIC READS SQL DATA
BEGIN
    DECLARE v_id BIGINT DEFAULT NULL;
    DECLARE v_hash VARCHAR(200) DEFAULT NULL;
    SELECT usuario_id, senha_hash INTO v_id, v_hash
      FROM usuario
     WHERE email = LOWER(p_email) AND ativo = 1
     LIMIT 1;
    IF v_id IS NULL THEN
        RETURN NULL;
    END IF;
    IF SHA2(CONCAT(SUBSTRING_INDEX(v_hash, '$', 1), p_senha), 256) = SUBSTRING_INDEX(v_hash, '$', -1) THEN
        RETURN v_id;
    END IF;
    RETURN NULL;
END$$

-- ---------------------------------------------------------------------
-- B. Funções de domínio
-- ---------------------------------------------------------------------
-- CO2 evitado por um usuário (somente registros validados), com período opcional
CREATE OR REPLACE FUNCTION fn_co2_evitado_usuario(p_usuario BIGINT, p_ini DATE, p_fim DATE) RETURNS DECIMAL(14,3)
    NOT DETERMINISTIC READS SQL DATA
BEGIN
    DECLARE v_total DECIMAL(14,3);
    SELECT COALESCE(SUM(co2_evitado_kg), 0) INTO v_total
      FROM registro_habito
     WHERE usuario_id = p_usuario
       AND status = 'VALIDADO'
       AND (p_ini IS NULL OR data_ocorrencia >= p_ini)
       AND (p_fim IS NULL OR data_ocorrencia <= p_fim);
    RETURN v_total;
END$$

-- Concede conquistas ainda não obtidas e soma o bônus de pontos
CREATE OR REPLACE PROCEDURE sp_verificar_conquistas(IN p_usuario BIGINT)
BEGIN
    DECLARE v_total INT DEFAULT 0;
    DECLARE v_co2   DECIMAL(14,3) DEFAULT 0;
    DECLARE v_pts   INT DEFAULT 0;
    DECLARE v_bonus INT DEFAULT 0;

    SELECT COUNT(*), COALESCE(SUM(co2_evitado_kg), 0) INTO v_total, v_co2
      FROM registro_habito
     WHERE usuario_id = p_usuario AND status = 'VALIDADO';

    SELECT COALESCE(MAX(pontos_totais), 0) INTO v_pts
      FROM pontuacao_usuario WHERE usuario_id = p_usuario;

    -- bônus das conquistas que serão concedidas agora
    SELECT COALESCE(SUM(c.pontos_bonus), 0) INTO v_bonus
      FROM conquista c
     WHERE c.ativa = 1
       AND NOT EXISTS (SELECT 1 FROM usuario_conquista uc
                        WHERE uc.usuario_id = p_usuario AND uc.conquista_id = c.conquista_id)
       AND (   (c.criterio_tipo = 'TOTAL_REGISTROS' AND v_total >= c.criterio_valor)
            OR (c.criterio_tipo = 'CO2_ACUMULADO'   AND v_co2   >= c.criterio_valor)
            OR (c.criterio_tipo = 'PONTOS'          AND v_pts   >= c.criterio_valor));

    INSERT INTO usuario_conquista (usuario_id, conquista_id)
    SELECT p_usuario, c.conquista_id
      FROM conquista c
     WHERE c.ativa = 1
       AND NOT EXISTS (SELECT 1 FROM usuario_conquista uc
                        WHERE uc.usuario_id = p_usuario AND uc.conquista_id = c.conquista_id)
       AND (   (c.criterio_tipo = 'TOTAL_REGISTROS' AND v_total >= c.criterio_valor)
            OR (c.criterio_tipo = 'CO2_ACUMULADO'   AND v_co2   >= c.criterio_valor)
            OR (c.criterio_tipo = 'PONTOS'          AND v_pts   >= c.criterio_valor));

    IF v_bonus > 0 THEN
        UPDATE pontuacao_usuario
           SET pontos_totais = pontos_totais + v_bonus, atualizado_em = NOW()
         WHERE usuario_id = p_usuario;
    END IF;
END$$

-- Credita (delta > 0) ou estorna (delta < 0) pontos e reavalia conquistas
CREATE OR REPLACE PROCEDURE sp_creditar_pontos(IN p_usuario BIGINT, IN p_delta INT)
BEGIN
    UPDATE pontuacao_usuario
       SET pontos_totais = GREATEST(0, pontos_totais + p_delta), atualizado_em = NOW()
     WHERE usuario_id = p_usuario;
    CALL sp_verificar_conquistas(p_usuario);
END$$

-- Impede vigências sobrepostas de fator de emissão do mesmo hábito (substitui o EXCLUDE)
CREATE OR REPLACE PROCEDURE sp_checar_vigencia(IN p_id BIGINT, IN p_habito INT, IN p_ini DATE, IN p_fim DATE)
BEGIN
    DECLARE v_n INT DEFAULT 0;
    SELECT COUNT(*) INTO v_n
      FROM fator_emissao f
     WHERE f.habito_id = p_habito
       AND f.fator_id <> COALESCE(p_id, 0)
       AND COALESCE(f.vigencia_fim, '9999-12-31') >= p_ini
       AND COALESCE(p_fim, '9999-12-31') >= f.vigencia_inicio;
    IF v_n > 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Vigência do fator se sobrepõe a outra do mesmo hábito';
    END IF;
END$$

-- Gravação na trilha de auditoria
CREATE OR REPLACE PROCEDURE sp_auditar(IN p_tabela VARCHAR(60), IN p_op CHAR(1), IN p_pk VARCHAR(60),
                                       IN p_antigo LONGTEXT, IN p_novo LONGTEXT)
BEGIN
    INSERT INTO auditoria_log (tabela, operacao, registro_pk, usuario_banco, usuario_app, dados_antigos, dados_novos)
    VALUES (p_tabela, p_op, p_pk, CURRENT_USER(), @app_usuario_id, p_antigo, p_novo);
END$$

-- ---------------------------------------------------------------------
-- C. Triggers de regra de negócio
-- ---------------------------------------------------------------------
-- C1. E-mail sempre em minúsculas
CREATE OR REPLACE TRIGGER trg_usuario_email_ins BEFORE INSERT ON usuario
FOR EACH ROW
BEGIN
    SET NEW.email = LOWER(NEW.email);
END$$

CREATE OR REPLACE TRIGGER trg_usuario_email_upd BEFORE UPDATE ON usuario
FOR EACH ROW
BEGIN
    SET NEW.email = LOWER(NEW.email);
END$$

-- C2. Todo usuário nasce com uma linha de pontuação zerada
CREATE OR REPLACE TRIGGER trg_usuario_pontuacao_init AFTER INSERT ON usuario
FOR EACH ROW
BEGIN
    INSERT INTO pontuacao_usuario (usuario_id) VALUES (NEW.usuario_id);
END$$

-- C3. Vigências de fator de emissão sem sobreposição
CREATE OR REPLACE TRIGGER trg_fator_vigencia_ins BEFORE INSERT ON fator_emissao
FOR EACH ROW
BEGIN
    CALL sp_checar_vigencia(NULL, NEW.habito_id, NEW.vigencia_inicio, NEW.vigencia_fim);
END$$

CREATE OR REPLACE TRIGGER trg_fator_vigencia_upd BEFORE UPDATE ON fator_emissao
FOR EACH ROW
BEGIN
    CALL sp_checar_vigencia(OLD.fator_id, NEW.habito_id, NEW.vigencia_inicio, NEW.vigencia_fim);
END$$

-- C4. BEFORE INSERT em registro_habito: valida regras e calcula pontos / CO2
CREATE OR REPLACE TRIGGER trg_registro_calcular BEFORE INSERT ON registro_habito
FOR EACH ROW
BEGIN
    DECLARE v_n      INT DEFAULT 0;
    DECLARE v_pontos DECIMAL(6,2);
    DECLARE v_max    DECIMAL(10,2);
    DECLARE v_exige  TINYINT(1);
    DECLARE v_ativo  TINYINT(1);
    DECLARE v_fator  DECIMAL(8,4) DEFAULT NULL;

    SELECT COUNT(*) INTO v_n FROM habito WHERE habito_id = NEW.habito_id;
    IF v_n = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Hábito inexistente';
    END IF;

    SELECT pontos_por_unidade, quantidade_maxima, exige_validacao, ativo
      INTO v_pontos, v_max, v_exige, v_ativo
      FROM habito WHERE habito_id = NEW.habito_id;

    IF v_ativo = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Hábito inativo';
    END IF;
    IF NEW.quantidade > v_max THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Quantidade acima do máximo permitido para este hábito';
    END IF;
    IF NEW.data_ocorrencia > CURDATE() THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A data da ocorrência não pode estar no futuro';
    END IF;
    IF NEW.data_ocorrencia < CURDATE() - INTERVAL 90 DAY THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Registros retroativos são limitados a 90 dias';
    END IF;

    -- fator de emissão vigente NA DATA DA OCORRÊNCIA (garante histórico consistente)
    SELECT kg_co2_por_unidade INTO v_fator
      FROM fator_emissao
     WHERE habito_id = NEW.habito_id
       AND vigencia_inicio <= NEW.data_ocorrencia
       AND (vigencia_fim IS NULL OR vigencia_fim >= NEW.data_ocorrencia)
     LIMIT 1;
    IF v_fator IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Sem fator de emissão vigente para este hábito na data';
    END IF;

    SET NEW.pontos_concedidos = ROUND(NEW.quantidade * v_pontos, 0);
    SET NEW.co2_evitado_kg    = ROUND(NEW.quantidade * v_fator, 3);

    -- o cliente nunca escolhe o status inicial: hábitos "verificáveis pelo sistema" são
    -- validados automaticamente; os demais sempre entram como PENDENTE
    IF v_exige = 1 THEN
        SET NEW.status = 'PENDENTE';
        SET NEW.validado_em = NULL;
        SET NEW.validado_por = NULL;
    ELSE
        SET NEW.status = 'VALIDADO';
        SET NEW.validado_em = NOW();
        SET NEW.validado_por = NULL;
    END IF;
END$$

-- C5. BEFORE UPDATE em registro_habito: campos de fato são imutáveis
CREATE OR REPLACE TRIGGER trg_registro_imutavel BEFORE UPDATE ON registro_habito
FOR EACH ROW
BEGIN
    IF NOT (NEW.usuario_id        <=> OLD.usuario_id)
    OR NOT (NEW.habito_id         <=> OLD.habito_id)
    OR NOT (NEW.quantidade        <=> OLD.quantidade)
    OR NOT (NEW.data_ocorrencia   <=> OLD.data_ocorrencia)
    OR NOT (NEW.pontos_concedidos <=> OLD.pontos_concedidos)
    OR NOT (NEW.co2_evitado_kg    <=> OLD.co2_evitado_kg) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Campos do registro são imutáveis; apenas o status pode ser alterado';
    END IF;
    IF NEW.status = 'PENDENTE' AND OLD.status <> 'PENDENTE' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Registro já avaliado não pode voltar a PENDENTE';
    END IF;
    IF NEW.validado_por IS NOT NULL AND NEW.validado_por = NEW.usuario_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Ninguém pode validar o próprio registro';
    END IF;
END$$

-- C6. AFTER INSERT / AFTER UPDATE: credita ou estorna pontos
CREATE OR REPLACE TRIGGER trg_registro_pontuar_ins AFTER INSERT ON registro_habito
FOR EACH ROW
BEGIN
    IF NEW.status = 'VALIDADO' THEN
        CALL sp_creditar_pontos(NEW.usuario_id, NEW.pontos_concedidos);
    END IF;
END$$

CREATE OR REPLACE TRIGGER trg_registro_pontuar_upd AFTER UPDATE ON registro_habito
FOR EACH ROW
BEGIN
    IF OLD.status <> 'VALIDADO' AND NEW.status = 'VALIDADO' THEN
        CALL sp_creditar_pontos(NEW.usuario_id, NEW.pontos_concedidos);
    ELSEIF OLD.status = 'VALIDADO' AND NEW.status <> 'VALIDADO' THEN
        CALL sp_creditar_pontos(NEW.usuario_id, -NEW.pontos_concedidos);   -- estorno
    END IF;
END$$

-- C7. Conclusão de conteúdo educativo gera pontos
CREATE OR REPLACE TRIGGER trg_conteudo_concluido AFTER INSERT ON usuario_conteudo
FOR EACH ROW
BEGIN
    DECLARE v_pts INT DEFAULT 0;
    SELECT pontos_conclusao INTO v_pts FROM conteudo_educativo WHERE conteudo_id = NEW.conteudo_id;
    CALL sp_creditar_pontos(NEW.usuario_id, v_pts);
END$$

-- C8. O log de auditoria é append-only
CREATE OR REPLACE TRIGGER trg_auditoria_no_update BEFORE UPDATE ON auditoria_log
FOR EACH ROW
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'auditoria_log é somente de inserção (append-only)'$$

CREATE OR REPLACE TRIGGER trg_auditoria_no_delete BEFORE DELETE ON auditoria_log
FOR EACH ROW
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'auditoria_log é somente de inserção (append-only)'$$

-- ---------------------------------------------------------------------
-- D. Stored procedures (operações expostas à aplicação)
-- ---------------------------------------------------------------------
-- D1. Registrar um hábito. O id do registro volta pelo parâmetro OUT.
--     Uso:  CALL sp_registrar_habito(4, 2, 12.5, CURDATE(), NULL, @id);  SELECT @id;
CREATE OR REPLACE PROCEDURE sp_registrar_habito(
    IN  p_usuario    BIGINT,
    IN  p_habito     INT,
    IN  p_quantidade DECIMAL(10,2),
    IN  p_data       DATE,
    IN  p_evidencia  TEXT,
    OUT p_registro_id BIGINT)
    SQL SECURITY DEFINER
BEGIN
    DECLARE v_n INT DEFAULT 0;
    CALL sp_validar_sessao(p_usuario);

    SELECT COUNT(*) INTO v_n FROM usuario WHERE usuario_id = p_usuario AND ativo = 1;
    IF v_n = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Usuário inexistente ou inativo';
    END IF;

    INSERT INTO registro_habito (usuario_id, habito_id, quantidade, data_ocorrencia, evidencia_url)
    VALUES (p_usuario, p_habito, p_quantidade, COALESCE(p_data, CURDATE()), p_evidencia);
    SET p_registro_id = LAST_INSERT_ID();
END$$

-- D2. Professor/administrador aprova ou rejeita um registro.
--     O UPDATE condicional (status = 'PENDENTE') é atômico: se dois professores validarem
--     o mesmo registro ao mesmo tempo, o segundo não altera nenhuma linha e recebe erro.
CREATE OR REPLACE PROCEDURE sp_validar_registro(
    IN p_registro  BIGINT,
    IN p_validador BIGINT,
    IN p_aprovar   BOOLEAN,
    IN p_obs       TEXT)
    SQL SECURITY DEFINER
BEGIN
    DECLARE v_aluno      BIGINT DEFAULT NULL;
    DECLARE v_papel      VARCHAR(20) DEFAULT NULL;
    DECLARE v_inst_val   BIGINT DEFAULT NULL;
    DECLARE v_inst_aluno BIGINT DEFAULT NULL;

    CALL sp_validar_sessao(p_validador);

    SELECT usuario_id INTO v_aluno FROM registro_habito WHERE registro_id = p_registro;
    IF v_aluno IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Registro não encontrado';
    END IF;

    SELECT p.nome, u.instituicao_id INTO v_papel, v_inst_val
      FROM usuario u JOIN papel p ON p.papel_id = u.papel_id
     WHERE u.usuario_id = p_validador AND u.ativo = 1;

    IF v_papel IS NULL OR v_papel NOT IN ('PROFESSOR', 'ADMIN') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Usuário sem permissão para validar registros';
    END IF;
    IF v_aluno = p_validador THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Ninguém pode validar o próprio registro';
    END IF;

    SELECT instituicao_id INTO v_inst_aluno FROM usuario WHERE usuario_id = v_aluno;
    IF v_papel = 'PROFESSOR' AND v_inst_val <> v_inst_aluno THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Professor só pode validar registros da própria instituição';
    END IF;

    UPDATE registro_habito
       SET status       = IF(p_aprovar, 'VALIDADO', 'REJEITADO'),
           validado_por = p_validador,
           validado_em  = NOW(),
           observacao   = COALESCE(p_obs, observacao)
     WHERE registro_id = p_registro AND status = 'PENDENTE';

    IF ROW_COUNT() = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Registro já foi processado por outra validação';
    END IF;
END$$

-- D3. Adesão a desafio (apenas desafios em andamento; idempotente)
CREATE OR REPLACE PROCEDURE sp_aderir_desafio(IN p_usuario BIGINT, IN p_desafio INT)
    SQL SECURITY DEFINER
BEGIN
    DECLARE v_n INT DEFAULT 0;
    CALL sp_validar_sessao(p_usuario);

    SELECT COUNT(*) INTO v_n FROM desafio
     WHERE desafio_id = p_desafio AND CURDATE() BETWEEN data_inicio AND data_fim;
    IF v_n = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Desafio inexistente ou fora do período';
    END IF;

    INSERT INTO desafio_participante (desafio_id, usuario_id)
    VALUES (p_desafio, p_usuario)
    ON DUPLICATE KEY UPDATE desafio_id = desafio_id;
END$$

-- D4. Conclusão de conteúdo educativo (idempotente: não duplica pontos,
--     pois o AFTER INSERT não dispara quando cai no ON DUPLICATE KEY)
CREATE OR REPLACE PROCEDURE sp_concluir_conteudo(IN p_usuario BIGINT, IN p_conteudo INT, IN p_nota DECIMAL(3,1))
    SQL SECURITY DEFINER
BEGIN
    CALL sp_validar_sessao(p_usuario);
    INSERT INTO usuario_conteudo (usuario_id, conteudo_id, nota)
    VALUES (p_usuario, p_conteudo, p_nota)
    ON DUPLICATE KEY UPDATE usuario_id = usuario_id;
END$$

-- D5. Direito ao esquecimento (LGPD): remove dados pessoais, preserva agregados de impacto
CREATE OR REPLACE PROCEDURE sp_anonimizar_usuario(IN p_usuario BIGINT, IN p_admin BIGINT)
    SQL SECURITY DEFINER
BEGIN
    DECLARE v_n INT DEFAULT 0;
    CALL sp_validar_sessao(p_admin);

    SELECT COUNT(*) INTO v_n
      FROM usuario u JOIN papel p ON p.papel_id = u.papel_id
     WHERE u.usuario_id = p_admin AND u.ativo = 1 AND p.nome = 'ADMIN';
    IF v_n = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Apenas ADMIN pode anonimizar usuários';
    END IF;

    UPDATE usuario
       SET nome_completo   = 'Usuário anonimizado',
           apelido         = CONCAT('anon_', usuario_id),
           email           = CONCAT('anon_', usuario_id, '@anonimo.invalid'),
           senha_hash      = fn_hash_senha(UUID()),
           data_nascimento = NULL,
           ativo           = 0
     WHERE usuario_id = p_usuario;

    IF ROW_COUNT() = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Usuário não encontrado';
    END IF;
END$$

-- ---------------------------------------------------------------------
-- E. Triggers de auditoria (gerados para 5 tabelas; dados pessoais NUNCA entram no log)
-- ---------------------------------------------------------------------
CREATE OR REPLACE TRIGGER trg_aud_usuario_ins AFTER INSERT ON usuario
FOR EACH ROW
    CALL sp_auditar('usuario', 'I', NEW.usuario_id, NULL,
        JSON_OBJECT('usuario_id', NEW.usuario_id, 'papel_id', NEW.papel_id, 'instituicao_id', NEW.instituicao_id, 'grupo_id', NEW.grupo_id, 'apelido', NEW.apelido, 'ativo', NEW.ativo, 'criado_em', NEW.criado_em))$$

CREATE OR REPLACE TRIGGER trg_aud_usuario_upd AFTER UPDATE ON usuario
FOR EACH ROW
    CALL sp_auditar('usuario', 'U', NEW.usuario_id,
        JSON_OBJECT('usuario_id', OLD.usuario_id, 'papel_id', OLD.papel_id, 'instituicao_id', OLD.instituicao_id, 'grupo_id', OLD.grupo_id, 'apelido', OLD.apelido, 'ativo', OLD.ativo, 'criado_em', OLD.criado_em),
        JSON_OBJECT('usuario_id', NEW.usuario_id, 'papel_id', NEW.papel_id, 'instituicao_id', NEW.instituicao_id, 'grupo_id', NEW.grupo_id, 'apelido', NEW.apelido, 'ativo', NEW.ativo, 'criado_em', NEW.criado_em))$$

CREATE OR REPLACE TRIGGER trg_aud_usuario_del AFTER DELETE ON usuario
FOR EACH ROW
    CALL sp_auditar('usuario', 'D', OLD.usuario_id,
        JSON_OBJECT('usuario_id', OLD.usuario_id, 'papel_id', OLD.papel_id, 'instituicao_id', OLD.instituicao_id, 'grupo_id', OLD.grupo_id, 'apelido', OLD.apelido, 'ativo', OLD.ativo, 'criado_em', OLD.criado_em), NULL)$$

CREATE OR REPLACE TRIGGER trg_aud_registro_habito_ins AFTER INSERT ON registro_habito
FOR EACH ROW
    CALL sp_auditar('registro_habito', 'I', NEW.registro_id, NULL,
        JSON_OBJECT('registro_id', NEW.registro_id, 'usuario_id', NEW.usuario_id, 'habito_id', NEW.habito_id, 'validado_por', NEW.validado_por, 'quantidade', NEW.quantidade, 'data_ocorrencia', NEW.data_ocorrencia, 'registrado_em', NEW.registrado_em, 'status', NEW.status, 'evidencia_url', NEW.evidencia_url, 'observacao', NEW.observacao, 'validado_em', NEW.validado_em, 'pontos_concedidos', NEW.pontos_concedidos, 'co2_evitado_kg', NEW.co2_evitado_kg))$$

CREATE OR REPLACE TRIGGER trg_aud_registro_habito_upd AFTER UPDATE ON registro_habito
FOR EACH ROW
    CALL sp_auditar('registro_habito', 'U', NEW.registro_id,
        JSON_OBJECT('registro_id', OLD.registro_id, 'usuario_id', OLD.usuario_id, 'habito_id', OLD.habito_id, 'validado_por', OLD.validado_por, 'quantidade', OLD.quantidade, 'data_ocorrencia', OLD.data_ocorrencia, 'registrado_em', OLD.registrado_em, 'status', OLD.status, 'evidencia_url', OLD.evidencia_url, 'observacao', OLD.observacao, 'validado_em', OLD.validado_em, 'pontos_concedidos', OLD.pontos_concedidos, 'co2_evitado_kg', OLD.co2_evitado_kg),
        JSON_OBJECT('registro_id', NEW.registro_id, 'usuario_id', NEW.usuario_id, 'habito_id', NEW.habito_id, 'validado_por', NEW.validado_por, 'quantidade', NEW.quantidade, 'data_ocorrencia', NEW.data_ocorrencia, 'registrado_em', NEW.registrado_em, 'status', NEW.status, 'evidencia_url', NEW.evidencia_url, 'observacao', NEW.observacao, 'validado_em', NEW.validado_em, 'pontos_concedidos', NEW.pontos_concedidos, 'co2_evitado_kg', NEW.co2_evitado_kg))$$

CREATE OR REPLACE TRIGGER trg_aud_registro_habito_del AFTER DELETE ON registro_habito
FOR EACH ROW
    CALL sp_auditar('registro_habito', 'D', OLD.registro_id,
        JSON_OBJECT('registro_id', OLD.registro_id, 'usuario_id', OLD.usuario_id, 'habito_id', OLD.habito_id, 'validado_por', OLD.validado_por, 'quantidade', OLD.quantidade, 'data_ocorrencia', OLD.data_ocorrencia, 'registrado_em', OLD.registrado_em, 'status', OLD.status, 'evidencia_url', OLD.evidencia_url, 'observacao', OLD.observacao, 'validado_em', OLD.validado_em, 'pontos_concedidos', OLD.pontos_concedidos, 'co2_evitado_kg', OLD.co2_evitado_kg), NULL)$$

CREATE OR REPLACE TRIGGER trg_aud_habito_ins AFTER INSERT ON habito
FOR EACH ROW
    CALL sp_auditar('habito', 'I', NEW.habito_id, NULL,
        JSON_OBJECT('habito_id', NEW.habito_id, 'categoria_id', NEW.categoria_id, 'nome', NEW.nome, 'descricao', NEW.descricao, 'unidade_medida', NEW.unidade_medida, 'pontos_por_unidade', NEW.pontos_por_unidade, 'quantidade_maxima', NEW.quantidade_maxima, 'exige_validacao', NEW.exige_validacao, 'ativo', NEW.ativo))$$

CREATE OR REPLACE TRIGGER trg_aud_habito_upd AFTER UPDATE ON habito
FOR EACH ROW
    CALL sp_auditar('habito', 'U', NEW.habito_id,
        JSON_OBJECT('habito_id', OLD.habito_id, 'categoria_id', OLD.categoria_id, 'nome', OLD.nome, 'descricao', OLD.descricao, 'unidade_medida', OLD.unidade_medida, 'pontos_por_unidade', OLD.pontos_por_unidade, 'quantidade_maxima', OLD.quantidade_maxima, 'exige_validacao', OLD.exige_validacao, 'ativo', OLD.ativo),
        JSON_OBJECT('habito_id', NEW.habito_id, 'categoria_id', NEW.categoria_id, 'nome', NEW.nome, 'descricao', NEW.descricao, 'unidade_medida', NEW.unidade_medida, 'pontos_por_unidade', NEW.pontos_por_unidade, 'quantidade_maxima', NEW.quantidade_maxima, 'exige_validacao', NEW.exige_validacao, 'ativo', NEW.ativo))$$

CREATE OR REPLACE TRIGGER trg_aud_habito_del AFTER DELETE ON habito
FOR EACH ROW
    CALL sp_auditar('habito', 'D', OLD.habito_id,
        JSON_OBJECT('habito_id', OLD.habito_id, 'categoria_id', OLD.categoria_id, 'nome', OLD.nome, 'descricao', OLD.descricao, 'unidade_medida', OLD.unidade_medida, 'pontos_por_unidade', OLD.pontos_por_unidade, 'quantidade_maxima', OLD.quantidade_maxima, 'exige_validacao', OLD.exige_validacao, 'ativo', OLD.ativo), NULL)$$

CREATE OR REPLACE TRIGGER trg_aud_fator_emissao_ins AFTER INSERT ON fator_emissao
FOR EACH ROW
    CALL sp_auditar('fator_emissao', 'I', NEW.fator_id, NULL,
        JSON_OBJECT('fator_id', NEW.fator_id, 'habito_id', NEW.habito_id, 'kg_co2_por_unidade', NEW.kg_co2_por_unidade, 'vigencia_inicio', NEW.vigencia_inicio, 'vigencia_fim', NEW.vigencia_fim, 'fonte', NEW.fonte))$$

CREATE OR REPLACE TRIGGER trg_aud_fator_emissao_upd AFTER UPDATE ON fator_emissao
FOR EACH ROW
    CALL sp_auditar('fator_emissao', 'U', NEW.fator_id,
        JSON_OBJECT('fator_id', OLD.fator_id, 'habito_id', OLD.habito_id, 'kg_co2_por_unidade', OLD.kg_co2_por_unidade, 'vigencia_inicio', OLD.vigencia_inicio, 'vigencia_fim', OLD.vigencia_fim, 'fonte', OLD.fonte),
        JSON_OBJECT('fator_id', NEW.fator_id, 'habito_id', NEW.habito_id, 'kg_co2_por_unidade', NEW.kg_co2_por_unidade, 'vigencia_inicio', NEW.vigencia_inicio, 'vigencia_fim', NEW.vigencia_fim, 'fonte', NEW.fonte))$$

CREATE OR REPLACE TRIGGER trg_aud_fator_emissao_del AFTER DELETE ON fator_emissao
FOR EACH ROW
    CALL sp_auditar('fator_emissao', 'D', OLD.fator_id,
        JSON_OBJECT('fator_id', OLD.fator_id, 'habito_id', OLD.habito_id, 'kg_co2_por_unidade', OLD.kg_co2_por_unidade, 'vigencia_inicio', OLD.vigencia_inicio, 'vigencia_fim', OLD.vigencia_fim, 'fonte', OLD.fonte), NULL)$$

CREATE OR REPLACE TRIGGER trg_aud_desafio_ins AFTER INSERT ON desafio
FOR EACH ROW
    CALL sp_auditar('desafio', 'I', NEW.desafio_id, NULL,
        JSON_OBJECT('desafio_id', NEW.desafio_id, 'criado_por', NEW.criado_por, 'categoria_id', NEW.categoria_id, 'titulo', NEW.titulo, 'descricao', NEW.descricao, 'tipo', NEW.tipo, 'meta_co2_kg', NEW.meta_co2_kg, 'data_inicio', NEW.data_inicio, 'data_fim', NEW.data_fim))$$

CREATE OR REPLACE TRIGGER trg_aud_desafio_upd AFTER UPDATE ON desafio
FOR EACH ROW
    CALL sp_auditar('desafio', 'U', NEW.desafio_id,
        JSON_OBJECT('desafio_id', OLD.desafio_id, 'criado_por', OLD.criado_por, 'categoria_id', OLD.categoria_id, 'titulo', OLD.titulo, 'descricao', OLD.descricao, 'tipo', OLD.tipo, 'meta_co2_kg', OLD.meta_co2_kg, 'data_inicio', OLD.data_inicio, 'data_fim', OLD.data_fim),
        JSON_OBJECT('desafio_id', NEW.desafio_id, 'criado_por', NEW.criado_por, 'categoria_id', NEW.categoria_id, 'titulo', NEW.titulo, 'descricao', NEW.descricao, 'tipo', NEW.tipo, 'meta_co2_kg', NEW.meta_co2_kg, 'data_inicio', NEW.data_inicio, 'data_fim', NEW.data_fim))$$

CREATE OR REPLACE TRIGGER trg_aud_desafio_del AFTER DELETE ON desafio
FOR EACH ROW
    CALL sp_auditar('desafio', 'D', OLD.desafio_id,
        JSON_OBJECT('desafio_id', OLD.desafio_id, 'criado_por', OLD.criado_por, 'categoria_id', OLD.categoria_id, 'titulo', OLD.titulo, 'descricao', OLD.descricao, 'tipo', OLD.tipo, 'meta_co2_kg', OLD.meta_co2_kg, 'data_inicio', OLD.data_inicio, 'data_fim', OLD.data_fim), NULL)$$

DELIMITER ;
