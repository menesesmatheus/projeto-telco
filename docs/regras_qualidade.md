# Regras de qualidade dos dados

Dataset: Telco Customer Churn (7.043 linhas, 21 colunas). Última atualização: 03/12/2026.

Princípio: **a Staging preserva o dado como chegou; as regras abaixo são aplicadas na passagem Staging → DW** (ELT). Nenhum registro é descartado sem regra definida.

> A coluna "Onde roda" segue o guia "Python ou SQL?" do planejamento: validar arquivo antes da carga é Python; converter tipos, padronizar e relacionar dentro do banco é SQL.

## 1. Regras de integridade e conteúdo

| ID | Regra | Coluna(s) | Evidência | Onde roda | Tratamento |
|---|---|---|---|---|---|
| R01 | `customerID` é único e sem espaços/variação de caixa | `customerID` | 7.043 distintos em 7.043 linhas; 0 duplicados; 0 IDs alterados por `strip().upper()` (Pandas); 7.043 distintos na Staging (SQL) | Python (validação antes da carga) + SQL (reconciliação) | Nenhum. É a chave natural do cliente |
| R02 | `TotalCharges` vazio ⇔ `tenure = 0` | `TotalCharges`, `tenure` | 11 vazios (texto `' '`, não `NaN`); 11 com `tenure = 0`; 0 casos cruzados | Python (valida a regra) + SQL (aplica o tratamento) | `NULLIF(LTRIM(RTRIM(TotalCharges)), '')` + `TRY_CAST` → `NULL`. Não usar 0: "ainda não existe total" ≠ "pagou zero" |
| R03 | Domínio de `Churn` é `Yes`/`No` | `Churn` | Yes = 1.869; No = 5.174 (Pandas e SQL); 0 valores fora do domínio | SQL | `CASE WHEN Churn = 'Yes' THEN 1 ELSE 0 END` |
| R04 | Colunas categóricas só têm valores esperados | `gender`, `Contract`, `PaymentMethod`, `InternetService`, `PaperlessBilling` | `GROUP BY` em cada coluna: nenhum valor estranho. `gender`: 3.488 / 3.555; `InternetService`: 2.421 / 3.096 / 1.526; `PaperlessBilling`: 2.872 / 4.171 | SQL | Nenhum. **Limitação:** um valor novo e legítimo é inserido pela carga das dimensões; um erro de digitação também. Esta checagem precisa rodar antes da carga |
| R05 | `SeniorCitizen` é categórica (0/1) | `SeniorCitizen` | 5.901 com 0 e 1.142 com 1; 0 valores fora de 0/1. Média = proporção (≈ 16,2%) | SQL | `TRY_CAST(... AS TINYINT)` com `CHECK (idoso IN (0, 1))` em `dim_cliente` |
| R06 | `tenure` é inteiro entre 0 e 72 | `tenure` | 0 valores inválidos; mín. 0, máx. 72 | SQL | `TRY_CAST(... AS SMALLINT)`; `CHECK (meses_permanencia >= 0)` na fato |
| R07 | `MonthlyCharges` é decimal positivo | `MonthlyCharges` | 0 valores inválidos; mín. 18,25, máx. 118,75 | SQL | `TRY_CAST(... AS DECIMAL(10,2))`, `NOT NULL` na fato |

## 2. Regras semânticas (informam a modelagem)

