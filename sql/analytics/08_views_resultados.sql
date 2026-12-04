/*
Fase 10, Bloco E: views de resultados prontos (schema analytics)

Consultas dos Blocos A a D transformadas em views. Servem ao que é regra de negócio ou
difícil de reproduzir em DAX (classificação, segmentos prioritários, Pareto, LAG entre
snapshots). As taxas aqui NÃO substituem as medidas DAX do modelo estrela: são tabelas
soltas, sem relacionamento, uma por visual ou página.

Ajustes em relação às consultas originais:
- sem ORDER BY (a ordem fica a cargo de quem consome): cada view expõe uma coluna de ordenação
  (ordem_exibicao ou posicao_pareto);
- sem USE e sem GO dentro das views; parametros no topo de cada view que tem regra;
- a agregação contrato x internet, que existia igual nos Blocos B e C, vive em
  vw_segmentos_contrato_internet (auxiliar: o Power BI não precisa importá-la);
- reexecutável (CREATE OR ALTER). Ordem de criação: a auxiliar antes das que dependem dela.

ATENÇÃO: vw_churn_por_snapshot e vw_historico_cliente incluem dados SIMULADOS, identificados
nas colunas origem/simulado e versao_simulada. Todo visual que as use deve rotular a simulação.
*/

USE Projeto_Telco;
GO

-- ============================================================
-- Bloco A: churn por corte (base: snapshot real)
-- ============================================================
CREATE OR ALTER VIEW analytics.vw_churn_por_corte AS
WITH parametros AS (
    SELECT CAST(1.5 AS DECIMAL(4,2)) AS fator_alto,
           CAST(0.8 AS DECIMAL(4,2)) AS fator_baixo
),

media_geral AS (
    SELECT
        100.0 * SUM(cancelado)        / NULLIF(COUNT(customer_id), 0) AS media_churn_clientes,
        100.0 * SUM(receita_em_risco) / NULLIF(SUM(mensalidade), 0)   AS media_churn_receita
    FROM analytics.vw_base_retencao_real
),

base_cortes AS (
    SELECT
        b.customer_id,
        b.cancelado,
        b.mensalidade,
        b.receita_em_risco,
        corte.tipo_corte,
        corte.categoria
    FROM analytics.vw_base_retencao_real AS b
    CROSS APPLY (VALUES
        ('Contrato',             b.contrato),
        ('Forma_pagamento',      b.forma_pagamento),
        ('Faixa_de_permanência', b.faixa_permanencia),
        ('Serviço_internet',     b.servico_internet),
        ('Idoso',                CASE WHEN b.idoso = 1 THEN 'Idoso' ELSE 'Não Idoso' END)
    ) AS corte (tipo_corte, categoria)
),

grade AS (
    SELECT 1 AS ordem_corte, 'Contrato' AS tipo_corte, contrato AS categoria,
           CAST(NULL AS TINYINT) AS ordem
    FROM dw.dim_contrato

    UNION ALL
    SELECT DISTINCT 2, 'Forma_pagamento', forma_pagamento, NULL
    FROM dw.dim_pagamento

    UNION ALL
    SELECT 3, 'Faixa_de_permanência', rotulo, ordem
    FROM dw.dim_faixa_permanencia

    UNION ALL
    SELECT DISTINCT 4, 'Serviço_internet', servico_internet, NULL
    FROM dw.dim_servico

    UNION ALL
    SELECT 5, 'Idoso', v.categoria, NULL
    FROM (VALUES ('Idoso'), ('Não Idoso')) AS v (categoria)
),

resultado AS (
    SELECT
        g.ordem_corte,
        g.tipo_corte,
        g.categoria,
        g.ordem,
        COUNT(bc.customer_id)                 AS clientes,
        COALESCE(SUM(bc.cancelado), 0)        AS cancelados,
        COALESCE(SUM(bc.mensalidade), 0)      AS receita_total,
        COALESCE(SUM(bc.receita_em_risco), 0) AS receita_em_risco,
        100.0 * SUM(bc.cancelado)        / NULLIF(COUNT(bc.customer_id), 0) AS taxa_clientes_bruta,
        100.0 * SUM(bc.receita_em_risco) / NULLIF(SUM(bc.mensalidade), 0)   AS taxa_receita_bruta
    FROM grade AS g
    LEFT JOIN base_cortes AS bc
           ON bc.tipo_corte = g.tipo_corte
          AND bc.categoria  = g.categoria
    GROUP BY g.ordem_corte, g.tipo_corte, g.categoria, g.ordem
)

