/*
Fase 10, Bloco F: validação

Prova, lendo as VIEWS entregues (e não as consultas originais), que cada quebra fecha com
o total e que os valores batem com as tabelas de referência do roteiro:
  7.043 clientes, 1.869 cancelados, receita em risco 139.130,85 (receita total 456.116,60).

Este é o único arquivo da fase com números fixos no código, porque eles são o gabarito.
Se uma view mudar e deixar de bater, a coluna status acusa DIVERGE.

Execute o script inteiro de uma vez (a tabela temporária #validacao vive na sessão).
Resultado: uma linha por verificação (grupo, verificacao, esperado, obtido, status) e, no
fim, o resumo com o total de verificações e de divergências.

Grupos:
  F0  base real                   F3  segmentos (Blocos B e C)
  F1  fechamento por corte        F4  modelo estrela
  F2  referência por categoria    F5  snapshots e histórico (Bloco D)

ATENÇÃO (F5): o gabarito vale para os 3 lotes atuais (1 real e 2 simulados). Ao carregar um
novo lote simulado, os valores de F5 mudam e precisam ser atualizados aqui.
*/

USE Projeto_Telco;
GO

SET NOCOUNT ON;

DROP TABLE IF EXISTS #validacao;
CREATE TABLE #validacao (
    id          INT IDENTITY(1,1) PRIMARY KEY,
    grupo       VARCHAR(40)  NOT NULL,
    verificacao VARCHAR(200) NOT NULL,
    esperado    VARCHAR(80)  NULL,
    obtido      VARCHAR(80)  NULL
);

-- ============================================================
-- F0. Base real (vw_base_retencao_real)
-- ============================================================
INSERT INTO #validacao (grupo, verificacao, esperado, obtido)
SELECT 'F0 base real', x.metrica, x.esperado, x.obtido
FROM (
    SELECT COUNT(customer_id)                           AS clientes,
           SUM(cancelado)                               AS cancelados,
           CAST(SUM(mensalidade) AS DECIMAL(18,2))      AS receita_total,
           CAST(SUM(receita_em_risco) AS DECIMAL(18,2)) AS receita_em_risco
    FROM analytics.vw_base_retencao_real
) AS b
CROSS APPLY (VALUES
    ('clientes',         '7043',      CAST(b.clientes         AS VARCHAR(80))),
    ('cancelados',       '1869',      CAST(b.cancelados       AS VARCHAR(80))),
    ('receita total',    '456116.60', CAST(b.receita_total    AS VARCHAR(80))),
    ('receita em risco', '139130.85', CAST(b.receita_em_risco AS VARCHAR(80)))
) AS x (metrica, esperado, obtido);

-- ============================================================
-- F1. Cada corte fecha com o total (vw_churn_por_corte)
-- ============================================================
WITH gabarito AS (
    SELECT 7043 AS clientes,
           1869 AS cancelados,
           CAST(139130.85 AS DECIMAL(18,2)) AS receita_em_risco
),
cortes AS (
    SELECT v.tipo_corte, v.categorias
    FROM (VALUES ('Contrato', 3),
                 ('Forma_pagamento', 4),
                 ('Faixa_de_permanência', 4),
                 ('Serviço_internet', 3),
                 ('Idoso', 2)) AS v (tipo_corte, categorias)
),
da_view AS (
    SELECT tipo_corte,
           COUNT(*)                                     AS categorias,
           SUM(clientes)                                AS clientes,
           SUM(cancelados)                              AS cancelados,
           CAST(SUM(receita_em_risco) AS DECIMAL(18,2)) AS receita_em_risco
    FROM analytics.vw_churn_por_corte
    GROUP BY tipo_corte
)
INSERT INTO #validacao (grupo, verificacao, esperado, obtido)
SELECT 'F1 fechamento por corte', c.tipo_corte + ': ' + x.metrica, x.esperado, x.obtido
FROM cortes AS c
CROSS JOIN gabarito AS g
LEFT JOIN da_view AS o ON o.tipo_corte = c.tipo_corte
CROSS APPLY (VALUES
    ('categorias',       CAST(c.categorias       AS VARCHAR(80)), CAST(o.categorias       AS VARCHAR(80))),
    ('clientes',         CAST(g.clientes         AS VARCHAR(80)), CAST(o.clientes         AS VARCHAR(80))),
    ('cancelados',       CAST(g.cancelados       AS VARCHAR(80)), CAST(o.cancelados       AS VARCHAR(80))),
    ('receita em risco', CAST(g.receita_em_risco AS VARCHAR(80)), CAST(o.receita_em_risco AS VARCHAR(80)))
) AS x (metrica, esperado, obtido);

