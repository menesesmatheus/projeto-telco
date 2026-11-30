-- Fase 8: migração do DW por reconstrução.
-- A fato e dim_cliente mudam de estrutura (versionamento, chave da data). Como o DW é
-- derivado da Staging (ELT), a migração mais segura é descartar essas duas tabelas e
-- recarregar a partir dos lotes da Staging, que permanecem intactos.
-- As dimensões contrato, pagamento, faixa e serviço NÃO mudam e são mantidas.
-- Pode ser reexecutado (IF EXISTS).
USE Projeto_Telco;
GO

DROP TABLE IF EXISTS dw.fato_retencao;      -- primeiro: referencia as dimensões
DROP TABLE IF EXISTS dw.dim_cliente;
DROP TABLE IF EXISTS dw.controle_carga;
GO
