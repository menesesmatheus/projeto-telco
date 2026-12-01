-- Fase 9: histórico de execuções do pipeline (uma linha por execução).
-- Liga cada execução aos lotes da Staging e às cargas do DW que ela produziu.
-- Os vínculos (id_execucao) são "soft": sem FOREIGN KEY, para não travar a manutenção
-- das tabelas de controle (ex.: limpar o DW na migração).
USE Projeto_Telco;
GO

IF OBJECT_ID('dw.controle_execucao', 'U') IS NULL
CREATE TABLE dw.controle_execucao (
    id_execucao          INT IDENTITY(1,1) PRIMARY KEY,
    run_id               CHAR(8)       NOT NULL,   -- o mesmo id que aparece em cada linha do log
    modo                 VARCHAR(12)   NOT NULL,   -- REAL | SIMULACAO
    forcar               BIT           NOT NULL,
    data_inicio          DATETIME2     NOT NULL CONSTRAINT df_controle_execucao_inicio DEFAULT SYSDATETIME(),
    data_fim             DATETIME2     NULL,
    status               VARCHAR(14)   NOT NULL CONSTRAINT df_controle_execucao_status DEFAULT 'EM_ANDAMENTO',
    codigo_saida         INT           NULL,
    etapa_falha          VARCHAR(20)   NULL,       -- STAGING | SIMULACAO | DW | VERIFICACAO | INTERRUPCAO
    mensagem_erro        VARCHAR(500)  NULL,
    lotes_staging        INT           NULL,       -- lotes criados na Staging nesta execução
    lotes_dw             INT           NULL,       -- lotes carregados no DW nesta execução
    linhas_fato          INT           NULL,
    verificacoes_total   INT           NULL,
    verificacoes_falhas  INT           NULL,
    usuario              VARCHAR(128)  NOT NULL CONSTRAINT df_controle_execucao_usuario DEFAULT SUSER_SNAME(),
    maquina              VARCHAR(128)  NOT NULL CONSTRAINT df_controle_execucao_maquina DEFAULT HOST_NAME(),
    arquivo_log          VARCHAR(260)  NULL,
    CONSTRAINT uq_controle_execucao_run_id UNIQUE (run_id),
    CONSTRAINT ck_controle_execucao_modo   CHECK (modo IN ('REAL', 'SIMULACAO')),
    CONSTRAINT ck_controle_execucao_status CHECK (status IN ('EM_ANDAMENTO', 'SUCESSO', 'FALHA', 'DIVERGENCIA'))
);
GO

IF COL_LENGTH('stg.controle_lote', 'id_execucao') IS NULL
    ALTER TABLE stg.controle_lote ADD id_execucao INT NULL;

IF COL_LENGTH('dw.controle_carga', 'id_execucao') IS NULL
    ALTER TABLE dw.controle_carga ADD id_execucao INT NULL;
GO

SELECT 'dw.controle_execucao' AS tabela, COUNT(*) AS linhas FROM dw.controle_execucao;
GO
