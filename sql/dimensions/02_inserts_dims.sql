USE Projeto_Telco;
GO

INSERT INTO dw.dim_contrato (contrato)
SELECT DISTINCT s.[Contract]
FROM stg.telco_clientes AS s
WHERE s.id_lote = (SELECT MAX(id_lote)
                   FROM stg.controle_lote
                   WHERE status = 'SUCESSO')
  AND NOT EXISTS (SELECT 1
                  FROM dw.dim_contrato AS d
                  WHERE d.contrato = s.[Contract]);
GO

INSERT INTO dw.dim_pagamento (fatura_digital, forma_pagamento)
SELECT DISTINCT s.PaperlessBilling, s.PaymentMethod
FROM stg.telco_clientes AS s
WHERE s.id_lote = (SELECT MAX(id_lote)
                   FROM stg.controle_lote
                   WHERE status = 'SUCESSO')
  AND NOT EXISTS (SELECT 1
                  FROM dw.dim_pagamento AS d
                  WHERE d.fatura_digital = s.PaperlessBilling and d.forma_pagamento = s.PaymentMethod);
GO

INSERT INTO dw.dim_faixa_permanencia (rotulo, meses_min, meses_max, ordem)
SELECT v.rotulo, v.meses_min, v.meses_max, v.ordem
FROM (VALUES
        ('0 a 12 meses',  0, 12, 1),
        ('13 a 24 meses', 13, 24, 2),
        ('25 a 48 meses', 25, 48, 3),
        ('49 a 72 meses', 49, 72, 4)
     ) AS v(rotulo, meses_min, meses_max, ordem)
WHERE NOT EXISTS (SELECT 1
                  FROM dw.dim_faixa_permanencia AS d
                  WHERE d.rotulo = v.rotulo);
GO

INSERT INTO dw.dim_servico (
    servico_telefone, multiplas_linhas, servico_internet,
    seguranca_online, backup_online, protecao_dispositivo,
    suporte_tecnico, streaming_tv, streaming_filmes
)
SELECT DISTINCT
    s.PhoneService, s.MultipleLines, s.InternetService,
    s.OnlineSecurity, s.OnlineBackup, s.DeviceProtection,
    s.TechSupport, s.StreamingTV, s.StreamingMovies
FROM stg.telco_clientes AS s
WHERE s.id_lote = (SELECT MAX(id_lote)
                   FROM stg.controle_lote
                   WHERE status = 'SUCESSO')
  AND NOT EXISTS (SELECT 1
                  FROM dw.dim_servico AS d
                  WHERE d.servico_telefone     = s.PhoneService
                    AND d.multiplas_linhas     = s.MultipleLines
                    AND d.servico_internet     = s.InternetService
                    AND d.seguranca_online     = s.OnlineSecurity
                    AND d.backup_online        = s.OnlineBackup
                    AND d.protecao_dispositivo = s.DeviceProtection
                    AND d.suporte_tecnico      = s.TechSupport
                    AND d.streaming_tv         = s.StreamingTV
                    AND d.streaming_filmes     = s.StreamingMovies);
GO

INSERT INTO dw.dim_cliente (customer_id, genero, idoso, parceiro, dependentes)
SELECT
    s.customerID,
    s.gender,
    TRY_CAST(s.SeniorCitizen AS TINYINT),
    s.Partner,
    s.Dependents
FROM stg.telco_clientes AS s
WHERE s.id_lote = (SELECT MAX(id_lote)
                   FROM stg.controle_lote
                   WHERE status = 'SUCESSO')
  AND NOT EXISTS (SELECT 1
                  FROM dw.dim_cliente AS d
                  WHERE d.customer_id = s.customerID);
GO