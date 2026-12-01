# EcoQuest – Educação Ambiental Gamificada com Banco de Dados

Projeto A3 de Banco de Dados – Universidade Anhembi Morumbi (ADS). SGBD: **MariaDB 10.11**.

Estudantes registram práticas sustentáveis; professores validam; o banco calcula pontos e CO₂ evitado,
concede conquistas, organiza desafios coletivos e gera indicadores de impacto.

## Conteúdo
| Arquivo | O que tem |
|---|---|
| `sql/01_schema.sql` | Tabelas, constraints e índices |
| `sql/02_funcoes_triggers.sql` | Funções, triggers e stored procedures |
| `sql/03_views.sql` | Views, views de sessão e tabela de resumo |
| `sql/04_seguranca.sql` | Roles e GRANTs (exige privilégio de administração) |
| `sql/05_dados_teste.sql` | Dados de teste |
| `sql/06_consultas_relatorios.sql` | Consultas de relatório e demonstrações |
| `sql/07_monitoramento.sql` | Consultas de monitoramento |
| `sql/ecoquest_completo.sql` | 01 + 02 + 03 + 05 num só arquivo |
| `docs/` | Diagramas DER (png/svg) e arquitetura |
| `scripts/` | Backup e teste de restauração |

## Como executar (phpMyAdmin)
1. Selecione o seu banco de dados.
2. Aba **Importar** → `sql/ecoquest_completo.sql` → Executar.
3. Rode os blocos de `sql/06_consultas_relatorios.sql` na aba **SQL**.

Usuários de teste (senha `Senha@123`): `admin@ecoquest.exemplo`, `ana.souza@exemplo.com` (professora), `beatriz.alves@exemplo.com` (estudante).
Os fatores de emissão dos dados de teste são ilustrativos.