-- ============================================================
-- F2. Valores de referência por categoria
--     formato: clientes | cancelados | taxa por clientes | taxa por receita
-- ============================================================
INSERT INTO #validacao (grupo, verificacao, esperado, obtido)
SELECT 'F2 referência por categoria',
       r.tipo_corte + ': ' + r.categoria,
       CAST(r.clientes AS VARCHAR(10)) + ' | ' + CAST(r.cancelados AS VARCHAR(10)) + ' | '
         + CAST(CAST(r.taxa_clientes AS DECIMAL(10,2)) AS VARCHAR(10)) + ' | '
         + CAST(CAST(r.taxa_receita  AS DECIMAL(10,2)) AS VARCHAR(10)),
       CAST(v.clientes AS VARCHAR(10)) + ' | ' + CAST(v.cancelados AS VARCHAR(10)) + ' | '
         + CAST(CAST(v.taxa_churn_clientes AS DECIMAL(10,2)) AS VARCHAR(10)) + ' | '
         + CAST(CAST(v.taxa_churn_receita  AS DECIMAL(10,2)) AS VARCHAR(10))
FROM (VALUES
    ('Contrato',             'Month-to-month',            3875, 1655, 42.71, 46.97),
    ('Contrato',             'One year',                  1473,  166, 11.27, 14.73),
    ('Contrato',             'Two year',                  1695,   48,  2.83,  4.04),
    ('Forma_pagamento',      'Bank transfer (automatic)', 1544,  258, 16.71, 19.37),
    ('Forma_pagamento',      'Credit card (automatic)',   1522,  232, 15.24, 17.73),
    ('Forma_pagamento',      'Electronic check',          2365, 1071, 45.29, 46.74),
    ('Forma_pagamento',      'Mailed check',              1612,  308, 19.11, 23.74),
    ('Faixa_de_permanência', '0 a 12 meses',              2186, 1037, 47.44, 56.23),
    ('Faixa_de_permanência', '13 a 24 meses',             1024,  294, 28.71, 36.74),
    ('Faixa_de_permanência', '25 a 48 meses',             1594,  325, 20.39, 26.13),
    ('Faixa_de_permanência', '49 a 72 meses',             2239,  213,  9.51, 11.86),
    ('Serviço_internet',     'DSL',                       2421,  459, 18.96, 16.02),
    ('Serviço_internet',     'Fiber optic',               3096, 1297, 41.89, 40.35),
    ('Serviço_internet',     'No',                        1526,  113,  7.40,  7.16),
    ('Idoso',                'Não Idoso',                 5901, 1393, 23.61, 27.60),
    ('Idoso',                'Idoso',                     1142,  476, 41.68, 42.15)
) AS r (tipo_corte, categoria, clientes, cancelados, taxa_clientes, taxa_receita)
LEFT JOIN analytics.vw_churn_por_corte AS v
       ON v.tipo_corte = r.tipo_corte
      AND v.categoria  = r.categoria;

-- ============================================================
-- F3. Segmentos contrato x internet (vw_pareto_segmentos e vw_segmentos_prioritarios)
-- ============================================================
INSERT INTO #validacao (grupo, verificacao, esperado, obtido)
SELECT 'F3 segmentos', x.metrica, x.esperado, x.obtido
FROM (
    SELECT COUNT(*)                                      AS segmentos,
           SUM(clientes)                                 AS clientes,
           SUM(cancelados)                               AS cancelados,
           CAST(SUM(receita_em_risco) AS DECIMAL(18,2))  AS receita_em_risco,
           CAST(MAX(participacao_acumulada_pct) AS DECIMAL(10,2)) AS ultimo_acumulado,
           MAX(qtd_dentro_pareto)                        AS dentro_pareto,
           SUM(CASE WHEN rank_risco = 1 AND servico_internet = 'Fiber optic'
                    THEN 1 ELSE 0 END)                   AS fiber_em_primeiro
    FROM analytics.vw_pareto_segmentos
) AS p
CROSS APPLY (VALUES
    ('segmentos (linhas)',                     '9',         CAST(p.segmentos         AS VARCHAR(80))),
    ('clientes somados',                       '7043',      CAST(p.clientes          AS VARCHAR(80))),
    ('cancelados somados',                     '1869',      CAST(p.cancelados        AS VARCHAR(80))),
    ('receita em risco somada',                '139130.85', CAST(p.receita_em_risco  AS VARCHAR(80))),
    ('último acumulado do Pareto',             '100.00',    CAST(p.ultimo_acumulado  AS VARCHAR(80))),
    ('segmentos dentro do Pareto de 80%',      '2',         CAST(p.dentro_pareto     AS VARCHAR(80))),
    ('contratos com Fiber optic em 1º lugar',  '3',         CAST(p.fiber_em_primeiro AS VARCHAR(80)))
) AS x (metrica, esperado, obtido);

