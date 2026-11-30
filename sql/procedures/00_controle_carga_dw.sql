-- Controle das cargas do DW: uma linha por tentativa de carga de um lote.
-- Só pode haver UM registro SUCESSO por lote (índice único filtrado): é o que
-- impede carregar o mesmo lote duas vezes.
USE Projeto_Telco;
GO

CREATE TABLE dw.controle_carga (
    id_carga         INT IDENTITY(1,1) PRIMARY KEY,
    id_lote          INT          NOT NULL,
    tipo_carga       VARCHAR(12)  NOT NULL,
    data_referencia  DATE         NOT NULL,
    simulado         BIT          NOT NULL,
    data_inicio      DATETIME2    NOT NULL CONSTRAINT df_controle_carga_inicio DEFAULT SYSDATETIME(),
    data_fim         DATETIME2    NULL,
    status           VARCHAR(12)  NOT NULL,
    clientes_novos   INT          NULL,
    clientes_scd1    INT          NULL,
    versoes_scd2     INT          NULL,
    linhas_fato      INT          NULL,
    mensagem_erro    VARCHAR(500) NULL,
    CONSTRAINT ck_controle_carga_tipo   CHECK (tipo_carga IN ('FULL', 'INCREMENTAL')),
    CONSTRAINT ck_controle_carga_status CHECK (status IN ('SUCESSO', 'FALHA'))
);
GO

CREATE UNIQUE INDEX ux_controle_carga_sucesso
    ON dw.controle_carga (id_lote)
    WHERE status = 'SUCESSO';
GO
