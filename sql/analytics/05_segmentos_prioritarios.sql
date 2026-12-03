/*
Fase 10, Bloco B: CTE e subconsulta

Pedido da Marina: 3 a 5 segmentos com churn alto e relevância financeira.
Cruzamento: contrato x tipo de internet (9 segmentos). Base: último snapshot REAL.
*/
USE Projeto_Telco;
GO

-- ============================================================
-- 1. Os 9 segmentos, avaliados pela regra
-- ============================================================
WITH parametros AS (
    SELECT CAST(1.0 AS DECIMAL(4,2)) AS fator_alto,
           CAST(0.7 AS DECIMAL(4,2)) AS fator_atencao,
           CAST(5.0 AS DECIMAL(5,2)) AS participacao_minima_pct
),

media_base AS (
    SELECT
        100.0 * SUM(cancelado) / NULLIF(COUNT(customer_id), 0) AS media_churn_clientes,
        SUM(receita_em_risco)                                  AS receita_em_risco_total
    FROM analytics.vw_base_retencao_real
),

segmentos AS (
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
    GROUP BY contrato, servico_internet
),

avaliado AS (
    SELECT
        s.*,
        m.media_churn_clientes,
        100.0 * s.receita_em_risco / NULLIF(m.receita_em_risco_total, 0) AS participacao_risco_pct,
        CASE WHEN s.taxa_clientes >= m.media_churn_clientes * p.fator_alto
             THEN 1 ELSE 0 END AS churn_alto,
        CASE WHEN s.taxa_clientes >= m.media_churn_clientes * p.fator_atencao
             THEN 1 ELSE 0 END AS churn_atencao,
        CASE WHEN 100.0 * s.receita_em_risco / NULLIF(m.receita_em_risco_total, 0)
                  >= p.participacao_minima_pct
             THEN 1 ELSE 0 END AS relevante
    FROM segmentos AS s
    CROSS JOIN media_base AS m
    CROSS JOIN parametros AS p
)

SELECT
    contrato,
    servico_internet,
    clientes,
    cancelados,
    CAST(taxa_clientes AS DECIMAL(10,2))         AS taxa_churn_clientes,
    CAST(taxa_receita  AS DECIMAL(10,2))         AS taxa_churn_receita,
    CAST(receita_em_risco AS DECIMAL(18,2))      AS receita_em_risco,
    CAST(participacao_risco_pct AS DECIMAL(10,2)) AS pct_receita_em_risco,
    CAST(media_churn_clientes AS DECIMAL(10,2))  AS media_base_clientes,
    CASE
        WHEN relevante = 1 AND churn_alto    = 1 THEN 'Prioritário'
        WHEN relevante = 1 AND churn_atencao = 1 THEN 'Em observação'
        WHEN churn_alto = 1                      THEN 'Churn alto, pouco relevante'
        WHEN relevante  = 1                      THEN 'Relevante, churn baixo'
        ELSE 'Fora'
    END AS situacao
FROM avaliado
ORDER BY receita_em_risco DESC;
GO

-- ============================================================
-- 2. Sensibilidade: quantos segmentos sobram em cada combinação de limites
--    (segmentos que são relevantes E têm churn >= fator x média da base)
-- ============================================================
WITH media_base AS (
    SELECT
        100.0 * SUM(cancelado) / NULLIF(COUNT(customer_id), 0) AS media_churn_clientes,
        SUM(receita_em_risco)                                  AS receita_em_risco_total
    FROM analytics.vw_base_retencao_real
),

segmentos AS (
    SELECT
        b.contrato,
        b.servico_internet,
        100.0 * SUM(b.cancelado) / NULLIF(COUNT(b.customer_id), 0)  AS taxa_clientes,
        100.0 * SUM(b.receita_em_risco) / NULLIF(m.receita_em_risco_total, 0) AS participacao_pct
    FROM analytics.vw_base_retencao_real AS b
    CROSS JOIN media_base AS m
    GROUP BY b.contrato, b.servico_internet, m.receita_em_risco_total
),

cenarios AS (
    SELECT f.fator_churn, p.participacao_minima_pct
    FROM (VALUES (1.0), (0.8), (0.7), (0.5)) AS f (fator_churn)
    CROSS JOIN (VALUES (2.0), (5.0), (10.0)) AS p (participacao_minima_pct)
)

SELECT
    c.fator_churn,
    c.participacao_minima_pct,
    SUM(CASE WHEN s.taxa_clientes >= m.media_churn_clientes * c.fator_churn
              AND s.participacao_pct >= c.participacao_minima_pct
             THEN 1 ELSE 0 END)                                          AS segmentos,
    CAST(SUM(CASE WHEN s.taxa_clientes >= m.media_churn_clientes * c.fator_churn
                   AND s.participacao_pct >= c.participacao_minima_pct
                  THEN s.participacao_pct ELSE 0 END) AS DECIMAL(10,2))  AS pct_receita_em_risco_coberta
FROM cenarios AS c
CROSS JOIN segmentos AS s
CROSS JOIN media_base AS m
GROUP BY c.fator_churn, c.participacao_minima_pct
ORDER BY c.fator_churn DESC, c.participacao_minima_pct;
GO
