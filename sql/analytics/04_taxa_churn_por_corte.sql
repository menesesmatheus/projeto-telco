/*
Fase 10, Bloco A: JOIN, GROUP BY e CASE WHEN

Objetivo: taxa de churn por clientes e por receita, lado a lado, para cada corte
(contrato, forma de pagamento, faixa de permanência, tipo de internet e idoso).

*/

USE Projeto_Telco;
GO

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

-- Base "empilhada": cada cliente aparece uma vez por corte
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

-- Grade: todas as categorias que DEVEM aparecer, mesmo com zero clientes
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
        COUNT(bc.customer_id)                 AS clientes,          -- 0 quando não há par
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
    r.tipo_corte,
    r.categoria,
    r.clientes,
    r.cancelados,
    CAST(r.receita_total    AS DECIMAL(18,2)) AS receita_total,
    CAST(r.receita_em_risco AS DECIMAL(18,2)) AS receita_em_risco,
    CAST(r.taxa_clientes_bruta AS DECIMAL(10,2)) AS taxa_churn_clientes,
    CAST(r.taxa_receita_bruta  AS DECIMAL(10,2)) AS taxa_churn_receita,

    -- A classificação usa a taxa bruta (sem arredondar) para não mudar de classe por centésimos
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

FROM resultado   AS r
CROSS JOIN media_geral AS m
CROSS JOIN parametros  AS p
ORDER BY
    r.ordem_corte,
    COALESCE(r.ordem, 0),                    -- faixas: ordem do cadastro
    r.taxa_clientes_bruta DESC,              -- demais cortes: maior churn primeiro
    r.categoria;                             -- desempate determinístico
GO