| ID | Regra | Coluna(s) | Evidência | Onde roda | Tratamento |
|---|---|---|---|---|---|
| R08 | `No internet service` e `No phone service` não equivalem a `No` | `MultipleLines`, `OnlineSecurity`, `OnlineBackup`, `DeviceProtection`, `TechSupport`, `StreamingTV`, `StreamingMovies` | `No phone service` (682) ⇔ `PhoneService = No`; `No internet service` (1.526) ⇔ `InternetService = No` (confirmado em `OnlineSecurity` e `StreamingTV`; demais colunas de internet a confirmar) | SQL | Preservadas em `dim_servico`. Para contar recusas, filtrar `= 'No'`, nunca `<> 'Yes'` |
| R09 | `TotalCharges` não é igual a `tenure × MonthlyCharges` | `TotalCharges`, `MonthlyCharges`, `tenure` | Mediana da diferença 0,00; 381 linhas (≈ 5,4%) divergem mais de 10%. Hipótese (sem histórico, não verificável): mudança de plano, descontos | Informativa (não rejeita registros) | Receita em risco usa `MonthlyCharges`; `TotalCharges` não estima receita perdida |

## 3. Regras de carga (pipeline)

| ID | Regra | Evidência | Onde roda | Tratamento |
|---|---|---|---|---|
| R10 | A Staging espelha a origem: tudo `VARCHAR(50)`, sem conversão | 7.043 linhas carregadas; 11 espaços preservados (`TotalCharges = ' '`) | Python (leitura com `dtype=str`, `keep_default_na=False`) | Conversão de tipos fica para o DW |
| R11 | Toda linha da Staging tem lote, data e arquivo de origem | `id_lote NOT NULL`, `data_carga` com `DEFAULT SYSDATETIME()`, `arquivo_origem` | SQL (estrutura) + Python (preenche lote e arquivo) | Reprocessar = descartar o lote (`DESCARTADO`) |
| R12 | Um arquivo com lote `SUCESSO` não é recarregado | Segunda execução recusada com `ArquivoJaCarregado` (exceção própria); `controle_lote` manteve só o lote 1; o orquestrador trata como aviso e segue para o DW | Python (trava antes de abrir o lote) | **Limitação:** compara pelo nome do arquivo; mesmo nome com conteúdo novo passaria. Melhoria futura: hash (SHA-256) |
| R13 | Reconciliação origem × Staging | CSV: 7.043 linhas, 1.869 Yes; Staging: 7.043 linhas, 1.869 Yes | SQL | Repetida em Staging × DW (R17) |

## 4. Regras do Data Warehouse

