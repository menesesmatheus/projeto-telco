-- fato_retencao v2 (Fase 8): grão = um cliente (versão vigente) em um snapshot (data).
-- Mudanças em relação à v1: nova chave sk_data e nova chave primária (sk_cliente, sk_data).
USE Projeto_Telco;
GO

CREATE TABLE dw.fato_retencao (
    -- chaves das dimensões
    sk_cliente            INT NOT NULL,   -- versão do cliente vigente na data do snapshot
    sk_contrato           INT NOT NULL,
    sk_pagamento          INT NOT NULL,
    sk_servico            INT NOT NULL,
    sk_faixa_permanencia  INT NOT NULL,
    sk_data               INT NOT NULL,

    -- medidas
    churn_flag            TINYINT       NOT NULL,
    mensalidade           DECIMAL(10,2) NOT NULL,
    total_cobrado         DECIMAL(10,2) NULL,
    meses_permanencia     SMALLINT      NOT NULL,

    -- rastreabilidade
    id_lote_origem        INT       NOT NULL,
    data_carga            DATETIME2 NOT NULL DEFAULT SYSDATETIME(),

    CONSTRAINT pk_fato_retencao PRIMARY KEY (sk_cliente, sk_data),

    CONSTRAINT fk_fato_retencao_cliente   FOREIGN KEY (sk_cliente)  REFERENCES dw.dim_cliente (sk_cliente),
    CONSTRAINT fk_fato_retencao_contrato  FOREIGN KEY (sk_contrato) REFERENCES dw.dim_contrato (sk_contrato),
    CONSTRAINT fk_fato_retencao_pagamento FOREIGN KEY (sk_pagamento) REFERENCES dw.dim_pagamento (sk_pagamento),
    CONSTRAINT fk_fato_retencao_servico   FOREIGN KEY (sk_servico)  REFERENCES dw.dim_servico (sk_servico),
    CONSTRAINT fk_fato_retencao_faixa     FOREIGN KEY (sk_faixa_permanencia)
        REFERENCES dw.dim_faixa_permanencia (sk_faixa_permanencia),
    CONSTRAINT fk_fato_retencao_data      FOREIGN KEY (sk_data)     REFERENCES dw.dim_data (sk_data),

    CONSTRAINT ck_fato_retencao_churn CHECK (churn_flag IN (0, 1)),
    CONSTRAINT ck_fato_retencao_meses CHECK (meses_permanencia >= 0)
);
GO
