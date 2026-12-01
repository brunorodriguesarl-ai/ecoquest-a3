-- EcoQuest: pacote único para importar no phpMyAdmin (01 + 02 + 03 + 05).
-- Selecione o banco ANTES de importar. Para a parte de papéis/GRANT, execute depois o 04_seguranca.sql.

-- =====================================================================
-- EcoQuest - Educação Ambiental Gamificada
-- 01_schema.sql : tabelas, constraints e índices
-- SGBD alvo: MariaDB 10.11 (testado conceitualmente; compatível com MariaDB 10.5+)
-- Uso no phpMyAdmin: selecione o SEU banco de dados e execute na aba SQL.
-- (Não há CREATE DATABASE: em hospedagem compartilhada o banco já existe.)
-- =====================================================================

SET NAMES utf8mb4;
SET FOREIGN_KEY_CHECKS = 0;

-- ATENÇÃO: recria as tabelas do projeto (apaga os dados). Use em ambiente de teste.
DROP TABLE IF EXISTS auditoria_log;
DROP TABLE IF EXISTS usuario_conteudo;
DROP TABLE IF EXISTS conteudo_educativo;
DROP TABLE IF EXISTS desafio_participante;
DROP TABLE IF EXISTS desafio;
DROP TABLE IF EXISTS usuario_conquista;
DROP TABLE IF EXISTS conquista;
DROP TABLE IF EXISTS registro_habito;
DROP TABLE IF EXISTS fator_emissao;
DROP TABLE IF EXISTS habito;
DROP TABLE IF EXISTS categoria_habito;
DROP TABLE IF EXISTS pontuacao_usuario;
DROP TABLE IF EXISTS usuario;
DROP TABLE IF EXISTS nivel;
DROP TABLE IF EXISTS papel;
DROP TABLE IF EXISTS grupo;
DROP TABLE IF EXISTS instituicao;

SET FOREIGN_KEY_CHECKS = 1;