| ID | Regra | Evidência | Onde roda | Tratamento |
|---|---|---|---|---|
| R14 | Cada dimensão tem uma linha por combinação distinta, sem repetição | `UNIQUE` em cada dimensão; contagens estáveis em duas execuções: `dim_contrato` 3, `dim_pagamento` 8, `dim_faixa_permanencia` 4, `dim_servico` 322, `dim_cliente` 7.043 | SQL | A carga usa `NOT EXISTS` (comportamento) e a `UNIQUE` protege (restrição). A `UNIQUE` nunca inclui a chave substituta |
| R15 | Todo cliente tem exatamente uma faixa de permanência | Consulta de cobertura de `tenure` 0 a 72: nenhum cliente sem faixa ou com mais de uma; distribuição soma 7.043 | SQL | Faixas contíguas e sem sobreposição; a consulta é refeita se os cortes mudarem ou surgir `tenure` acima de 72 |
| R16 | A fato tem uma linha por cliente e por snapshot | `PRIMARY KEY (sk_cliente, sk_data)` desde a Fase 8 (na Fase 7 era `(sk_cliente, id_lote_origem)`); consulta de repetições sem resultados | SQL | A carga usa `LEFT JOIN` (falha alto se faltar chave) e `NOT EXISTS` (reexecutável) |
| R17 | Reconciliação Staging × DW | Fato: 7.043 linhas; 1.869 cancelados; receita total 456.116,60; receita dos cancelados 139.130,85; 11 `total_cobrado` nulos; taxa por clientes 26,54%; taxa por receita 30,50%. Todos iguais ao gabarito do Pandas. `LEFT JOIN` de cada dimensão com a Staging: 0 sem par | SQL | Refeita a cada carga |
| R18 | Ordem de carga e limpeza respeita as `FOREIGN KEY` | Fato referencia as 5 dimensões | SQL / orquestração | Carga: dimensões, depois fato. Limpeza: fato, depois dimensões, com `DELETE` (o `TRUNCATE` é recusado em tabela referenciada) |
| R19 | A carga do DW é atômica: ou entram as seis tabelas, ou nenhuma | Falha forçada na fato (restrição impossível): as cinco tabelas voltaram a 0 linhas. Segunda execução da procedure: 0 linhas em todas | SQL (`dw.sp_carregar_dw`, `TRY/CATCH`, `ROLLBACK`, `THROW;`) | A numeração do `IDENTITY` não retrocede após `ROLLBACK`; lacunas nas chaves são esperadas e inofensivas |
| R20 | O DW reproduz o gabarito independente do Pandas | Linhas 7.043; cancelados 1.869; receita total 456.116,60; receita dos cancelados 139.130,85; `total_cobrado` nulos 11. Todas `OK` | Python (`reconciliar`) | Comparação com `round(float(...), 2)` (SQL devolve `Decimal`, Pandas devolve `float`). Divergência encerra o pipeline com código 2. Desde a Fase 8, cada lote é reconciliado com o seu próprio arquivo |
| R21 | Falhas não são engolidas e o pipeline informa o resultado à automação | Códigos de saída: 0 sucesso, 1 erro de execução, 2 divergência. Teste com `DB_NAME` inexistente: mensagem de erro e código 1 | Python (`executar_pipeline`) | `ArquivoJaCarregado` é aviso (o DW é idempotente); qualquer outra exceção é falha |
| R22 | Cada cliente tem exatamente uma versão atual em `dim_cliente` | Índice único filtrado (`versao_atual = 1`); consulta de violações = 0 | SQL (estrutura) + Python (`verificar_estrutura`) | SCD2 fecha a versão anterior antes de abrir a nova |
| R23 | Vigências sem buraco nem sobreposição, e a fato aponta para a versão vigente na data | `LEAD(data_inicio)` igual a `data_fim` para todas as versões; nenhuma linha da fato fora da vigência | Python (consulta) | Vigência `[data_inicio, data_fim)`; versão atual com `data_fim = 9999-12-31` |
| R24 | Um lote só é carregado uma vez e em ordem cronológica | Índice único filtrado em `dw.controle_carga`; erros 50002 (já carregado) e 50003 (fora de ordem); reexecução recusada e sem efeito na fato | SQL (procedure) + Python (`verificar_reexecucao`) | A falha é registrada pelo Python, porque o `ROLLBACK` desfaz o registro feito dentro da transação |
| R25 | Os contadores de carga batem com a diferença entre os arquivos | Para cada lote: clientes novos, clientes com SCD1, versões SCD2 e linhas da fato iguais ao obtido comparando snapshot contra snapshot | Python (`verificar_contadores`) | Verificação independente da procedure; divergência encerra com código 2 |
| R26 | Dados simulados são identificáveis | `simulado = 1` nos controles; arquivos `telco_snapshot_sim_*`; IDs `SIM-*` só em versões criadas por lote simulado | SQL + Python | Resultados sobre lotes simulados demonstram a técnica e não representam clientes reais |
| R27 | Tipo de SCD por atributo | `genero`: Tipo 1; `idoso`, `parceiro`, `dependentes`: Tipo 2 | SQL (procedure) | Tipo 1 sobrescreve todas as versões do cliente; Tipo 2 fecha a versão atual e abre outra |
| R28 | Cada execução do pipeline fica registrada (início, fim, status, código de saída, etapa que falhou e contagens) | Linha em `dw.controle_execucao` e linhas no log com o mesmo `run_id`; lotes ligados por `id_execucao` | Python + SQL | Se o registro falhar, o resultado real da execução é preservado (log e código de saída) |
| R29 | Só uma execução por vez | Bloqueio de sessão (`sp_getapplock`); segunda execução sai com código 3 sem registro e sem tocar nos dados; bloqueio liberado ao final e ao morrer o processo | Python + SQL | Teste automatizado da trava (obtida, ocupada, liberada mesmo com falha) |
| R30 | Falha crítica interrompe o fluxo na etapa em que ocorreu | Etapas seguintes não rodam (testado para Staging e DW); `etapa_falha` registrada | Python | Ctrl+C registra `INTERRUPCAO` |
| R31 | Código de saída informa o resultado à automação | 0 sucesso, 1 erro, 2 divergência, 3 já em execução; argumentos inválidos saem com 1 | Python | Contrato com o Task Scheduler (`LastTaskResult`) |
| R32 | A Staging só aceita lote com data de referência posterior à do último lote com sucesso | Erro `DataReferenciaInvalida` antes de abrir o lote | Python | Evita lote que o DW recusaria para sempre; `--forcar` não contorna esta regra |
| R33 | Simulação reprodutível e com invariantes | Mesma semente gera os mesmos arquivos; contadores do manifesto iguais à diferença entre arquivos; R02 vale em cada snapshot; `tenure` até 72; IDs `SIM-` únicos; churn nunca revertido | Python (`pytest`) | Quais clientes são sorteados pode variar com a versão do NumPy; as contagens não |

