-- Consultas que só são possíveis com histórico. ATENÇÃO: os lotes simulados
-- (simulado = 1) NÃO são dados reais; os resultados servem para demonstrar a técnica.
USE Projeto_Telco;
GO

-- 1. Taxa de churn por snapshot (linha do tempo; só o lote 1 é real)
SELECT d.data, c.simulado,
       COUNT(*)                                   AS clientes,
       SUM(CAST(f.churn_flag AS INT))             AS cancelados,
       CAST(100.0 * SUM(CAST(f.churn_flag AS INT)) / COUNT(*) AS DECIMAL(5,2)) AS taxa_churn_pct
FROM dw.fato_retencao AS f
JOIN dw.dim_data AS d ON d.sk_data = f.sk_data
JOIN dw.controle_carga AS c ON c.id_lote = f.id_lote_origem AND c.status = 'SUCESSO'
GROUP BY d.data, c.simulado
ORDER BY d.data;

-- 2. Histórico de clientes com 3 versões (mudaram duas vezes)
WITH multiplas AS (
    SELECT customer_id FROM dw.dim_cliente GROUP BY customer_id HAVING COUNT(*) >= 3
)
SELECT TOP 12 c.customer_id, c.idoso, c.parceiro, c.dependentes,
       c.data_inicio, c.data_fim, c.versao_atual
FROM dw.dim_cliente AS c
JOIN multiplas AS m ON m.customer_id = c.customer_id
ORDER BY c.customer_id, c.data_inicio;

-- 3. Churn por "parceiro" no snapshot de 2026-02-28
--    a) como o cliente ERA na época (usa a versão ligada à fato: SCD Tipo 2)
SELECT 'na época' AS visao, c.parceiro, COUNT(*) AS clientes,
       SUM(CAST(f.churn_flag AS INT)) AS cancelados
FROM dw.fato_retencao AS f
JOIN dw.dim_cliente AS c ON c.sk_cliente = f.sk_cliente
JOIN dw.dim_data AS d ON d.sk_data = f.sk_data
WHERE d.data = '2026-02-28'
GROUP BY c.parceiro;

--    b) como o cliente É hoje (versão atual aplicada ao passado: o que um Tipo 1 mostraria)
SELECT 'hoje' AS visao, atual.parceiro, COUNT(*) AS clientes,
       SUM(CAST(f.churn_flag AS INT)) AS cancelados
FROM dw.fato_retencao AS f
JOIN dw.dim_cliente AS c ON c.sk_cliente = f.sk_cliente
JOIN dw.dim_cliente AS atual ON atual.customer_id = c.customer_id AND atual.versao_atual = 1
JOIN dw.dim_data AS d ON d.sk_data = f.sk_data
WHERE d.data = '2026-02-28'
GROUP BY atual.parceiro;
GO