INSERT INTO #validacao (grupo, verificacao, esperado, obtido)
SELECT 'F3 segmentos', x.metrica, x.esperado, x.obtido
FROM (
    SELECT SUM(CASE WHEN situacao = 'Prioritário'   THEN 1 ELSE 0 END) AS prioritarios,
           SUM(CASE WHEN situacao = 'Em observação' THEN 1 ELSE 0 END) AS em_observacao
    FROM analytics.vw_segmentos_prioritarios
) AS s
CROSS APPLY (VALUES
    ('segmentos prioritários',   '2', CAST(s.prioritarios   AS VARCHAR(80))),
    ('segmentos em observação',  '1', CAST(s.em_observacao  AS VARCHAR(80)))
) AS x (metrica, esperado, obtido);

--     formato: clientes | cancelados | taxa por clientes | % da receita em risco
INSERT INTO #validacao (grupo, verificacao, esperado, obtido)
SELECT 'F3 segmentos',
       r.contrato + ' x ' + r.servico_internet,
       CAST(r.clientes AS VARCHAR(10)) + ' | ' + CAST(r.cancelados AS VARCHAR(10)) + ' | '
         + CAST(CAST(r.taxa_clientes AS DECIMAL(10,2)) AS VARCHAR(10)) + ' | '
         + CAST(CAST(r.pct_risco     AS DECIMAL(10,2)) AS VARCHAR(10)),
       CAST(v.clientes AS VARCHAR(10)) + ' | ' + CAST(v.cancelados AS VARCHAR(10)) + ' | '
         + CAST(CAST(v.taxa_churn_clientes AS DECIMAL(10,2)) AS VARCHAR(10)) + ' | '
         + CAST(CAST(v.participacao_pct    AS DECIMAL(10,2)) AS VARCHAR(10))
FROM (VALUES
    ('Month-to-month', 'Fiber optic', 2128, 1162, 54.61, 72.22),
    ('Month-to-month', 'DSL',         1223,  394, 32.22, 13.20),
    ('One year',       'Fiber optic',  539,  104, 19.29,  7.60),
    ('One year',       'DSL',          570,   53,  9.30,  2.41),
    ('Two year',       'Fiber optic',  429,   31,  7.23,  2.33),
    ('Month-to-month', 'No',           524,   99, 18.89,  1.44),
    ('Two year',       'DSL',          628,   12,  1.91,  0.58),
    ('One year',       'No',           364,    9,  2.47,  0.14),
    ('Two year',       'No',           638,    5,  0.78,  0.08)
) AS r (contrato, servico_internet, clientes, cancelados, taxa_clientes, pct_risco)
LEFT JOIN analytics.vw_pareto_segmentos AS v
       ON v.contrato = r.contrato
      AND v.servico_internet = r.servico_internet;

-- ============================================================
-- F4. Modelo estrela (views vw_fato_retencao e vw_dim_*)
-- ============================================================
INSERT INTO #validacao (grupo, verificacao, esperado, obtido)
SELECT 'F4 modelo estrela', x.metrica, x.esperado, x.obtido
FROM (
    SELECT COUNT(*)                                       AS linhas,
           SUM(CAST(churn_flag AS INT))                   AS cancelados,
           CAST(SUM(mensalidade) AS DECIMAL(18,2))        AS receita_total,
           CAST(SUM(receita_em_risco) AS DECIMAL(18,2))   AS receita_em_risco,
           SUM(CASE WHEN total_cobrado IS NULL THEN 1 ELSE 0 END) AS total_nulo
    FROM analytics.vw_fato_retencao
) AS f
CROSS APPLY (VALUES
    ('vw_fato_retencao: linhas',            '7043',      CAST(f.linhas           AS VARCHAR(80))),
    ('vw_fato_retencao: cancelados',        '1869',      CAST(f.cancelados       AS VARCHAR(80))),
    ('vw_fato_retencao: receita total',     '456116.60', CAST(f.receita_total    AS VARCHAR(80))),
    ('vw_fato_retencao: receita em risco',  '139130.85', CAST(f.receita_em_risco AS VARCHAR(80))),
    ('vw_fato_retencao: total_cobrado nulo','11',        CAST(f.total_nulo       AS VARCHAR(80)))
) AS x (metrica, esperado, obtido);