SELECT
    r.ordem_corte,
    r.tipo_corte,
    r.categoria,
    -- faixas: ordem do cadastro; demais cortes: maior churn por clientes primeiro
    ROW_NUMBER() OVER (
        PARTITION BY r.ordem_corte
        ORDER BY COALESCE(r.ordem, 0), r.taxa_clientes_bruta DESC, r.categoria
    ) AS ordem_exibicao,
    r.clientes,
    r.cancelados,
    CAST(r.receita_total    AS DECIMAL(18,2)) AS receita_total,
    CAST(r.receita_em_risco AS DECIMAL(18,2)) AS receita_em_risco,
    CAST(r.taxa_clientes_bruta AS DECIMAL(10,2)) AS taxa_churn_clientes,
    CAST(r.taxa_receita_bruta  AS DECIMAL(10,2)) AS taxa_churn_receita,
    CASE
        WHEN r.clientes = 0 THEN 'Sem clientes'
        WHEN r.taxa_clientes_bruta >= m.media_churn_clientes * p.fator_alto  THEN 'Alto'
        WHEN r.taxa_clientes_bruta >= m.media_churn_clientes * p.fator_baixo THEN 'Moderado'
        ELSE 'Baixo'
    END AS classificacao_churn_clientes,
    CASE
        WHEN r.clientes = 0 THEN 'Sem clientes'
        WHEN r.taxa_receita_bruta >= m.media_churn_receita * p.fator_alto  THEN 'Alto'
        WHEN r.taxa_receita_bruta >= m.media_churn_receita * p.fator_baixo THEN 'Moderado'
        ELSE 'Baixo'
    END AS classificacao_churn_receita
FROM resultado AS r
CROSS JOIN media_geral AS m
CROSS JOIN parametros  AS p;
GO

-- ============================================================
-- Auxiliar: segmentos contrato x internet (base dos Blocos B e C)
-- Taxas sem arredondar: as regras das views seguintes comparam valores brutos.
-- ============================================================
CREATE OR ALTER VIEW analytics.vw_segmentos_contrato_internet AS
SELECT
    contrato,
    servico_internet,
    COUNT(customer_id)    AS clientes,
    SUM(cancelado)        AS cancelados,
    SUM(mensalidade)      AS receita_total,
    SUM(receita_em_risco) AS receita_em_risco,
    100.0 * SUM(cancelado)        / NULLIF(COUNT(customer_id), 0) AS taxa_clientes,
    100.0 * SUM(receita_em_risco) / NULLIF(SUM(mensalidade), 0)   AS taxa_receita
FROM analytics.vw_base_retencao_real
GROUP BY contrato, servico_internet;
GO

-- ============================================================
-- Bloco B: segmentos prioritários para a Marina
-- ============================================================
CREATE OR ALTER VIEW analytics.vw_segmentos_prioritarios AS
WITH parametros AS (
    SELECT CAST(1.0 AS DECIMAL(4,2)) AS fator_alto,
           CAST(0.7 AS DECIMAL(4,2)) AS fator_atencao,
           CAST(5.0 AS DECIMAL(5,2)) AS participacao_minima_pct
),

media_base AS (
    SELECT
        100.0 * SUM(cancelados) / NULLIF(SUM(clientes), 0) AS media_churn_clientes,
        SUM(receita_em_risco)                              AS receita_em_risco_total
    FROM analytics.vw_segmentos_contrato_internet
),