-- ---------------------------------------------------------------------
-- 1. Organização e perfis
-- ---------------------------------------------------------------------
CREATE TABLE instituicao (
    instituicao_id  BIGINT       NOT NULL AUTO_INCREMENT,
    nome            VARCHAR(120) NOT NULL,
    tipo            VARCHAR(20)  NOT NULL,
    cidade          VARCHAR(80)  NOT NULL,
    uf              CHAR(2) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    criado_em       DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (instituicao_id),
    CONSTRAINT uq_instituicao_nome_cidade UNIQUE (nome, cidade),
    CONSTRAINT ck_instituicao_tipo CHECK (tipo IN ('ESCOLA','UNIVERSIDADE','EMPRESA','COMUNIDADE')),
    CONSTRAINT ck_instituicao_uf   CHECK (uf REGEXP '^[A-Z]{2}$')
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE grupo (
    grupo_id        BIGINT      NOT NULL AUTO_INCREMENT,
    instituicao_id  BIGINT      NOT NULL,
    nome            VARCHAR(80) NOT NULL,
    ano_letivo      SMALLINT    NOT NULL,
    PRIMARY KEY (grupo_id),
    CONSTRAINT uq_grupo_nome UNIQUE (instituicao_id, nome, ano_letivo),
    -- alvo da FK composta de usuario (o grupo precisa ser da mesma instituição do usuário)
    CONSTRAINT uq_grupo_inst UNIQUE (grupo_id, instituicao_id),
    CONSTRAINT fk_grupo_instituicao FOREIGN KEY (instituicao_id)
        REFERENCES instituicao (instituicao_id) ON DELETE RESTRICT,
    CONSTRAINT ck_grupo_ano CHECK (ano_letivo BETWEEN 2020 AND 2100)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE papel (
    papel_id  INT         NOT NULL AUTO_INCREMENT,
    nome      VARCHAR(20) NOT NULL,
    PRIMARY KEY (papel_id),
    CONSTRAINT uq_papel_nome UNIQUE (nome),
    CONSTRAINT ck_papel_nome CHECK (nome IN ('ADMIN','PROFESSOR','ESTUDANTE'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE nivel (
    nivel_id        INT         NOT NULL AUTO_INCREMENT,
    nome            VARCHAR(40) NOT NULL,
    pontos_minimos  INT         NOT NULL,
    PRIMARY KEY (nivel_id),
    CONSTRAINT uq_nivel_nome   UNIQUE (nome),
    CONSTRAINT uq_nivel_pontos UNIQUE (pontos_minimos),
    CONSTRAINT ck_nivel_pontos CHECK (pontos_minimos >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE usuario (
    usuario_id       BIGINT       NOT NULL AUTO_INCREMENT,
    papel_id         INT          NOT NULL,
    instituicao_id   BIGINT       NOT NULL,
    grupo_id         BIGINT       NULL,
    nome_completo    VARCHAR(120) NOT NULL,
    apelido          VARCHAR(30)  NOT NULL,
    email            VARCHAR(160) NOT NULL,
    senha_hash       VARCHAR(200) NOT NULL,
    data_nascimento  DATE         NULL,
    ativo            BOOLEAN      NOT NULL DEFAULT 1,
    criado_em        DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (usuario_id),
    CONSTRAINT uq_usuario_email   UNIQUE (email),
    CONSTRAINT uq_usuario_apelido UNIQUE (apelido),
    CONSTRAINT fk_usuario_papel FOREIGN KEY (papel_id)
        REFERENCES papel (papel_id) ON DELETE RESTRICT,
    CONSTRAINT fk_usuario_instituicao FOREIGN KEY (instituicao_id)
        REFERENCES instituicao (instituicao_id) ON DELETE RESTRICT,
    -- FK composta: se houver grupo, ele precisa ser da mesma instituição
    -- (no InnoDB a verificação é ignorada quando grupo_id é NULL)
    CONSTRAINT fk_usuario_grupo FOREIGN KEY (grupo_id, instituicao_id)
        REFERENCES grupo (grupo_id, instituicao_id) ON DELETE RESTRICT,
    CONSTRAINT ck_usuario_email CHECK (email REGEXP '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$'),
    CONSTRAINT ck_usuario_nasc  CHECK (data_nascimento IS NULL OR data_nascimento > '1900-01-01')
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Agregado derivado (pontos acumulados), mantido por triggers para leitura rápida no ranking.
-- O nível NÃO é armazenado: é calculado pela faixa de pontos (evita dependência transitiva).
CREATE TABLE pontuacao_usuario (
    usuario_id     BIGINT   NOT NULL,
    pontos_totais  INT      NOT NULL DEFAULT 0,
    atualizado_em  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (usuario_id),
    CONSTRAINT fk_pontuacao_usuario FOREIGN KEY (usuario_id)
        REFERENCES usuario (usuario_id) ON DELETE CASCADE,
    CONSTRAINT ck_pontuacao_pontos CHECK (pontos_totais >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------
-- 2. Catálogo de hábitos e fatores de emissão (versionados)
-- ---------------------------------------------------------------------
CREATE TABLE categoria_habito (
    categoria_id  INT         NOT NULL AUTO_INCREMENT,
    nome          VARCHAR(40) NOT NULL,
    descricao     TEXT        NULL,
    PRIMARY KEY (categoria_id),
    CONSTRAINT uq_categoria_nome UNIQUE (nome)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE habito (
    habito_id           INT           NOT NULL AUTO_INCREMENT,
    categoria_id        INT           NOT NULL,
    nome                VARCHAR(100)  NOT NULL,
    descricao           TEXT          NULL,
    unidade_medida      VARCHAR(20)   NOT NULL,
    pontos_por_unidade  DECIMAL(6,2)  NOT NULL,
    quantidade_maxima   DECIMAL(10,2) NOT NULL,
    exige_validacao     BOOLEAN       NOT NULL DEFAULT 1,
    ativo               BOOLEAN       NOT NULL DEFAULT 1,
    PRIMARY KEY (habito_id),
    CONSTRAINT uq_habito_nome UNIQUE (nome),
    CONSTRAINT fk_habito_categoria FOREIGN KEY (categoria_id)
        REFERENCES categoria_habito (categoria_id) ON DELETE RESTRICT,
    CONSTRAINT ck_habito_pontos  CHECK (pontos_por_unidade > 0),
    CONSTRAINT ck_habito_qtd_max CHECK (quantidade_maxima > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- A sobreposição de vigências é impedida por triggers (02_funcoes_triggers.sql),
-- pois o MariaDB não possui restrição EXCLUDE.
CREATE TABLE fator_emissao (
    fator_id            BIGINT       NOT NULL AUTO_INCREMENT,
    habito_id           INT          NOT NULL,
    kg_co2_por_unidade  DECIMAL(8,4) NOT NULL,
    vigencia_inicio     DATE         NOT NULL,
    vigencia_fim        DATE         NULL,
    fonte               VARCHAR(200) NOT NULL,
    PRIMARY KEY (fator_id),
    CONSTRAINT fk_fator_habito FOREIGN KEY (habito_id)
        REFERENCES habito (habito_id) ON DELETE RESTRICT,
    CONSTRAINT ck_fator_valor    CHECK (kg_co2_por_unidade >= 0),
    CONSTRAINT ck_fator_vigencia CHECK (vigencia_fim IS NULL OR vigencia_fim >= vigencia_inicio)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------
-- 3. Registros de hábitos (fato central)
-- ---------------------------------------------------------------------
CREATE TABLE registro_habito (
    registro_id        BIGINT        NOT NULL AUTO_INCREMENT,
    usuario_id         BIGINT        NOT NULL,
    habito_id          INT           NOT NULL,
    validado_por       BIGINT        NULL,
    quantidade         DECIMAL(10,2) NOT NULL,
    data_ocorrencia    DATE          NOT NULL,
    registrado_em      DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status             VARCHAR(10)   NOT NULL DEFAULT 'PENDENTE',
    evidencia_url      TEXT          NULL,
    observacao         TEXT          NULL,
    validado_em        DATETIME      NULL,
    -- snapshots históricos calculados por trigger no momento do registro (imutáveis depois)
    pontos_concedidos  INT           NOT NULL DEFAULT 0,
    co2_evitado_kg     DECIMAL(10,3) NOT NULL DEFAULT 0,
    PRIMARY KEY (registro_id),
    CONSTRAINT fk_registro_usuario FOREIGN KEY (usuario_id)
        REFERENCES usuario (usuario_id) ON DELETE CASCADE,
    CONSTRAINT fk_registro_habito FOREIGN KEY (habito_id)
        REFERENCES habito (habito_id) ON DELETE RESTRICT,
    CONSTRAINT fk_registro_validador FOREIGN KEY (validado_por)
        REFERENCES usuario (usuario_id) ON DELETE SET NULL,
    CONSTRAINT ck_registro_qtd      CHECK (quantidade > 0),
    CONSTRAINT ck_registro_status   CHECK (status IN ('PENDENTE','VALIDADO','REJEITADO')),
    CONSTRAINT ck_registro_pontos   CHECK (pontos_concedidos >= 0),
    CONSTRAINT ck_registro_co2      CHECK (co2_evitado_kg >= 0),
    CONSTRAINT ck_registro_pendente CHECK (status <> 'PENDENTE' OR validado_em IS NULL)
    -- "ninguém valida o próprio registro" é garantido por trigger (um CHECK sobre validado_por
    -- conflitaria com a ação referencial ON DELETE SET NULL da FK)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------
-- 4. Gamificação: conquistas, desafios e conteúdo educativo
-- ---------------------------------------------------------------------
CREATE TABLE conquista (
    conquista_id    INT           NOT NULL AUTO_INCREMENT,
    nome            VARCHAR(80)   NOT NULL,
    descricao       TEXT          NOT NULL,
    criterio_tipo   VARCHAR(20)   NOT NULL,
    criterio_valor  DECIMAL(10,2) NOT NULL,
    pontos_bonus    INT           NOT NULL DEFAULT 0,
    ativa           BOOLEAN       NOT NULL DEFAULT 1,
    PRIMARY KEY (conquista_id),
    CONSTRAINT uq_conquista_nome UNIQUE (nome),
    CONSTRAINT ck_conquista_tipo  CHECK (criterio_tipo IN ('TOTAL_REGISTROS','CO2_ACUMULADO','PONTOS')),
    CONSTRAINT ck_conquista_valor CHECK (criterio_valor > 0),
    CONSTRAINT ck_conquista_bonus CHECK (pontos_bonus >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE usuario_conquista (
    usuario_id     BIGINT   NOT NULL,
    conquista_id   INT      NOT NULL,
    data_obtencao  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (usuario_id, conquista_id),
    CONSTRAINT fk_uc_usuario FOREIGN KEY (usuario_id)
        REFERENCES usuario (usuario_id) ON DELETE CASCADE,
    CONSTRAINT fk_uc_conquista FOREIGN KEY (conquista_id)
        REFERENCES conquista (conquista_id) ON DELETE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE desafio (
    desafio_id    INT           NOT NULL AUTO_INCREMENT,
    criado_por    BIGINT        NOT NULL,
    categoria_id  INT           NULL,
    titulo        VARCHAR(120)  NOT NULL,
    descricao     TEXT          NULL,
    tipo          VARCHAR(10)   NOT NULL,
    meta_co2_kg   DECIMAL(10,2) NOT NULL,
    data_inicio   DATE          NOT NULL,
    data_fim      DATE          NOT NULL,
    PRIMARY KEY (desafio_id),
    CONSTRAINT fk_desafio_criador FOREIGN KEY (criado_por)
        REFERENCES usuario (usuario_id) ON DELETE RESTRICT,
    CONSTRAINT fk_desafio_categoria FOREIGN KEY (categoria_id)
        REFERENCES categoria_habito (categoria_id) ON DELETE RESTRICT,
    CONSTRAINT ck_desafio_tipo    CHECK (tipo IN ('INDIVIDUAL','COLETIVO')),
    CONSTRAINT ck_desafio_meta    CHECK (meta_co2_kg > 0),
    CONSTRAINT ck_desafio_periodo CHECK (data_fim >= data_inicio)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE desafio_participante (
    desafio_id   INT      NOT NULL,
    usuario_id   BIGINT   NOT NULL,
    data_adesao  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (desafio_id, usuario_id),
    CONSTRAINT fk_dp_desafio FOREIGN KEY (desafio_id)
        REFERENCES desafio (desafio_id) ON DELETE CASCADE,
    CONSTRAINT fk_dp_usuario FOREIGN KEY (usuario_id)
        REFERENCES usuario (usuario_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE conteudo_educativo (
    conteudo_id       INT          NOT NULL AUTO_INCREMENT,
    categoria_id      INT          NOT NULL,
    titulo            VARCHAR(150) NOT NULL,
    tipo              VARCHAR(10)  NOT NULL,
    url               TEXT         NOT NULL,
    pontos_conclusao  INT          NOT NULL,
    ativo             BOOLEAN      NOT NULL DEFAULT 1,
    PRIMARY KEY (conteudo_id),
    CONSTRAINT fk_conteudo_categoria FOREIGN KEY (categoria_id)
        REFERENCES categoria_habito (categoria_id) ON DELETE RESTRICT,
    CONSTRAINT ck_conteudo_tipo   CHECK (tipo IN ('ARTIGO','VIDEO','QUIZ','PODCAST')),
    CONSTRAINT ck_conteudo_pontos CHECK (pontos_conclusao > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE usuario_conteudo (
    usuario_id    BIGINT       NOT NULL,
    conteudo_id   INT          NOT NULL,
    concluido_em  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    nota          DECIMAL(3,1) NULL,
    PRIMARY KEY (usuario_id, conteudo_id),
    CONSTRAINT fk_ucont_usuario FOREIGN KEY (usuario_id)
        REFERENCES usuario (usuario_id) ON DELETE CASCADE,
    CONSTRAINT fk_ucont_conteudo FOREIGN KEY (conteudo_id)
        REFERENCES conteudo_educativo (conteudo_id) ON DELETE RESTRICT,
    CONSTRAINT ck_usuario_conteudo_nota CHECK (nota IS NULL OR nota BETWEEN 0 AND 10)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------
-- 5. Auditoria (sem FKs: o log deve sobreviver à exclusão de dados)
-- ---------------------------------------------------------------------
CREATE TABLE auditoria_log (
    auditoria_id   BIGINT       NOT NULL AUTO_INCREMENT,
    tabela         VARCHAR(60)  NOT NULL,
    operacao       CHAR(1)      NOT NULL,
    registro_pk    VARCHAR(60)  NOT NULL,
    usuario_banco  VARCHAR(100) NOT NULL,
    usuario_app    BIGINT       NULL,
    dados_antigos  JSON         NULL,
    dados_novos    JSON         NULL,
    ocorrido_em    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (auditoria_id),
    CONSTRAINT ck_auditoria_operacao CHECK (operacao IN ('I','U','D'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------
-- 6. Índices (além dos criados por PK, UNIQUE e FK)
-- O InnoDB já cria índices para as chaves estrangeiras; aqui ficam os de consulta.
-- ---------------------------------------------------------------------
-- histórico de um usuário em ordem cronológica
CREATE INDEX idx_registro_usuario_data   ON registro_habito (usuario_id, data_ocorrencia);
-- fila de validação: status + ordem de chegada (MariaDB não tem índice parcial)
CREATE INDEX idx_registro_status_chegada ON registro_habito (status, registrado_em);
-- relatórios de impacto: colunas à direita permitem varredura apenas pelo índice (covering)
CREATE INDEX idx_registro_impacto        ON registro_habito (status, data_ocorrencia, habito_id, usuario_id, co2_evitado_kg);
CREATE INDEX idx_desafio_periodo         ON desafio (data_inicio, data_fim);
CREATE INDEX idx_fator_vigencia          ON fator_emissao (habito_id, vigencia_inicio, vigencia_fim);
CREATE INDEX idx_auditoria_tabela_data   ON auditoria_log (tabela, ocorrido_em);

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

-- =====================================================================
-- 05_dados_teste.sql : dados de teste (fictícios) e reproduzíveis (MariaDB 10.11)
-- Os ids explícitos assumem tabelas recém-criadas pelo 01_schema.sql (AUTO_INCREMENT em 1).
-- Senha de todos os usuários de teste: Senha@123
-- Os fatores de emissão abaixo são ILUSTRATIVOS: em produção devem vir de fontes
-- oficiais (ex.: GHG Protocol, fatores do MCTI para o SIN, IPCC).
-- Pré-requisito: 02_funcoes_triggers.sql e 03_views.sql já executados.
-- =====================================================================
SET NAMES utf8mb4;

-- 1. Perfis e níveis ----------------------------------------------------
INSERT INTO papel (nome) VALUES ('ADMIN'), ('PROFESSOR'), ('ESTUDANTE');          -- ids 1,2,3

INSERT INTO nivel (nome, pontos_minimos) VALUES
    ('Semente', 0), ('Broto', 100), ('Muda', 300), ('Árvore', 700), ('Floresta', 1500);

-- 2. Instituições e grupos ---------------------------------------------
INSERT INTO instituicao (nome, tipo, cidade, uf) VALUES
    ('Colégio Horizonte Verde',          'ESCOLA',       'São Paulo', 'SP'),   -- 1
    ('Universidade Campus Sustentável',  'UNIVERSIDADE', 'São Paulo', 'SP'),   -- 2
    ('Associação Comunitária Vila Nova', 'COMUNIDADE',   'Osasco',    'SP');   -- 3

INSERT INTO grupo (instituicao_id, nome, ano_letivo) VALUES
    (1, '2º Ano A',                         2026),   -- 1
    (1, '2º Ano B',                         2026),   -- 2
    (2, 'Engenharia Ambiental - Turma 1',   2026),   -- 3
    (2, 'Ciência da Computação - Turma 3',  2026),   -- 4
    (3, 'Jovens Agentes Verdes',            2026);   -- 5

-- 3. Catálogo de hábitos -------------------------------------------------
INSERT INTO categoria_habito (nome, descricao) VALUES
    ('Transporte',   'Deslocamentos de baixa emissão'),          -- 1
    ('Energia',      'Uso consciente de eletricidade'),          -- 2
    ('Alimentação',  'Escolhas alimentares de menor impacto'),   -- 3
    ('Resíduos',     'Redução, reaproveitamento e reciclagem'),  -- 4
    ('Água',         'Uso racional da água');                    -- 5

INSERT INTO habito (categoria_id, nome, unidade_medida, pontos_por_unidade, quantidade_maxima, exige_validacao) VALUES
    (1, 'Pedalar em vez de usar carro',                  'km',       5, 60,  1),   -- 1
    (1, 'Usar transporte público',                       'km',       3, 100, 0),   -- 2
    (1, 'Caminhar em trajetos curtos',                   'km',       4, 20,  0),   -- 3
    (1, 'Carona solidária',                              'km',       2, 200, 1),   -- 4
    (2, 'Desligar luzes e aparelhos em standby',         'dia',      2, 1,   0),   -- 5
    (2, 'Secar roupas ao sol',                           'ciclo',    4, 3,   1),   -- 6
    (3, 'Refeição vegetariana',                          'refeição', 4, 5,   0),   -- 7
    (4, 'Compostar resíduos orgânicos',                  'kg',       3, 20,  1),   -- 8
    (4, 'Separar recicláveis para a coleta seletiva',    'kg',       3, 30,  1),   -- 9
    (5, 'Banho de até 5 minutos',                        'banho',    2, 3,   0);   -- 10

INSERT INTO fator_emissao (habito_id, kg_co2_por_unidade, vigencia_inicio, vigencia_fim, fonte) VALUES
    (1,  0.1500, '2025-01-01', NULL, 'Valor ilustrativo (substituir por fonte oficial)'),
    (2,  0.1000, '2025-01-01', NULL, 'Valor ilustrativo (substituir por fonte oficial)'),
    (3,  0.1500, '2025-01-01', NULL, 'Valor ilustrativo (substituir por fonte oficial)'),
    (4,  0.0700, '2025-01-01', NULL, 'Valor ilustrativo (substituir por fonte oficial)'),
    (5,  0.0500, '2025-01-01', NULL, 'Valor ilustrativo (substituir por fonte oficial)'),
    (6,  0.2000, '2025-01-01', NULL, 'Valor ilustrativo (substituir por fonte oficial)'),
    (7,  1.5000, '2025-01-01', NULL, 'Valor ilustrativo (substituir por fonte oficial)'),
    (8,  0.5000, '2025-01-01', NULL, 'Valor ilustrativo (substituir por fonte oficial)'),
    (9,  0.9000, '2025-01-01', NULL, 'Valor ilustrativo (substituir por fonte oficial)'),
    (10, 0.3000, '2025-01-01', NULL, 'Valor ilustrativo (substituir por fonte oficial)');

INSERT INTO conquista (nome, descricao, criterio_tipo, criterio_valor, pontos_bonus) VALUES
    ('Primeiro Passo',        'Primeiro hábito validado',               'TOTAL_REGISTROS', 1,   10),
    ('Hábito em Construção',  '10 hábitos validados',                   'TOTAL_REGISTROS', 10,  25),
    ('Eco-guerreiro',         '50 hábitos validados',                   'TOTAL_REGISTROS', 50,  100),
    ('10 kg de CO2 evitados', 'Acumulou 10 kg de CO2 evitados',         'CO2_ACUMULADO',   10,  30),
    ('50 kg de CO2 evitados', 'Acumulou 50 kg de CO2 evitados',         'CO2_ACUMULADO',   50,  100),
    ('Mestre da Pontuação',   'Alcançou 500 pontos',                    'PONTOS',          500, 50);

-- 4. Usuários (o trigger cria a pontuação zerada de cada um) -------------
-- fn_hash_senha gera salt aleatório por usuário (formato salt$sha256)
INSERT INTO usuario (papel_id, instituicao_id, grupo_id, nome_completo, apelido, email, senha_hash, data_nascimento) VALUES
    (1, 1, NULL, 'Administrador EcoQuest', 'admin',       'admin@ecoquest.exemplo',       fn_hash_senha('Senha@123'), NULL),           -- 1
    (2, 1, NULL, 'Ana Souza',              'prof_ana',    'ana.souza@exemplo.com',        fn_hash_senha('Senha@123'), '1985-03-12'),   -- 2
    (2, 2, NULL, 'Carlos Lima',            'prof_carlos', 'carlos.lima@exemplo.com',      fn_hash_senha('Senha@123'), '1979-11-02'),   -- 3
    (3, 1, 1,    'Beatriz Alves',          'bia_verde',   'beatriz.alves@exemplo.com',    fn_hash_senha('Senha@123'), '2009-05-20'),   -- 4
    (3, 1, 1,    'Daniel Rocha',           'dani_eco',    'daniel.rocha@exemplo.com',     fn_hash_senha('Senha@123'), '2009-08-14'),   -- 5
    (3, 1, 2,    'Fernanda Costa',         'fe_costa',    'fernanda.costa@exemplo.com',   fn_hash_senha('Senha@123'), '2009-01-30'),   -- 6
    (3, 1, 2,    'Gabriel Martins',        'gabi_m',      'gabriel.martins@exemplo.com',  fn_hash_senha('Senha@123'), '2008-12-05'),   -- 7
    (3, 2, 3,    'Helena Duarte',          'helena_d',    'helena.duarte@exemplo.com',    fn_hash_senha('Senha@123'), '2004-07-18'),   -- 8
    (3, 2, 3,    'Igor Pereira',           'igor_bike',   'igor.pereira@exemplo.com',     fn_hash_senha('Senha@123'), '2003-02-27'),   -- 9
    (3, 2, 4,    'Juliana Ribeiro',        'ju_ribeiro',  'juliana.ribeiro@exemplo.com',  fn_hash_senha('Senha@123'), '2002-10-09'),   -- 10
    (3, 3, 5,    'Lucas Ferreira',         'lucas_f',     'lucas.ferreira@exemplo.com',   fn_hash_senha('Senha@123'), '2007-04-22'),   -- 11
    (3, 3, 5,    'Mariana Teixeira',       'mari_t',      'mariana.teixeira@exemplo.com', fn_hash_senha('Senha@123'), '2006-09-01');   -- 12

-- 5. Conteúdo educativo ---------------------------------------------------
INSERT INTO conteudo_educativo (categoria_id, titulo, tipo, url, pontos_conclusao) VALUES
    (2, 'Guia rápido: pegada de carbono no dia a dia',  'ARTIGO',  'https://exemplo.org/conteudo/pegada-carbono',  10),   -- 1
    (1, 'Mobilidade ativa: por que pedalar importa',    'VIDEO',   'https://exemplo.org/conteudo/mobilidade-ativa',15),   -- 2
    (4, 'Quiz: coleta seletiva sem erros',              'QUIZ',    'https://exemplo.org/conteudo/quiz-coleta',     20),   -- 3
    (3, 'Alimentação e clima',                          'PODCAST', 'https://exemplo.org/conteudo/alimentacao',     15),   -- 4
    (5, 'Consumo consciente de água',                   'ARTIGO',  'https://exemplo.org/conteudo/agua',            10),   -- 5
    (4, 'Compostagem para iniciantes',                  'VIDEO',   'https://exemplo.org/conteudo/compostagem',     15);   -- 6

-- 6. Desafios (datas relativas ao dia da carga) --------------------------
INSERT INTO desafio (criado_por, categoria_id, titulo, descricao, tipo, meta_co2_kg, data_inicio, data_fim) VALUES
    (2, 1,    'Semana da Mobilidade Verde', 'Troque o carro por modais sustentáveis',    'COLETIVO',   80,  CURDATE() - INTERVAL 45 DAY, CURDATE() + INTERVAL 30 DAY),  -- 1
    (3, 4,    'Desafio Zero Desperdício',   'Cada participante evita 8 kg de CO2',       'INDIVIDUAL', 8,   CURDATE() - INTERVAL 30 DAY, CURDATE() + INTERVAL 15 DAY),  -- 2
    (1, NULL, 'Mês Consciente',             'Todas as categorias valem para a meta',     'COLETIVO',   500, CURDATE() - INTERVAL 60 DAY, CURDATE() + INTERVAL 30 DAY);  -- 3

INSERT INTO desafio_participante (desafio_id, usuario_id) VALUES
    (1, 4), (1, 5), (1, 6), (1, 8), (1, 9), (1, 10),
    (2, 4), (2, 7), (2, 11), (2, 12);
INSERT INTO desafio_participante (desafio_id, usuario_id)
SELECT 3, usuario_id FROM usuario WHERE papel_id = 3;

-- 7. Registros de hábitos: 400 registros sintéticos nos últimos 60 dias ---
-- Valores "pseudoaleatórios" DETERMINÍSTICOS (aritmética sobre o número da linha g):
-- a carga é idêntica em toda execução. O trigger calcula pontos/CO2; hábitos que exigem
-- validação entram PENDENTES.
INSERT INTO registro_habito (usuario_id, habito_id, quantidade, data_ocorrencia)
SELECT a.usuario_id,
       h.habito_id,
       GREATEST(1, ROUND(b.rq * LEAST(h.quantidade_maxima, 10), 1)),
       CURDATE() - INTERVAL b.dias DAY
FROM (
    SELECT g,
           1 + MOD(g * 7 + 3, 10)              AS hid,      -- hábito 1..10
           1 + MOD(g * 4 + g DIV 7, 9)         AS uidx,     -- estudante 1..9
           MOD(g * 37, 97) / 97                AS rq,       -- fração 0..1 da quantidade
           MOD(g * 13 + g DIV 5, 60)           AS dias      -- 0..59 dias atrás
    FROM (
        SELECT d0.n + d1.n * 10 + d2.n * 100 + 1 AS g
        FROM (SELECT 0 n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
              UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) d0
        CROSS JOIN (SELECT 0 n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
              UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) d1
        CROSS JOIN (SELECT 0 n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3) d2
    ) nums
) b
JOIN habito h ON h.habito_id = b.hid
JOIN (SELECT usuario_id, ROW_NUMBER() OVER (ORDER BY usuario_id) AS rn
        FROM usuario WHERE papel_id = 3) a ON a.rn = b.uidx
ORDER BY b.g;

-- Professores avaliam ~2/3 dos pendentes (cerca de 86% aprovados); o restante fica na fila de validação.
UPDATE registro_habito r
JOIN usuario u ON u.usuario_id = r.usuario_id
   SET r.status       = IF(MOD(r.registro_id, 7) = 0, 'REJEITADO', 'VALIDADO'),
       r.validado_por = CASE u.instituicao_id WHEN 1 THEN 2 WHEN 2 THEN 3 ELSE 1 END,
       r.validado_em  = NOW()
 WHERE r.status = 'PENDENTE'
   AND MOD(r.registro_id, 3) <> 0;

UPDATE registro_habito
   SET observacao = 'Evidência insuficiente'
 WHERE status = 'REJEITADO';

-- 8. Conclusão de conteúdos educativos (o trigger concede os pontos) ------
INSERT INTO usuario_conteudo (usuario_id, conteudo_id, nota) VALUES
    (4, 1, 9.0), (4, 3, 8.5), (5, 1, 7.0), (8, 2, 10.0),
    (9, 2, 9.0), (11, 6, 8.0), (12, 3, 6.5), (10, 4, 8.0);

-- 9. Atualiza a tabela de resumo mensal ----------------------------------
CALL sp_atualizar_resumo_mensal();