-- a fato do modelo estrela e a base das consultas usam o mesmo filtro de snapshot
INSERT INTO #validacao (grupo, verificacao, esperado, obtido)
SELECT 'F4 modelo estrela',
       'vw_fato_retencao tem as mesmas linhas de vw_base_retencao_real',
       CAST((SELECT COUNT(*) FROM analytics.vw_base_retencao_real) AS VARCHAR(80)),
       CAST((SELECT COUNT(*) FROM analytics.vw_fato_retencao)      AS VARCHAR(80));

-- grão: um cliente por snapshot
INSERT INTO #validacao (grupo, verificacao, esperado, obtido)
SELECT 'F4 modelo estrela', 'fato: repetições de (sk_cliente, sk_data)', '0',
       CAST(COUNT(*) AS VARCHAR(80))
FROM (SELECT sk_cliente, sk_data
      FROM analytics.vw_fato_retencao
      GROUP BY sk_cliente, sk_data
      HAVING COUNT(*) > 1) AS rep;

-- integridade: toda linha da fato encontra a sua dimensão
INSERT INTO #validacao (grupo, verificacao, esperado, obtido)
SELECT 'F4 modelo estrela', 'fato sem par em ' + x.dimensao, '0', CAST(x.orfaos AS VARCHAR(80))
FROM (
    SELECT SUM(CASE WHEN cl.sk_cliente           IS NULL THEN 1 ELSE 0 END) AS o_cliente,
           SUM(CASE WHEN ct.sk_contrato          IS NULL THEN 1 ELSE 0 END) AS o_contrato,
           SUM(CASE WHEN pg.sk_pagamento         IS NULL THEN 1 ELSE 0 END) AS o_pagamento,
           SUM(CASE WHEN sv.sk_servico           IS NULL THEN 1 ELSE 0 END) AS o_servico,
           SUM(CASE WHEN fx.sk_faixa_permanencia IS NULL THEN 1 ELSE 0 END) AS o_faixa,
           SUM(CASE WHEN dt.sk_data              IS NULL THEN 1 ELSE 0 END) AS o_data
    FROM analytics.vw_fato_retencao AS f
    LEFT JOIN analytics.vw_dim_cliente           AS cl ON cl.sk_cliente           = f.sk_cliente
    LEFT JOIN analytics.vw_dim_contrato          AS ct ON ct.sk_contrato          = f.sk_contrato
    LEFT JOIN analytics.vw_dim_pagamento         AS pg ON pg.sk_pagamento         = f.sk_pagamento
    LEFT JOIN analytics.vw_dim_servico           AS sv ON sv.sk_servico           = f.sk_servico
    LEFT JOIN analytics.vw_dim_faixa_permanencia AS fx ON fx.sk_faixa_permanencia = f.sk_faixa_permanencia
    LEFT JOIN analytics.vw_dim_data              AS dt ON dt.sk_data              = f.sk_data
) AS t
CROSS APPLY (VALUES
    ('vw_dim_cliente',           t.o_cliente),
    ('vw_dim_contrato',          t.o_contrato),
    ('vw_dim_pagamento',         t.o_pagamento),
    ('vw_dim_servico',           t.o_servico),
    ('vw_dim_faixa_permanencia', t.o_faixa),
    ('vw_dim_data',              t.o_data)
) AS x (dimensao, orfaos);

-- dimensão cliente: uma versão por cliente, sem clientes simulados
INSERT INTO #validacao (grupo, verificacao, esperado, obtido)
SELECT 'F4 modelo estrela', x.metrica, x.esperado, x.obtido
FROM (
    SELECT COUNT(*)                                          AS linhas,
           COUNT(DISTINCT customer_id)                       AS clientes_distintos,
           SUM(CASE WHEN customer_id LIKE 'SIM-%' THEN 1 ELSE 0 END) AS simulados
    FROM analytics.vw_dim_cliente
) AS d
CROSS APPLY (VALUES
    ('vw_dim_cliente: linhas',               '7043', CAST(d.linhas              AS VARCHAR(80))),
    ('vw_dim_cliente: clientes distintos',   '7043', CAST(d.clientes_distintos  AS VARCHAR(80))),
    ('vw_dim_cliente: clientes SIM-',        '0',    CAST(d.simulados           AS VARCHAR(80)))
) AS x (metrica, esperado, obtido);