avaliado AS (
    SELECT
        s.contrato,
        s.servico_internet,
        s.clientes,
        s.cancelados,
        s.taxa_clientes,
        s.taxa_receita,
        s.receita_em_risco,
        m.media_churn_clientes,
        100.0 * s.receita_em_risco / NULLIF(m.receita_em_risco_total, 0) AS participacao_risco_pct,
        CASE WHEN s.taxa_clientes >= m.media_churn_clientes * p.fator_alto
             THEN 1 ELSE 0 END AS churn_alto,
        CASE WHEN s.taxa_clientes >= m.media_churn_clientes * p.fator_atencao
             THEN 1 ELSE 0 END AS churn_atencao,
        CASE WHEN 100.0 * s.receita_em_risco / NULLIF(m.receita_em_risco_total, 0)
                  >= p.participacao_minima_pct
             THEN 1 ELSE 0 END AS relevante,
        p.fator_alto,
        p.fator_atencao,
        p.participacao_minima_pct
    FROM analytics.vw_segmentos_contrato_internet AS s
    CROSS JOIN media_base AS m
    CROSS JOIN parametros AS p
)

SELECT
    ROW_NUMBER() OVER (ORDER BY receita_em_risco DESC, contrato, servico_internet) AS ordem_exibicao,
    contrato,
    servico_internet,
    clientes,
    cancelados,
    CAST(taxa_clientes AS DECIMAL(10,2))          AS taxa_churn_clientes,
    CAST(taxa_receita  AS DECIMAL(10,2))          AS taxa_churn_receita,
    CAST(receita_em_risco AS DECIMAL(18,2))       AS receita_em_risco,
    CAST(participacao_risco_pct AS DECIMAL(10,2)) AS pct_receita_em_risco,
    CAST(media_churn_clientes AS DECIMAL(10,2))   AS media_base_clientes,
    CASE
        WHEN relevante = 1 AND churn_alto    = 1 THEN 'Prioritário'
        WHEN relevante = 1 AND churn_atencao = 1 THEN 'Em observação'
        WHEN churn_alto = 1                      THEN 'Churn alto, pouco relevante'
        WHEN relevante  = 1                      THEN 'Relevante, churn baixo'
        ELSE 'Fora'
    END AS situacao,
    fator_alto               AS regra_fator_alto,
    fator_atencao            AS regra_fator_atencao,
    participacao_minima_pct  AS regra_participacao_minima_pct
FROM avaliado;
GO

-- ============================================================
-- Bloco C: ranking por contrato, participação e Pareto
-- ============================================================
CREATE OR ALTER VIEW analytics.vw_pareto_segmentos AS
WITH parametros AS (
    SELECT CAST(80.0 AS DECIMAL(5,2)) AS limite_pareto
),

com_participacao AS (
    SELECT
        s.contrato,
        s.servico_internet,
        s.clientes,
        s.cancelados,
        s.receita_em_risco,
        s.taxa_clientes,
        s.taxa_receita,
        RANK() OVER (PARTITION BY s.contrato ORDER BY s.receita_em_risco DESC) AS rank_risco,
        100.0 * s.receita_em_risco / SUM(s.receita_em_risco) OVER ()           AS participacao
    FROM analytics.vw_segmentos_contrato_internet AS s
),