## 5. Regras da camada analítica (Fase 10)

Consultas em `sql/analytics/`; decisões e justificativas em `docs/decisoes.md`, seção 12. Nesta seção, "conferido" significa comparado com as tabelas de referência do roteiro; "referência" indica o valor esperado, ainda a conferir na execução (ver pendências).

| ID | Regra | Evidência | Onde roda | Tratamento |
|---|---|---|---|---|
| R34 | As consultas analíticas leem das views base, e não das tabelas do DW: `vw_base_retencao_real` (último snapshot real) e `vw_base_retencao_total` (todos os lotes com sucesso) | Bloco A conferido: a view real devolve a base real (7.043 clientes, 1.869 cancelados). Filtro da view real: carga `SUCESSO`, `simulado = 0` e maior `data_referencia` real | SQL | O filtro do snapshot fica em um só lugar, o primeiro suspeito quando os números não batem. **Exceção:** o histórico por versão (Bloco D2) lê `dw.dim_cliente`, porque a granularidade é a versão |
| R35 | Receita em risco = `mensalidade × churn_flag`. Taxa por clientes = `SUM(cancelado) / COUNT(customer_id)`. Taxa por receita = `SUM(receita_em_risco) / SUM(mensalidade)` | Referência: 26,54% por clientes; 139.130,85 / 456.116,60 = 30,50% por receita (igual a R17) | SQL | `NULLIF` no denominador. `TotalCharges` não entra (R09). São percentuais sobre a base na foto, não taxa mensal nem anual |
| R36 | Categoria sem clientes não some do corte | Consulta do Bloco A parte de uma grade de categorias (dimensões; idoso por lista fixa) e usa `LEFT JOIN` na base | SQL | `COUNT(coluna)` e não `COUNT(*)`; `COALESCE` nas somas; taxa `NULL` e classificação "Sem clientes" |
| R37 | Cada corte fecha com os totais da base: 7.043 clientes, 1.869 cancelados e 139.130,85 de receita em risco | Bloco A: cortes (contrato, pagamento, faixa, internet e idoso) conferidos com as tabelas de referência. A consulta permanente de prova (Bloco F) ainda não foi escrita | SQL | É o único lugar com números fixos no código, porque eles são o gabarito |
| R38 | Limites de classificação, relevância e Pareto são parâmetros declarados em CTE; médias e totais vêm de consulta | Fatores 1,5 e 0,8 (Bloco A); 1,0, 0,7 e piso de 5% (Bloco B); 80% (Bloco C) | SQL | Mudar um limite é mudar uma linha. O efeito de cada escolha está em `decisoes.md` (12.4 a 12.6), com a sensibilidade do Bloco B |
| R39 | Comparações, classificações e variações usam valores brutos; o arredondamento só ocorre no `SELECT` final | Referência: variação de +1,39 pp entre os snapshots 1 e 2 (arredondar antes daria 1,38) | SQL | `CAST ... DECIMAL` apenas na saída |
| R40 | Ranking e acumulado são determinísticos | `RANK` preserva empates; acumulado com `ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW` e desempate completo no `ORDER BY` (`contrato`, `servico_internet`) | SQL | `ROWS` e não o padrão `RANGE`, que dá o mesmo acumulado a linhas empatadas |
| R41 | O Pareto inclui o segmento que cruza o limite | Indicador: acumulado anterior (`acumulado − participação`) menor que o limite. Referência: 2 segmentos explicam 85,42% da receita em risco; participações somam 100% e o último acumulado é 100,00 | SQL | Comparar o acumulado da própria linha deixaria de fora o segmento que cruza os 80% |
| R42 | A variação entre snapshots não inventa o ponto de partida, e só o primeiro snapshot é real | `LAG` sem valor padrão: `NULL` na primeira linha. Referência: 26,54% (real), 27,92% e 29,08% (simulados); +1,39 e +1,16 pp | SQL | Coluna `simulado` no resultado. A alta vem dos parâmetros da simulação e não é um achado (estende R26). Os clientes novos aumentam o denominador (7.043, 7.123, 7.183) |
| R43 | O histórico SCD2 é verificável por `LAG` e `LEAD` | Referência: `LAG` de parceiro, dependentes e idoso não nulo em 285 linhas, uma por versão fechada; `LAG` de gênero (Tipo 1) sempre igual ao valor atual; `LEAD(data_inicio)` igual a `data_fim` em todas as versões | SQL (Bloco D3) | Prova em consulta única em `sql/analytics/07_lag_lead.sql`; complementa `verificar_estrutura` (R22 e R23) |

