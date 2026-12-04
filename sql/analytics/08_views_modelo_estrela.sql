/*
Fase 10, Bloco E: views do modelo estrela (schema analytics)

O Power BI lê SOMENTE o schema analytics, nunca o dw. Estas views entregam o modelo
estrela (uma fato e as dimensões) para as medidas DAX; o contrato com o dashboard fica
estável mesmo que a estrutura interna do dw mude.

Decisões:
- vw_fato_retencao: apenas o snapshot REAL mais recente (mesmo filtro de vw_base_retencao_real:
  carga SUCESSO, simulado = 0, maior data_referencia real). Sem filtro nenhum, as páginas
  principais já saem corretas: cada cliente aparece uma vez e não há dado simulado misturado.
  A história (com simulação identificada) vem de analytics.vw_churn_por_snapshot.
- vw_dim_cliente: só as versões que a fato real referencia. Fica de fora qualquer cliente SIM-
  e qualquer versão criada por lote simulado.
- Demais dimensões: cópias completas, com os mesmos nomes de coluna e de chave do dw.
- Sem ORDER BY e sem SELECT *. Reexecutável (CREATE OR ALTER).
- Ordem de criação: a fato primeiro (vw_dim_cliente depende dela).

Relacionamentos no Power BI (um-para-muitos, dimensão -> fato, filtro em uma direção):
  vw_dim_cliente.sk_cliente                    -> vw_fato_retencao.sk_cliente
  vw_dim_contrato.sk_contrato                  -> vw_fato_retencao.sk_contrato
  vw_dim_pagamento.sk_pagamento                -> vw_fato_retencao.sk_pagamento
  vw_dim_servico.sk_servico                    -> vw_fato_retencao.sk_servico
  vw_dim_faixa_permanencia.sk_faixa_permanencia-> vw_fato_retencao.sk_faixa_permanencia
  vw_dim_data.sk_data                          -> vw_fato_retencao.sk_data
  Em vw_dim_faixa_permanencia, ordenar a coluna rotulo pela coluna ordem.

Medidas (DAX) sugeridas, para reconciliar com o SQL:
  clientes = COUNTROWS(vw_fato_retencao); cancelados = SUM(churn_flag);
  taxa por clientes = cancelados / clientes;
  taxa por receita = SUM(receita_em_risco) / SUM(mensalidade).
  Taxas não são colunas: recalculá-las em cada filtro é o motivo de importar a fato.
*/

USE Projeto_Telco;
GO

-- ============================================================
-- Fato: um cliente (versão vigente) no snapshot real
-- ============================================================
CREATE OR ALTER VIEW analytics.vw_fato_retencao AS
SELECT
    f.sk_cliente,
    f.sk_contrato,
    f.sk_pagamento,
    f.sk_servico,
    f.sk_faixa_permanencia,
    f.sk_data,
    f.churn_flag,
    f.mensalidade,
    f.mensalidade * f.churn_flag AS receita_em_risco,
    f.total_cobrado,
    f.meses_permanencia,
    f.id_lote_origem
FROM dw.fato_retencao AS f
JOIN dw.controle_carga AS cc
       ON cc.id_lote = f.id_lote_origem
WHERE cc.status = 'SUCESSO'
  AND cc.simulado = 0
  AND cc.data_referencia = (SELECT MAX(data_referencia)
                            FROM dw.controle_carga
                            WHERE status = 'SUCESSO' AND simulado = 0);
GO

-- ============================================================
-- Dimensão cliente: só as versões usadas pela fato real
-- ============================================================
CREATE OR ALTER VIEW analytics.vw_dim_cliente AS
SELECT
    c.sk_cliente,
    c.customer_id,
    c.genero,
    c.idoso,
    CASE WHEN c.idoso = 1 THEN 'Idoso' ELSE 'Não Idoso' END AS idoso_rotulo,
    c.parceiro,
    c.dependentes,
    c.data_inicio,
    c.data_fim,
    c.versao_atual
FROM dw.dim_cliente AS c
WHERE EXISTS (SELECT 1
              FROM analytics.vw_fato_retencao AS f
              WHERE f.sk_cliente = c.sk_cliente);
GO

-- ============================================================
-- Demais dimensões (cópias completas)
-- ============================================================
CREATE OR ALTER VIEW analytics.vw_dim_contrato AS
SELECT
    sk_contrato,
    contrato
FROM dw.dim_contrato;
GO

CREATE OR ALTER VIEW analytics.vw_dim_pagamento AS
SELECT
    sk_pagamento,
    fatura_digital,
    forma_pagamento
FROM dw.dim_pagamento;
GO

CREATE OR ALTER VIEW analytics.vw_dim_servico AS
SELECT
    sk_servico,
    servico_telefone,
    multiplas_linhas,
    servico_internet,
    seguranca_online,
    backup_online,
    protecao_dispositivo,
    suporte_tecnico,
    streaming_tv,
    streaming_filmes
FROM dw.dim_servico;
GO

CREATE OR ALTER VIEW analytics.vw_dim_faixa_permanencia AS
SELECT
    sk_faixa_permanencia,
    rotulo,
    meses_min,
    meses_max,
    ordem
FROM dw.dim_faixa_permanencia;
GO

CREATE OR ALTER VIEW analytics.vw_dim_data AS
SELECT
    sk_data,
    [data],
    ano,
    mes,
    nome_mes,
    trimestre,
    ano_mes,
    ultimo_dia_mes
FROM dw.dim_data;
GO
