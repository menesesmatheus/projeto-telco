USE Projeto_Telco;
GO

CREATE OR ALTER PROCEDURE dw.sp_carregar_dw
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @id_lote INT = (SELECT MAX(id_lote)
                            FROM stg.controle_lote
                            WHERE status = 'SUCESSO');

    DECLARE @n_contrato INT, @n_pagamento INT, @n_faixa INT,
            @n_servico  INT, @n_cliente   INT, @n_fato  INT;

    IF @id_lote IS NULL
        THROW 50001, 'Nenhum lote com status SUCESSO na Staging.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- 1. dimensões (a ordem entre elas é livre)
        INSERT INTO dw.dim_contrato (contrato)
        SELECT DISTINCT s.[Contract]
        FROM stg.telco_clientes AS s
        WHERE s.id_lote = @id_lote
          AND NOT EXISTS (SELECT 1 FROM dw.dim_contrato AS d
                          WHERE d.contrato = s.[Contract]);
        SET @n_contrato = @@ROWCOUNT;

        INSERT INTO dw.dim_pagamento (fatura_digital, forma_pagamento)
        SELECT DISTINCT s.PaperlessBilling, s.PaymentMethod
        FROM stg.telco_clientes AS s
        WHERE s.id_lote = @id_lote
          AND NOT EXISTS (SELECT 1 FROM dw.dim_pagamento AS d
                          WHERE d.fatura_digital  = s.PaperlessBilling
                            AND d.forma_pagamento = s.PaymentMethod);
        SET @n_pagamento = @@ROWCOUNT;

        INSERT INTO dw.dim_faixa_permanencia (rotulo, meses_min, meses_max, ordem)
        SELECT v.rotulo, v.meses_min, v.meses_max, v.ordem
        FROM (VALUES ('0 a 12 meses',   0, 12, 1),
                     ('13 a 24 meses', 13, 24, 2),
                     ('25 a 48 meses', 25, 48, 3),
                     ('49 a 72 meses', 49, 72, 4)
             ) AS v(rotulo, meses_min, meses_max, ordem)
        WHERE NOT EXISTS (SELECT 1 FROM dw.dim_faixa_permanencia AS d
                          WHERE d.rotulo = v.rotulo);
        SET @n_faixa = @@ROWCOUNT;

        INSERT INTO dw.dim_servico (
            servico_telefone, multiplas_linhas, servico_internet,
            seguranca_online, backup_online, protecao_dispositivo,
            suporte_tecnico, streaming_tv, streaming_filmes)
        SELECT DISTINCT
            s.PhoneService, s.MultipleLines, s.InternetService,
            s.OnlineSecurity, s.OnlineBackup, s.DeviceProtection,
            s.TechSupport, s.StreamingTV, s.StreamingMovies
        FROM stg.telco_clientes AS s
        WHERE s.id_lote = @id_lote
          AND NOT EXISTS (SELECT 1 FROM dw.dim_servico AS d
                          WHERE d.servico_telefone     = s.PhoneService
                            AND d.multiplas_linhas     = s.MultipleLines
                            AND d.servico_internet     = s.InternetService
                            AND d.seguranca_online     = s.OnlineSecurity
                            AND d.backup_online        = s.OnlineBackup
                            AND d.protecao_dispositivo = s.DeviceProtection
                            AND d.suporte_tecnico      = s.TechSupport
                            AND d.streaming_tv         = s.StreamingTV
                            AND d.streaming_filmes     = s.StreamingMovies);
        SET @n_servico = @@ROWCOUNT;

        INSERT INTO dw.dim_cliente (customer_id, genero, idoso, parceiro, dependentes)
        SELECT s.customerID, s.gender, TRY_CAST(s.SeniorCitizen AS TINYINT),
               s.Partner, s.Dependents
        FROM stg.telco_clientes AS s
        WHERE s.id_lote = @id_lote
          AND NOT EXISTS (SELECT 1 FROM dw.dim_cliente AS d
                          WHERE d.customer_id = s.customerID);
        SET @n_cliente = @@ROWCOUNT;

        -- 2. fato (por último: referencia as dimensões)
        INSERT INTO dw.fato_retencao (
            sk_cliente, sk_contrato, sk_pagamento, sk_servico, sk_faixa_permanencia,
            churn_flag, mensalidade, total_cobrado, meses_permanencia, id_lote_origem)
        SELECT
            c.sk_cliente, ct.sk_contrato, p.sk_pagamento, sv.sk_servico,
            f.sk_faixa_permanencia,
            CASE WHEN s.Churn = 'Yes' THEN 1 ELSE 0 END,
            TRY_CAST(s.MonthlyCharges AS DECIMAL(10,2)),
            TRY_CAST(NULLIF(LTRIM(RTRIM(s.TotalCharges)), '') AS DECIMAL(10,2)),
            TRY_CAST(s.tenure AS SMALLINT),
            s.id_lote
        FROM stg.telco_clientes AS s
        LEFT JOIN dw.dim_cliente  AS c  ON c.customer_id = s.customerID
        LEFT JOIN dw.dim_contrato AS ct ON ct.contrato   = s.[Contract]
        LEFT JOIN dw.dim_pagamento AS p ON p.fatura_digital  = s.PaperlessBilling
                                       AND p.forma_pagamento = s.PaymentMethod
        LEFT JOIN dw.dim_servico  AS sv ON sv.servico_telefone     = s.PhoneService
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
          AND NOT EXISTS (SELECT 1 FROM dw.fato_retencao AS fr
                          WHERE fr.sk_cliente     = c.sk_cliente
                            AND fr.id_lote_origem = s.id_lote);
        SET @n_fato = @@ROWCOUNT;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;

    -- resumo da carga (o Python vai ler isto para o log na Fase 9)
    SELECT @id_lote    AS id_lote,
           @n_contrato AS dim_contrato,  @n_pagamento AS dim_pagamento,
           @n_faixa    AS dim_faixa,     @n_servico   AS dim_servico,
           @n_cliente  AS dim_cliente,   @n_fato      AS fato_retencao;
END;
GO