## 6. Armadilhas do `NULL` e do SQL analítico

- `COUNT(*)` conta linhas (7.043); `COUNT(total_cobrado)` ignora os `NULL` (7.032).
- Filtrar nulos exige `IS NULL`; `= NULL` nunca é verdadeiro.
- Médias e somas de `total_cobrado` ignoram os 11 clientes com `tenure = 0`.
- Com `LEFT JOIN`, `COUNT(*)` conta 1 para a categoria sem clientes (a linha da grade); usar `COUNT(coluna_da_tabela_da_direita)`.
- Uma taxa com denominador zero é `NULL` (por causa do `NULLIF`); num `CASE`, o `NULL` cai no `ELSE`. Tratar "sem clientes" antes das faixas de classificação.
- O alias criado em um `SELECT` não é visível no mesmo `SELECT`; janela sobre o resultado de outra janela exige uma CTE seguinte.
- Filtrar pelo resultado de uma função de janela só funciona fora da CTE que a calcula (a janela é avaliada depois do `WHERE`).
- `OVER (ORDER BY ...)` sem moldura usa `RANGE`; para acumular linha a linha, escrever `ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW`.
- Em `ORDER BY a, b DESC`, o `DESC` vale só para `b`.
- `LAG` sem valor padrão devolve `NULL` na primeira linha da partição; um padrão de 0 inventaria uma variação.

## 7. Pendências

- [ ] Confirmar o padrão "No internet service" nas 6 colunas de internet (R08).
- [ ] Revisar a quarta checagem de `validar_preparo`: ela compara contagens (11 e 11); a regra R02 exige comparar linha a linha.
- [ ] Implementar a validação de domínio (R04) em `src/validation/` para rodar antes da carga.
- [ ] Escrever a consulta permanente de validação por corte (Bloco F, R37).
- [ ] Conferir a execução dos Blocos B, C e D contra os valores de referência (R38 a R43).
