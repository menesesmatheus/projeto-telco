/*
Bloco A: JOIN, GROUP BY e CASE WHEN

Objetivo: a taxa de churn por clientes e por receita, lado a lado, para cada corte. Cortes: contrato, forma de pagamento, faixa de permanência, tipo de internet e idoso.

Pontos de atenção:

a taxa por receita usa mensalidade * churn_flag no numerador, e a soma de mensalidade no denominador;
as faixas devem sair ordenadas por ordem, não pelo texto do rótulo;
se uma faixa ou categoria tivesse zero clientes, o JOIN a faria sumir. Como você a manteria?
*/

USE Projeto_Telco;
GO

WITH media_geral AS (
   SELECT
        100.0 * SUM(cancelado) /
        NULLIF(COUNT(customer_id), 0) AS media_churn_clientes,

        100.0 * SUM(receita_em_risco) /
        NULLIF(SUM(mensalidade), 0) AS media_churn_receita

    FROM analytics.vw_base_retencao_real
),

resultado AS (
    SELECT
        corte.tipo_corte,
        corte.categoria,
        corte.ordem,

        -- Volumes de clientes
        COUNT(b.customer_id) AS clientes,
        SUM(b.cancelado) AS cancelados,

        -- Volumes financeiros
        CAST(SUM(b.mensalidade) AS DECIMAL(18,2)) AS receita_total,
        CAST(SUM(b.receita_em_risco) AS DECIMAL(18,2)) AS receita_em_risco,

        -- Indicadores percentuais
        CAST(
            100.0 * SUM(b.cancelado) /
            NULLIF(COUNT(b.customer_id), 0)
            AS DECIMAL(10,2)
        ) AS taxa_churn_clientes,

        CAST(
            100.0 * SUM(b.receita_em_risco) /
            NULLIF(SUM(b.mensalidade), 0)
            AS DECIMAL(10,2)
        ) AS taxa_churn_receita

    FROM analytics.vw_base_retencao_real AS b

CROSS APPLY (VALUES
    ('Contrato', b.contrato, NULL),
    ('Faixa_de_permanência', b.faixa_permanencia, b.ordem),
    ('Forma_pagamento', b.forma_pagamento, NULL),
    ('Serviço_internet', b.servico_internet, NULL),
    ('Idoso', CASE WHEN b.idoso = 1 THEN 'Idoso' ELSE 'Não Idoso' END, NULL)
) AS corte (tipo_corte, categoria, ordem)

    GROUP BY
        corte.tipo_corte,
        corte.categoria,
        corte.ordem
)

SELECT
   r.tipo_corte,
   r.categoria,
   clientes,
   cancelados,

        -- Volumes financeiros
   receita_total,
   receita_em_risco,

        -- Indicadores percentuais
   taxa_churn_clientes,

   taxa_churn_receita,
   
   CASE
        WHEN r.taxa_churn_clientes >= m.media_churn_clientes * 1.5
            THEN 'Alto'
        WHEN r.taxa_churn_clientes >= m.media_churn_clientes * 0.8
            THEN 'Moderado'
        ELSE 'Baixo'
    END AS classificacao_churn_clientes,

    CASE
        WHEN r.taxa_churn_receita >= m.media_churn_receita * 1.5
            THEN 'Alto'
        WHEN r.taxa_churn_receita >= m.media_churn_receita * 0.8
            THEN 'Moderado'
        ELSE 'Baixo'
    END AS classificacao_churn_receita,

    CASE
        WHEN ordem IS NOT NULL THEN ordem
        ELSE RANK() OVER (
            PARTITION BY tipo_corte
            ORDER BY taxa_churn_clientes DESC
        )
    END AS ordem

FROM resultado AS r
CROSS JOIN media_geral AS m

ORDER BY
    tipo_corte,
    ordem