-- tamanho das demais dimensões (R14)
INSERT INTO #validacao (grupo, verificacao, esperado, obtido)
SELECT 'F4 modelo estrela', 'vw_dim_contrato: linhas', '3', CAST(COUNT(*) AS VARCHAR(80))
FROM analytics.vw_dim_contrato
UNION ALL
SELECT 'F4 modelo estrela', 'vw_dim_pagamento: linhas', '8', CAST(COUNT(*) AS VARCHAR(80))
FROM analytics.vw_dim_pagamento
UNION ALL
SELECT 'F4 modelo estrela', 'vw_dim_servico: linhas', '322', CAST(COUNT(*) AS VARCHAR(80))
FROM analytics.vw_dim_servico
UNION ALL
SELECT 'F4 modelo estrela', 'vw_dim_faixa_permanencia: linhas', '4', CAST(COUNT(*) AS VARCHAR(80))
FROM analytics.vw_dim_faixa_permanencia
UNION ALL
SELECT 'F4 modelo estrela', 'vw_dim_data: linhas', '730', CAST(COUNT(*) AS VARCHAR(80))
FROM analytics.vw_dim_data;

-- ============================================================
-- F5. Snapshots e histórico (Bloco D). Gabarito dos 3 lotes atuais.
--     formato: simulado | taxa por clientes | variação em pontos percentuais
-- ============================================================
INSERT INTO #validacao (grupo, verificacao, esperado, obtido)
SELECT 'F5 snapshots e histórico',
       'snapshot ' + CONVERT(VARCHAR(10), r.data_ref, 23),
       CAST(r.simulado AS VARCHAR(1)) + ' | '
         + CAST(CAST(r.taxa AS DECIMAL(10,2)) AS VARCHAR(10)) + ' | '
         + ISNULL(CAST(CAST(r.variacao AS DECIMAL(10,2)) AS VARCHAR(10)), 'NULL'),
       CAST(s.simulado AS VARCHAR(1)) + ' | '
         + CAST(CAST(s.taxa_churn_clientes AS DECIMAL(10,2)) AS VARCHAR(10)) + ' | '
         + ISNULL(CAST(CAST(s.variacao_clientes_pp AS DECIMAL(10,2)) AS VARCHAR(10)), 'NULL')
FROM (VALUES
    (CAST('2026-01-31' AS DATE), 0, CAST(26.54 AS DECIMAL(10,2)), CAST(NULL AS DECIMAL(10,2))),
    (CAST('2026-02-28' AS DATE), 1, CAST(27.92 AS DECIMAL(10,2)), CAST(1.39 AS DECIMAL(10,2))),
    (CAST('2026-03-31' AS DATE), 1, CAST(29.08 AS DECIMAL(10,2)), CAST(1.16 AS DECIMAL(10,2)))
) AS r (data_ref, simulado, taxa, variacao)
LEFT JOIN analytics.vw_churn_por_snapshot AS s
       ON s.data_snapshot = r.data_ref;

INSERT INTO #validacao (grupo, verificacao, esperado, obtido)
SELECT 'F5 snapshots e histórico', 'vw_churn_por_snapshot: linhas', '3', CAST(COUNT(*) AS VARCHAR(80))
FROM analytics.vw_churn_por_snapshot
UNION ALL
SELECT 'F5 snapshots e histórico', 'vw_historico_cliente: linhas (uma por versão fechada)', '285',
       CAST(COUNT(*) AS VARCHAR(80))
FROM analytics.vw_historico_cliente
UNION ALL
SELECT 'F5 snapshots e histórico', 'dim_cliente: versões fechadas', '285',
       CAST(COUNT(*) AS VARCHAR(80))
FROM dw.dim_cliente
WHERE versao_atual = 0
UNION ALL
SELECT 'F5 snapshots e histórico', 'vw_historico_cliente: mudanças vindas de lote real', '0',
       CAST(COUNT(*) AS VARCHAR(80))
FROM analytics.vw_historico_cliente
WHERE versao_simulada = 0;

-- ============================================================
-- Resultado: uma linha por verificação, e o resumo
-- ============================================================
SELECT
    grupo,
    verificacao,
    esperado,
    obtido,
    CASE WHEN esperado = obtido THEN 'OK' ELSE 'DIVERGE' END AS status
FROM #validacao
ORDER BY id;

SELECT
    COUNT(*)                                                        AS verificacoes,
    SUM(CASE WHEN esperado = obtido THEN 1 ELSE 0 END)              AS ok,
    SUM(CASE WHEN esperado = obtido THEN 0 ELSE 1 END)              AS divergencias
FROM #validacao;

DROP TABLE IF EXISTS #validacao;
GO
