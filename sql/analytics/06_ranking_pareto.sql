WITH parametros as (
    SELECT 80.0 AS limite_pareto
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
com_participacao AS (
    SELECT
        s.*,
        RANK() OVER (PARTITION BY contrato ORDER BY receita_em_risco DESC) AS rank_risco,
        100.0 * receita_em_risco / SUM(receita_em_risco) OVER ()           AS participacao
    FROM segmentos AS s
),
com_acumulado AS (
    SELECT
        p.*,
        SUM(participacao) OVER (
            ORDER BY receita_em_risco DESC, contrato, servico_internet
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS participacao_acumulada
    FROM com_participacao AS p
),
pareto as (
    SELECT
        a.*,
        CASE 
            WHEN participacao_acumulada - participacao < limite_pareto
            THEN 1 ELSE 0 
        END AS dentro_pareto
    FROM com_acumulado as a
    CROSS JOIN parametros
)
SELECT
    contrato,
    servico_internet,
    clientes,
    cancelados,
    CAST(taxa_clientes AS DECIMAL(5,2))            AS taxa_churn_clientes,
    CAST(taxa_receita  AS DECIMAL(5,2))            AS taxa_churn_receita,
    rank_risco,
    CAST(participacao AS DECIMAL(10,2))            AS participacao_pct,
    CAST(participacao_acumulada AS DECIMAL(10,2))  AS participacao_acumulada_pct,
    dentro_pareto,
    SUM(dentro_pareto) OVER () as qtd_dentro_pareto

FROM pareto
ORDER BY receita_em_risco DESC, contrato, servico_internet;