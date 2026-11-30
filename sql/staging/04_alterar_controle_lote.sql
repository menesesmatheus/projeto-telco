-- Fase 8: o lote passa a registrar a data de referência do snapshot e se ele é simulado.
-- O dataset real não traz data: a data do lote real é ATRIBUÍDA pelo projeto (31/01/2026).
USE Projeto_Telco;
GO

IF COL_LENGTH('stg.controle_lote', 'data_referencia') IS NULL
    ALTER TABLE stg.controle_lote ADD data_referencia DATE NULL;

IF COL_LENGTH('stg.controle_lote', 'simulado') IS NULL
    ALTER TABLE stg.controle_lote
        ADD simulado BIT NOT NULL CONSTRAINT df_controle_lote_simulado DEFAULT 0;
GO

-- Lotes existentes são reais (simulado = 0) e ficam com a data atribuída.
UPDATE stg.controle_lote
SET data_referencia = '2026-01-31'
WHERE simulado = 0 AND data_referencia IS NULL;
GO

SELECT id_lote, arquivo_origem, data_referencia, simulado, status FROM stg.controle_lote;
GO
