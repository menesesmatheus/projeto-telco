-- dim_cliente com histórico (SCD).
--   SCD Tipo 1 (sobrescreve, sem histórico): genero  -> mudança é correção de cadastro
--   SCD Tipo 2 (nova versão, com histórico): idoso, parceiro, dependentes -> mudança real
-- Vigência: [data_inicio, data_fim). A versão atual tem data_fim = 9999-12-31.
USE Projeto_Telco;
GO

CREATE TABLE dw.dim_cliente (
    sk_cliente      INT IDENTITY(1,1) PRIMARY KEY,
    customer_id     VARCHAR(20) NOT NULL,
    genero          VARCHAR(10) NOT NULL,   -- SCD Tipo 1
    idoso           TINYINT     NOT NULL,   -- SCD Tipo 2
    parceiro        VARCHAR(3)  NOT NULL,   -- SCD Tipo 2
    dependentes     VARCHAR(3)  NOT NULL,   -- SCD Tipo 2
    data_inicio     DATE        NOT NULL,
    data_fim        DATE        NOT NULL CONSTRAINT df_dim_cliente_data_fim DEFAULT '9999-12-31',
    versao_atual    BIT         NOT NULL CONSTRAINT df_dim_cliente_versao_atual DEFAULT 1,
    id_lote_origem  INT         NOT NULL,   -- lote que criou esta versão (rastreia simulação)
    CONSTRAINT uq_dim_cliente_customer_inicio UNIQUE (customer_id, data_inicio),
    CONSTRAINT ck_dim_cliente_idoso    CHECK (idoso IN (0, 1)),
    CONSTRAINT ck_dim_cliente_vigencia CHECK (data_fim > data_inicio),
    CONSTRAINT ck_dim_cliente_atual    CHECK (
        (versao_atual = 1 AND data_fim = '9999-12-31') OR
        (versao_atual = 0 AND data_fim <  '9999-12-31'))
);
GO

-- Uma única versão atual por cliente (substitui a antiga UNIQUE em customer_id).
CREATE UNIQUE INDEX ux_dim_cliente_atual
    ON dw.dim_cliente (customer_id)
    WHERE versao_atual = 1;
GO
