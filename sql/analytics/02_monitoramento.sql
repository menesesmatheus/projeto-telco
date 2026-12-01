-- Monitoramento do pipeline (Fase 9). Rode no SSMS para responder "o que aconteceu?".
USE Projeto_Telco;
GO

-- 1. Últimas execuções
SELECT TOP 20
       id_execucao, run_id, modo, forcar, data_inicio,
       DATEDIFF(SECOND, data_inicio, data_fim) AS segundos,
       status, codigo_saida, etapa_falha,
       lotes_staging, lotes_dw, linhas_fato, verificacoes_falhas, mensagem_erro
FROM dw.controle_execucao
ORDER BY id_execucao DESC;

-- 2. Execuções que não terminaram (processo morto de forma brusca ou ainda rodando)
SELECT id_execucao, run_id, data_inicio, usuario, maquina
FROM dw.controle_execucao
WHERE status = 'EM_ANDAMENTO'
ORDER BY data_inicio;

-- 3. O que cada execução carregou
SELECT e.id_execucao, e.status AS status_execucao, c.id_lote, c.tipo_carga, c.simulado,
       c.status AS status_carga, c.clientes_novos, c.clientes_scd1, c.versoes_scd2, c.linhas_fato
FROM dw.controle_execucao AS e
JOIN dw.controle_carga AS c ON c.id_execucao = e.id_execucao
ORDER BY e.id_execucao DESC, c.data_referencia;

-- 4. Lotes da Staging que ainda não foram carregados no DW (deve estar vazio quando o pipeline está em dia)
SELECT l.id_lote, l.arquivo_origem, l.data_referencia, l.simulado
FROM stg.controle_lote AS l
WHERE l.status = 'SUCESSO'
  AND NOT EXISTS (SELECT 1 FROM dw.controle_carga AS c
                  WHERE c.id_lote = l.id_lote AND c.status = 'SUCESSO');

-- 5. Falhas de carga do DW (com a mensagem do erro)
SELECT id_carga, id_lote, data_referencia, data_fim, mensagem_erro, id_execucao
FROM dw.controle_carga
WHERE status = 'FALHA'
ORDER BY id_carga DESC;

-- 6. Duração média das execuções bem-sucedidas, por modo
SELECT modo, COUNT(*) AS execucoes,
       AVG(DATEDIFF(SECOND, data_inicio, data_fim)) AS segundos_medios
FROM dw.controle_execucao
WHERE status = 'SUCESSO'
GROUP BY modo;
GO
