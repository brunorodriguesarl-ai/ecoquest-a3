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
