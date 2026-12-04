/*
Fase 10, Bloco D: LAG e LEAD

ATENÇÃO: só o primeiro snapshot (31/01/2026) é real. Os demais (28/02 e 31/03/2026)
são SIMULADOS. A "tendência" de alta do churn vem dos parâmetros da simulação
(churn_novos = 120 e 100 em src/simulation/gerar_snapshots.py), NÃO é um achado sobre clientes.
Estas consultas demonstram a técnica.

D1. Churn por snapshot, com a variação em pontos percentuais em relação ao snapshot anterior.
D2. Histórico do cliente: para cada versão em dw.dim_cliente, o valor anterior e o atual
    dos atributos SCD Tipo 2 (idoso, parceiro, dependentes). Prova que o SCD2 guardou a história.
D3. Provas: contagens e vigências.

Referência esperada:
  D1: 26,54% (real), 27,92% e 29,08% (simulados); variação NULL, ~+1,39 e ~+1,16 pp.
  D2/D3: LAG não nulo em 285 linhas (uma por versão fechada).
*/

USE Projeto_Telco;
GO

-- ============================================================
-- D1. Churn por snapshot, com variação (LAG)
--     Base: view total (todos os lotes carregados com sucesso, reais e simulados).
--     simulado vem de dw.controle_carga (um SUCESSO por lote: o JOIN não duplica linhas).
-- ============================================================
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
        -- sem valor padrão: a primeira linha fica NULL (não há snapshot anterior)
        s.taxa_clientes - LAG(s.taxa_clientes) OVER (ORDER BY s.data_snapshot) AS variacao_clientes_pp,
        s.taxa_receita  - LAG(s.taxa_receita)  OVER (ORDER BY s.data_snapshot) AS variacao_receita_pp
    FROM snapshots AS s
)

SELECT
    id_lote,
    data_snapshot,
    simulado,
    clientes,
    cancelados,
    CAST(taxa_clientes        AS DECIMAL(10,2)) AS taxa_churn_clientes,
    CAST(variacao_clientes_pp AS DECIMAL(10,2)) AS variacao_clientes_pp,
    CAST(taxa_receita         AS DECIMAL(10,2)) AS taxa_churn_receita,
    CAST(variacao_receita_pp  AS DECIMAL(10,2)) AS variacao_receita_pp
FROM com_variacao
ORDER BY data_snapshot;
GO

-- ============================================================
-- D2. Histórico do cliente: versão anterior x versão atual (LAG por cliente)
--     Lê dw.dim_cliente direto (uma linha por VERSÃO). A view de retenção teria
--     uma linha por cliente por snapshot, e não serve para mostrar versões.
--     Mostra só as versões que têm uma anterior (as 285 criadas por mudança).
-- ============================================================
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
WHERE parceiro_anterior IS NOT NULL      -- filtro sobre a janela: só é possível fora da CTE
ORDER BY customer_id, data_inicio;
GO

-- ============================================================
-- D3. Provas
--     Esperado: versoes_fechadas = 285 e cada LAG não nulo = 285;
--               genero_mudou = 0 (Tipo 1 sobrescreve, não guarda história);
--               vigencias_com_buraco = 0 (LEAD do início = data_fim da versão).
-- ============================================================
WITH h AS (
    SELECT
        genero, data_fim, versao_atual,
        LAG(parceiro)    OVER (PARTITION BY customer_id ORDER BY data_inicio) AS parceiro_anterior,
        LAG(dependentes) OVER (PARTITION BY customer_id ORDER BY data_inicio) AS dependentes_anterior,
        LAG(idoso)       OVER (PARTITION BY customer_id ORDER BY data_inicio) AS idoso_anterior,
        LAG(genero)      OVER (PARTITION BY customer_id ORDER BY data_inicio) AS genero_anterior,
        LEAD(data_inicio) OVER (PARTITION BY customer_id ORDER BY data_inicio) AS proximo_inicio
    FROM dw.dim_cliente
)
SELECT
    COUNT(*)                                                     AS versoes,
    SUM(CASE WHEN versao_atual = 0 THEN 1 ELSE 0 END)            AS versoes_fechadas,
    COUNT(parceiro_anterior)                                     AS lag_parceiro_nao_nulo,
    COUNT(dependentes_anterior)                                  AS lag_dependentes_nao_nulo,
    COUNT(idoso_anterior)                                        AS lag_idoso_nao_nulo,
    SUM(CASE WHEN genero_anterior <> genero THEN 1 ELSE 0 END)   AS genero_mudou,
    SUM(CASE WHEN proximo_inicio IS NOT NULL
              AND proximo_inicio <> data_fim THEN 1 ELSE 0 END)  AS vigencias_com_buraco
FROM h;
GO