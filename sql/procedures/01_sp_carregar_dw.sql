-- Carga de UM lote da Staging para o DW (substitui a versão da Fase 7).
--  - Full Load: primeira carga bem-sucedida do DW. Incremental Load: as seguintes.
--  - Dimensões simples: insere só combinações novas (NOT EXISTS).
--  - dim_cliente: SCD Tipo 1 em genero; SCD Tipo 2 em idoso, parceiro e dependentes.
--  - Fato: uma linha por cliente (versão vigente na data) por snapshot.
--  - Tudo em UMA transação; o registro de sucesso entra na mesma transação.
-- Índices filtrados exigem QUOTED_IDENTIFIER ON ao criar a procedure.
SET QUOTED_IDENTIFIER ON;
GO
USE Projeto_Telco;
GO

CREATE OR ALTER PROCEDURE dw.sp_carregar_dw
    @id_lote INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @data_ref DATE, @simulado BIT, @tipo VARCHAR(12), @sk_data INT,
            @inicio DATETIME2 = SYSDATETIME(),
            @n_contrato INT, @n_pagamento INT, @n_faixa INT, @n_servico INT,
            @n_scd1 INT, @n_scd2 INT, @n_inseridos INT, @n_novos INT, @n_fato INT;

    DECLARE @alterados TABLE (customer_id VARCHAR(20));

    -- Validações (nada foi escrito ainda, então ficam fora da transação)
    SELECT @data_ref = data_referencia, @simulado = simulado
    FROM stg.controle_lote
    WHERE id_lote = @id_lote AND status = 'SUCESSO';

    IF @data_ref IS NULL
        THROW 50001, N'Lote inexistente, sem status SUCESSO ou sem data_referencia.', 1;

    IF EXISTS (SELECT 1 FROM dw.controle_carga WHERE id_lote = @id_lote AND status = 'SUCESSO')
        THROW 50002, N'Lote já carregado no DW.', 1;

    IF EXISTS (SELECT 1 FROM dw.controle_carga WHERE status = 'SUCESSO' AND data_referencia >= @data_ref)
        THROW 50003, N'Lote fora de ordem cronológica: já existe carga com data de referência igual ou posterior.', 1;

    SET @sk_data = CAST(CONVERT(CHAR(8), @data_ref, 112) AS INT);
    IF NOT EXISTS (SELECT 1 FROM dw.dim_data WHERE sk_data = @sk_data)
        THROW 50004, N'Data de referência fora do calendário de dim_data.', 1;

    SET @tipo = CASE WHEN EXISTS (SELECT 1 FROM dw.controle_carga WHERE status = 'SUCESSO')
                     THEN 'INCREMENTAL' ELSE 'FULL' END;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- 1. Dimensões simples (sem histórico)
        INSERT INTO dw.dim_contrato (contrato)
        SELECT DISTINCT s.[Contract]
        FROM stg.telco_clientes AS s
        WHERE s.id_lote = @id_lote
          AND NOT EXISTS (SELECT 1 FROM dw.dim_contrato AS d WHERE d.contrato = s.[Contract]);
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
                     ('49 a 72 meses', 49, 72, 4)) AS v(rotulo, meses_min, meses_max, ordem)
        WHERE NOT EXISTS (SELECT 1 FROM dw.dim_faixa_permanencia AS d WHERE d.rotulo = v.rotulo);
        SET @n_faixa = @@ROWCOUNT;

        INSERT INTO dw.dim_servico (
            servico_telefone, multiplas_linhas, servico_internet, seguranca_online,
            backup_online, protecao_dispositivo, suporte_tecnico, streaming_tv, streaming_filmes)
        SELECT DISTINCT
            s.PhoneService, s.MultipleLines, s.InternetService, s.OnlineSecurity,
            s.OnlineBackup, s.DeviceProtection, s.TechSupport, s.StreamingTV, s.StreamingMovies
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

        -- 2. dim_cliente: SCD Tipo 1 (genero): sobrescreve em TODAS as versões do cliente
        UPDATE d
        SET d.genero = s.gender
        OUTPUT inserted.customer_id INTO @alterados (customer_id)
        FROM dw.dim_cliente AS d
        JOIN stg.telco_clientes AS s ON s.customerID = d.customer_id AND s.id_lote = @id_lote
        WHERE d.genero <> s.gender;

        SELECT @n_scd1 = COUNT(DISTINCT customer_id) FROM @alterados;

        -- 3. dim_cliente: SCD Tipo 2: fecha a versão atual de quem mudou idoso/parceiro/dependentes
        UPDATE d
        SET d.data_fim = @data_ref, d.versao_atual = 0
        FROM dw.dim_cliente AS d
        JOIN stg.telco_clientes AS s ON s.customerID = d.customer_id AND s.id_lote = @id_lote
        WHERE d.versao_atual = 1
          AND (d.idoso       <> TRY_CAST(s.SeniorCitizen AS TINYINT)
            OR d.parceiro    <> s.Partner
            OR d.dependentes <> s.Dependents);
        SET @n_scd2 = @@ROWCOUNT;

        -- 4. Abre versão para quem não tem versão atual: clientes novos E clientes que acabaram de mudar
        INSERT INTO dw.dim_cliente (customer_id, genero, idoso, parceiro, dependentes, data_inicio, id_lote_origem)
        SELECT s.customerID, s.gender, TRY_CAST(s.SeniorCitizen AS TINYINT),
               s.Partner, s.Dependents, @data_ref, @id_lote
        FROM stg.telco_clientes AS s
        WHERE s.id_lote = @id_lote
          AND NOT EXISTS (SELECT 1 FROM dw.dim_cliente AS d
                          WHERE d.customer_id = s.customerID AND d.versao_atual = 1);
        SET @n_inseridos = @@ROWCOUNT;
        SET @n_novos = @n_inseridos - @n_scd2;

        -- 5. Fato: o cliente entra com a versão vigente NA DATA do snapshot
        INSERT INTO dw.fato_retencao (
            sk_cliente, sk_contrato, sk_pagamento, sk_servico, sk_faixa_permanencia, sk_data,
            churn_flag, mensalidade, total_cobrado, meses_permanencia, id_lote_origem)
        SELECT
            c.sk_cliente, ct.sk_contrato, p.sk_pagamento, sv.sk_servico, f.sk_faixa_permanencia, @sk_data,
            CASE WHEN s.Churn = 'Yes' THEN 1 ELSE 0 END,
            TRY_CAST(s.MonthlyCharges AS DECIMAL(10,2)),
            TRY_CAST(NULLIF(LTRIM(RTRIM(s.TotalCharges)), '') AS DECIMAL(10,2)),
            TRY_CAST(s.tenure AS SMALLINT),
            s.id_lote
        FROM stg.telco_clientes AS s
        LEFT JOIN dw.dim_cliente AS c
               ON c.customer_id = s.customerID
              AND @data_ref >= c.data_inicio AND @data_ref < c.data_fim
        LEFT JOIN dw.dim_contrato AS ct ON ct.contrato = s.[Contract]
        LEFT JOIN dw.dim_pagamento AS p
               ON p.fatura_digital = s.PaperlessBilling AND p.forma_pagamento = s.PaymentMethod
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
          AND NOT EXISTS (SELECT 1 FROM dw.fato_retencao AS fr
                          WHERE fr.sk_cliente = c.sk_cliente AND fr.sk_data = @sk_data);
        SET @n_fato = @@ROWCOUNT;

        -- 6. Registro de sucesso, na mesma transação da carga
        INSERT INTO dw.controle_carga (
            id_lote, tipo_carga, data_referencia, simulado, data_inicio, data_fim, status,
            clientes_novos, clientes_scd1, versoes_scd2, linhas_fato)
        VALUES (@id_lote, @tipo, @data_ref, @simulado, @inicio, SYSDATETIME(), 'SUCESSO',
                @n_novos, @n_scd1, @n_scd2, @n_fato);

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;

    SELECT @id_lote AS id_lote, @tipo AS tipo_carga, @data_ref AS data_referencia, @simulado AS simulado,
           @n_contrato AS dim_contrato, @n_pagamento AS dim_pagamento,
           @n_faixa AS dim_faixa, @n_servico AS dim_servico,
           @n_novos AS clientes_novos, @n_scd1 AS clientes_scd1,
           @n_scd2 AS versoes_scd2, @n_fato AS linhas_fato;
END;
GO
