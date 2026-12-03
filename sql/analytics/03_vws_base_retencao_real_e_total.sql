
--Criação das views bases para as consultas analiticas (Fase 10)


USE Projeto_Telco;
GO

CREATE SCHEMA analytics;
GO

CREATE OR ALTER VIEW analytics.vw_base_retencao_real AS
SELECT
   f.id_lote_origem as id_lote,
   f.churn_flag as cancelado,
   f.mensalidade,
   f.meses_permanencia,
   f.total_cobrado,
   c.customer_id,
   c.genero,
   c.idoso,
   c.dependentes,
   ct.contrato,
   d.[data] as data_snapshot,
   p.fatura_digital,
   p.forma_pagamento,
   s.backup_online,
   s.multiplas_linhas,
   s.protecao_dispositivo,
   s.seguranca_online,
   s.servico_internet,
   s.servico_telefone,
   s.streaming_filmes,
   s.streaming_tv,
   s.suporte_tecnico,
   fx.rotulo as faixa_permanencia,
   fx.ordem,
   f.mensalidade * f.churn_flag as receita_em_risco
FROM dw.fato_retencao AS f
JOIN dw.dim_cliente            AS c  ON c.sk_cliente = f.sk_cliente
JOIN dw.dim_contrato           AS ct ON ct.sk_contrato = f.sk_contrato
JOIN dw.dim_pagamento          AS p  ON p.sk_pagamento = f.sk_pagamento
JOIN dw.dim_servico            AS s  ON s.sk_servico = f.sk_servico
JOIN dw.dim_faixa_permanencia  AS fx ON fx.sk_faixa_permanencia = f.sk_faixa_permanencia
JOIN dw.dim_data               AS d  ON d.sk_data = f.sk_data
JOIN dw.controle_carga         AS cc ON cc.id_lote = f.id_lote_origem
WHERE cc.status = 'SUCESSO'
  AND cc.simulado = 0
  AND cc.data_referencia = (SELECT MAX(data_referencia) FROM dw.controle_carga
                            WHERE status = 'SUCESSO' AND simulado = 0)
GO


CREATE OR ALTER VIEW analytics.vw_base_retencao_total AS
SELECT
   f.id_lote_origem as id_lote,
   f.churn_flag as cancelado,
   f.mensalidade,
   f.meses_permanencia,
   f.total_cobrado,
   c.customer_id,
   c.genero,
   c.idoso,
   c.dependentes,
   ct.contrato,
   d.[data] as data_snapshot,
   p.fatura_digital,
   p.forma_pagamento,
   s.backup_online,
   s.multiplas_linhas,
   s.protecao_dispositivo,
   s.seguranca_online,
   s.servico_internet,
   s.servico_telefone,
   s.streaming_filmes,
   s.streaming_tv,
   s.suporte_tecnico,
   fx.rotulo as faixa_permanencia,
   fx.ordem,
   f.mensalidade * f.churn_flag as receita_em_risco
FROM dw.fato_retencao AS f
JOIN dw.dim_cliente            AS c  ON c.sk_cliente = f.sk_cliente
JOIN dw.dim_contrato           AS ct ON ct.sk_contrato = f.sk_contrato
JOIN dw.dim_pagamento          AS p  ON p.sk_pagamento = f.sk_pagamento
JOIN dw.dim_servico            AS s  ON s.sk_servico = f.sk_servico
JOIN dw.dim_faixa_permanencia  AS fx ON fx.sk_faixa_permanencia = f.sk_faixa_permanencia
JOIN dw.dim_data               AS d  ON d.sk_data = f.sk_data
JOIN dw.controle_carga         AS cc ON cc.id_lote = f.id_lote_origem
WHERE cc.[status] = 'SUCESSO'
GO

