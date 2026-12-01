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