com_acumulado AS (
    SELECT
        c.*,
        SUM(c.participacao) OVER (
            ORDER BY c.receita_em_risco DESC, c.contrato, c.servico_internet
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS participacao_acumulada
    FROM com_participacao AS c
),

pareto AS (
    SELECT
        a.*,
        p.limite_pareto,
        CASE WHEN a.participacao_acumulada - a.participacao < p.limite_pareto
             THEN 1 ELSE 0 END AS dentro_pareto
    FROM com_acumulado AS a
    CROSS JOIN parametros AS p
)

SELECT
    ROW_NUMBER() OVER (ORDER BY receita_em_risco DESC, contrato, servico_internet) AS posicao_pareto,
    contrato,
    servico_internet,
    clientes,
    cancelados,
    CAST(taxa_clientes AS DECIMAL(5,2))            AS taxa_churn_clientes,
    CAST(taxa_receita  AS DECIMAL(5,2))            AS taxa_churn_receita,
    CAST(receita_em_risco AS DECIMAL(18,2))        AS receita_em_risco,
    rank_risco,
    CAST(participacao AS DECIMAL(10,2))            AS participacao_pct,
    CAST(participacao_acumulada AS DECIMAL(10,2))  AS participacao_acumulada_pct,
    dentro_pareto,
    SUM(dentro_pareto) OVER ()                     AS qtd_dentro_pareto,
    limite_pareto
FROM pareto;
GO

-- ============================================================
-- Bloco D1: churn por snapshot, com variação (LAG)
-- ATENÇÃO: só o primeiro snapshot é real; a "tendência" vem dos parâmetros da simulação.
-- ============================================================
CREATE OR ALTER VIEW analytics.vw_churn_por_snapshot AS
WITH snapshots AS (
    SELECT
        b.id_lote,
        b.data_snapshot,
        c.simulado,
        COUNT(b.customer_id)    AS clientes,
        SUM(b.cancelado)        AS cancelados,
        100.0 * SUM(b.cancelado)        / NULLIF(COUNT(b.customer_id), 0) AS taxa_clientes,
        100.0 * SUM(b.receita_em_risco) / NULLIF(SUM(b.mensalidade), 0)   AS taxa_receita
    FROM analytics.vw_base_retencao_total AS b
    JOIN dw.controle_carga AS c
           ON c.id_lote = b.id_lote
          AND c.status = 'SUCESSO'
    GROUP BY b.id_lote, b.data_snapshot, c.simulado
),

com_variacao AS (
    SELECT
        s.*,
        s.taxa_clientes - LAG(s.taxa_clientes) OVER (ORDER BY s.data_snapshot) AS variacao_clientes_pp,
        s.taxa_receita  - LAG(s.taxa_receita)  OVER (ORDER BY s.data_snapshot) AS variacao_receita_pp
    FROM snapshots AS s
)

SELECT
    id_lote,
    data_snapshot,
    simulado,
    CASE WHEN simulado = 1 THEN 'SIMULADO' ELSE 'Real' END AS origem,
    clientes,
    cancelados,
    CAST(taxa_clientes        AS DECIMAL(10,2)) AS taxa_churn_clientes,
    CAST(variacao_clientes_pp AS DECIMAL(10,2)) AS variacao_clientes_pp,
    CAST(taxa_receita         AS DECIMAL(10,2)) AS taxa_churn_receita,
    CAST(variacao_receita_pp  AS DECIMAL(10,2)) AS variacao_receita_pp
FROM com_variacao;
GO

-- ============================================================
-- Bloco D2: histórico do cliente, uma linha por MUDANÇA (versão com anterior)
-- ============================================================
CREATE OR ALTER VIEW analytics.vw_historico_cliente AS
WITH historico AS (
    SELECT
        c.customer_id,
        c.data_inicio,
        c.data_fim,
        c.versao_atual,
        l.simulado AS versao_simulada,
        LAG(c.parceiro)    OVER (PARTITION BY c.customer_id ORDER BY c.data_inicio) AS parceiro_anterior,
        c.parceiro                                                                  AS parceiro_atual,
        LAG(c.dependentes) OVER (PARTITION BY c.customer_id ORDER BY c.data_inicio) AS dependentes_anterior,
        c.dependentes                                                               AS dependentes_atual,
        LAG(c.idoso)       OVER (PARTITION BY c.customer_id ORDER BY c.data_inicio) AS idoso_anterior,
        c.idoso                                                                     AS idoso_atual
    FROM dw.dim_cliente AS c
    JOIN stg.controle_lote AS l ON l.id_lote = c.id_lote_origem
)

SELECT
    customer_id,
    data_inicio,
    data_fim,
    versao_atual,
    versao_simulada,
    parceiro_anterior,    parceiro_atual,
    dependentes_anterior, dependentes_atual,
    idoso_anterior,       idoso_atual,
    CASE WHEN parceiro_anterior    <> parceiro_atual    THEN 1 ELSE 0 END AS mudou_parceiro,
    CASE WHEN dependentes_anterior <> dependentes_atual THEN 1 ELSE 0 END AS mudou_dependentes,
    CASE WHEN idoso_anterior       <> idoso_atual       THEN 1 ELSE 0 END AS mudou_idoso
FROM historico
WHERE parceiro_anterior IS NOT NULL;
GO
