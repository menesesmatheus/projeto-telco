USE Projeto_Telco;
GO

DECLARE @id_lote INT = (SELECT MAX(id_lote)
                        FROM stg.controle_lote
                        WHERE status = 'SUCESSO');

IF @id_lote IS NULL
    THROW 50001, 'Nenhum lote com status SUCESSO na Staging.', 1;

INSERT INTO dw.fato_retencao (
    sk_cliente, sk_contrato, sk_pagamento, sk_servico, sk_faixa_permanencia,
    churn_flag, mensalidade, total_cobrado, meses_permanencia,
    id_lote_origem
)
SELECT
    c.sk_cliente,
    ct.sk_contrato,
    p.sk_pagamento,
    sv.sk_servico,
    f.sk_faixa_permanencia,
    CASE WHEN s.Churn = 'Yes' THEN 1 ELSE 0 END,
    TRY_CAST(s.MonthlyCharges AS DECIMAL(10,2)),
    TRY_CAST(NULLIF(LTRIM(RTRIM(s.TotalCharges)), '') AS DECIMAL(10,2)),
    TRY_CAST(s.tenure AS SMALLINT),
    s.id_lote
FROM stg.telco_clientes AS s
LEFT JOIN dw.dim_cliente AS c
       ON c.customer_id = s.customerID
LEFT JOIN dw.dim_contrato AS ct
       ON ct.contrato = s.[Contract]
LEFT JOIN dw.dim_pagamento AS p
       ON p.fatura_digital  = s.PaperlessBilling
      AND p.forma_pagamento = s.PaymentMethod
LEFT JOIN dw.dim_servico AS sv
       ON sv.servico_telefone     = s.PhoneService
      AND sv.multiplas_linhas     = s.MultipleLines
      AND sv.servico_internet     = s.InternetService
      AND sv.seguranca_online     = s.OnlineSecurity
      AND sv.backup_online        = s.OnlineBackup
      AND sv.protecao_dispositivo = s.DeviceProtection
      AND sv.suporte_tecnico      = s.TechSupport
      AND sv.streaming_tv         = s.StreamingTV
      AND sv.streaming_filmes     = s.StreamingMovies
LEFT JOIN dw.dim_faixa_permanencia AS f
       ON TRY_CAST(s.tenure AS INT) BETWEEN f.meses_min AND f.meses_max
WHERE s.id_lote = @id_lote
  AND NOT EXISTS (SELECT 1
                  FROM dw.fato_retencao AS fr
                  WHERE fr.sk_cliente     = c.sk_cliente
                    AND fr.id_lote_origem = s.id_lote);
GO