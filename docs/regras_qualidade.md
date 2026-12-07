# Regras de qualidade dos dados

Dataset: Telco Customer Churn (7.043 linhas, 21 colunas). Última atualização: 06/12/2026.

Princípio: **a Staging preserva o dado como chegou; as regras abaixo são aplicadas na passagem Staging → DW** (ELT). Nenhum registro é descartado sem regra definida.

> A coluna "Onde roda" segue o guia "Python ou SQL?" do planejamento: validar arquivo antes da carga é Python; converter tipos, padronizar e relacionar dentro do banco é SQL; calcular medidas sobre o modelo é DAX.

## 1. Regras de integridade e conteúdo

| ID | Regra | Coluna(s) | Evidência | Onde roda | Tratamento |
|---|---|---|---|---|---|
| R01 | `customerID` é único e sem espaços/variação de caixa | `customerID` | 7.043 distintos em 7.043 linhas; 0 duplicados; 0 IDs alterados por `strip().upper()` (Pandas); 7.043 distintos na Staging (SQL) | Python (validação antes da carga) + SQL (reconciliação) | Nenhum. É a chave natural do cliente |
| R02 | `TotalCharges` vazio ⇔ `tenure = 0` | `TotalCharges`, `tenure` | 11 vazios (texto `' '`, não `NaN`); 11 com `tenure = 0`; 0 casos cruzados | Python (valida a regra) + SQL (aplica o tratamento) | `NULLIF(LTRIM(RTRIM(TotalCharges)), '')` + `TRY_CAST` → `NULL`. Não usar 0: "ainda não existe total" ≠ "pagou zero" |
| R03 | Domínio de `Churn` é `Yes`/`No` | `Churn` | Yes = 1.869; No = 5.174 (Pandas e SQL); 0 valores fora do domínio | SQL | `CASE WHEN Churn = 'Yes' THEN 1 ELSE 0 END` |
| R04 | Colunas categóricas só têm valores esperados | `gender`, `Contract`, `PaymentMethod`, `InternetService`, `PaperlessBilling` | `GROUP BY` em cada coluna: nenhum valor estranho. `gender`: 3.488 / 3.555; `InternetService`: 2.421 / 3.096 / 1.526; `PaperlessBilling`: 2.872 / 4.171 | SQL | Nenhum. **Limitação:** um valor novo e legítimo é inserido pela carga das dimensões; um erro de digitação também. A checagem foi feita por consulta, e não é uma etapa automática antes da carga (seção 8) |
| R05 | `SeniorCitizen` é categórica (0/1) | `SeniorCitizen` | 5.901 com 0 e 1.142 com 1; 0 valores fora de 0/1. Média = proporção (≈ 16,2%) | SQL | `TRY_CAST(... AS TINYINT)` com `CHECK (idoso IN (0, 1))` em `dim_cliente` |
| R06 | `tenure` é inteiro entre 0 e 72 | `tenure` | 0 valores inválidos; mín. 0, máx. 72 | SQL | `TRY_CAST(... AS SMALLINT)`; `CHECK (meses_permanencia >= 0)` na fato |
| R07 | `MonthlyCharges` é decimal positivo | `MonthlyCharges` | 0 valores inválidos; mín. 18,25, máx. 118,75 | SQL | `TRY_CAST(... AS DECIMAL(10,2))`, `NOT NULL` na fato |

## 2. Regras semânticas (informam a modelagem)

| ID | Regra | Coluna(s) | Evidência | Onde roda | Tratamento |
|---|---|---|---|---|---|
| R08 | `No internet service` e `No phone service` não equivalem a `No` | `MultipleLines`, `OnlineSecurity`, `OnlineBackup`, `DeviceProtection`, `TechSupport`, `StreamingTV`, `StreamingMovies` | `No phone service` (682) ⇔ `PhoneService = No`; `No internet service` (1.526) ⇔ `InternetService = No` (confirmado em `OnlineSecurity` e `StreamingTV`; as demais colunas de internet seguem a mesma lógica, sem conferência individual) | SQL | Preservadas em `dim_servico`. Para contar recusas, filtrar `= 'No'`, nunca `<> 'Yes'` |
| R09 | `TotalCharges` não é igual a `tenure × MonthlyCharges` | `TotalCharges`, `MonthlyCharges`, `tenure` | Mediana da diferença 0,00; 381 linhas (≈ 5,4%) divergem mais de 10%. Hipótese (sem histórico, não verificável): mudança de plano, descontos | Informativa (não rejeita registros) | Receita em risco usa `MonthlyCharges`; `TotalCharges` não estima receita perdida |

## 3. Regras de carga (pipeline)

| ID | Regra | Evidência | Onde roda | Tratamento |
|---|---|---|---|---|
| R10 | A Staging espelha a origem: tudo `VARCHAR(50)`, sem conversão | 7.043 linhas carregadas; 11 espaços preservados (`TotalCharges = ' '`) | Python (leitura com `dtype=str`, `keep_default_na=False`) | Conversão de tipos fica para o DW |
| R11 | Toda linha da Staging tem lote, data e arquivo de origem | `id_lote NOT NULL`, `data_carga` com `DEFAULT SYSDATETIME()`, `arquivo_origem` | SQL (estrutura) + Python (preenche lote e arquivo) | Reprocessar = descartar o lote (`DESCARTADO`) |
| R12 | Um arquivo com lote `SUCESSO` não é recarregado | Segunda execução recusada com `ArquivoJaCarregado` (exceção própria); `controle_lote` manteve só o lote 1; o orquestrador trata como aviso e segue para o DW | Python (trava antes de abrir o lote) | **Limitação:** compara pelo nome do arquivo; mesmo nome com conteúdo novo passaria (a opção `--forcar` cobre o caso). Melhoria possível: hash (SHA-256) |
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

Consultas e views em `sql/analytics/`; decisões e justificativas em `docs/decisoes.md`, seção 12. Todas as regras desta seção foram conferidas com as tabelas de referência do roteiro e com `sql/analytics/09_validacao.sql` (todas as verificações `OK`, 0 divergências). Os grupos citados (F0 a F5) são os de `09_validacao.sql`.

| ID | Regra | Evidência | Onde roda | Tratamento |
|---|---|---|---|---|
| R34 | As consultas analíticas leem das views base, e não das tabelas do DW: `vw_base_retencao_real` (último snapshot real) e `vw_base_retencao_total` (todos os lotes com sucesso) | Grupo F0: a view real devolve a base real (7.043 clientes, 1.869 cancelados, receita total 456.116,60, receita em risco 139.130,85). Filtro da view real: carga `SUCESSO`, `simulado = 0` e maior `data_referencia` real | SQL | O filtro do snapshot fica em um só lugar, o primeiro suspeito quando os números não batem. **Exceção:** o histórico por versão (Bloco D2) lê `dw.dim_cliente`, porque a granularidade é a versão |
| R35 | Receita em risco = `mensalidade × churn_flag`. Taxa por clientes = `SUM(cancelado) / COUNT(customer_id)`. Taxa por receita = `SUM(receita_em_risco) / SUM(mensalidade)` | 26,54% por clientes; 139.130,85 / 456.116,60 = 30,50% por receita (igual a R17) | SQL | `NULLIF` no denominador. `TotalCharges` não entra (R09). São percentuais sobre a base na foto, não taxa mensal nem anual |
| R36 | Categoria sem clientes não some do corte | `vw_churn_por_corte` parte de uma grade de categorias (dimensões; idoso por lista fixa) e usa `LEFT JOIN` na base. Grupo F1: número de categorias por corte igual ao esperado (3, 4, 4, 3 e 2) | SQL | `COUNT(coluna)` e não `COUNT(*)`; `COALESCE` nas somas; taxa `NULL` e classificação "Sem clientes" |
| R37 | Cada corte fecha com os totais da base: 7.043 clientes, 1.869 cancelados e 139.130,85 de receita em risco | Grupo F1: os 5 cortes fecham nos três totais. Grupo F2: as 16 categorias batem com as tabelas de referência (clientes, cancelados, taxa por clientes e taxa por receita) | SQL (`09_validacao.sql`) | O arquivo de validação é o único lugar com números fixos no código, porque eles são o gabarito |
| R38 | Limites de classificação, relevância e Pareto são parâmetros declarados em CTE; médias e totais vêm de consulta | Fatores 1,5 e 0,8 (Bloco A); 1,0, 0,7 e piso de 5% (Bloco B); 80% (Bloco C). Grupo F3: 2 segmentos prioritários e 1 em observação | SQL | Mudar um limite é mudar uma linha e recriar a view. O efeito de cada escolha está em `decisoes.md` (12.4 a 12.6), com a sensibilidade do Bloco B |
| R39 | Comparações, classificações e variações usam valores brutos; o arredondamento só ocorre no `SELECT` final | Grupo F5: variação de +1,39 pp entre os snapshots 1 e 2 (arredondar antes daria 1,38) | SQL | `CAST ... DECIMAL` apenas na saída |
| R40 | Ranking e acumulado são determinísticos | `RANK` preserva empates; acumulado com `ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW` e desempate completo no `ORDER BY` (`contrato`, `servico_internet`). Grupo F3: Fiber optic em 1º lugar nos 3 contratos | SQL | `ROWS` e não o padrão `RANGE`, que dá o mesmo acumulado a linhas empatadas |
| R41 | O Pareto inclui o segmento que cruza o limite | Indicador: acumulado anterior (`acumulado − participação`) menor que o limite. Grupo F3: 2 segmentos dentro do Pareto (85,42% da receita em risco), último acumulado 100,00 e os 9 segmentos iguais à tabela de referência | SQL | Comparar o acumulado da própria linha deixaria de fora o segmento que cruza os 80% |
| R42 | A variação entre snapshots não inventa o ponto de partida, e só o primeiro snapshot é real | `LAG` sem valor padrão: `NULL` na primeira linha. Grupo F5: 26,54% (real), 27,92% e 29,08% (simulados); variação `NULL`, +1,39 e +1,16 pp | SQL | Colunas `simulado` e `origem` no resultado. A alta vem dos parâmetros da simulação e não é um achado (estende R26). Os clientes novos aumentam o denominador (7.043, 7.123, 7.183). O gabarito vale para os 3 lotes atuais; um novo lote exige atualizá-lo (`decisoes.md`, 12.10) |
| R43 | O histórico SCD2 é verificável por `LAG` e `LEAD` | `LAG` de parceiro, dependentes e idoso não nulo em 285 linhas, uma por versão fechada; `LAG` de gênero (Tipo 1) sempre igual ao valor atual; `LEAD(data_inicio)` igual a `data_fim` em todas as versões. Grupo F5: 285 linhas em `vw_historico_cliente`, 285 versões fechadas em `dim_cliente` e nenhuma mudança vinda de lote real | SQL (`07_lag_lead.sql`, D3, e `09_validacao.sql`) | Complementa `verificar_estrutura` (R22 e R23). O número 285 muda com um novo lote simulado |
| R44 | O Power BI lê somente o schema `analytics`, nunca `dw` nem `stg` | 13 views criadas além das 2 views base: 7 do modelo estrela (`vw_fato_retencao` e `vw_dim_*`) e 6 de resultados (5 de consumo e 1 auxiliar, `vw_segmentos_contrato_internet`) | SQL (views) | O contrato com o dashboard fica estável quando o `dw` muda. O desenho de produção é um usuário com `SELECT` só nesse schema (ownership chaining); no ambiente do projeto o Power BI conecta com a conta Windows do autor, e o acesso restrito não foi testado (seção 8) |
| R45 | A fato do modelo estrela só tem o snapshot real, e os dados simulados chegam por views próprias, identificadas | Grupo F4: `vw_fato_retencao` com 7.043 linhas, 1.869 cancelados, receita total 456.116,60, receita em risco 139.130,85 e 11 `total_cobrado` nulos, e as mesmas linhas de `vw_base_retencao_real`; `vw_dim_cliente` sem clientes `SIM-` | SQL | Mesmo filtro de snapshot de R34, repetido em `vw_fato_retencao`; o grupo F4 acusa se os dois divergirem. A história com simulação vai por `vw_churn_por_snapshot` (coluna `origem`) e `vw_historico_cliente` (coluna `versao_simulada`) |
| R46 | O modelo estrela exposto tem grão único e integridade referencial | Grupo F4: 0 repetições de `(sk_cliente, sk_data)`; 0 linhas da fato sem par em cada uma das 6 dimensões; `vw_dim_cliente` com 7.043 linhas e 7.043 clientes distintos; dimensões com 3, 8, 322, 4 e 730 linhas (contrato, pagamento, serviço, faixa e data) | SQL | `vw_dim_cliente` só traz as versões que a fato real referencia. As demais dimensões são cópias completas, com os mesmos nomes de coluna e de chave do `dw` |
| R47 | As views seguem as convenções de consumo | Sem `ORDER BY` e sem `SELECT *` na lista final; coluna de ordenação exposta (`ordem_exibicao`, `posicao_pareto`); `parametros` no topo de cada view com regra; agregação contrato × internet em uma view só (`vw_segmentos_contrato_internet`), lida pelas views dos Blocos B e C | SQL | `CREATE OR ALTER` reexecutável, com `GO` entre as views. Mudar um limite exige recriar a view |
| R48 | As views entregues têm validação permanente contra o gabarito | `09_validacao.sql`: grupos F0 a F5, todas as verificações `OK`, 0 divergências | SQL | Rodar de novo após qualquer mudança em view ou novo lote. É o único arquivo da fase com números fixos. O grupo F5 depende dos 3 lotes atuais (sem `--simulacao`, ele mostra `DIVERGE`) |

## 6. Regras do modelo semântico e do dashboard (Fase 11)

Entrega em `PBI/` (`.pbix` e PDF); decisões e justificativas em `docs/decisoes.md`, seção 13. A verificação do modelo foi feita por consultas DAX no modelo aberto, por meio de um MCP de modelagem do Power BI. O MCP não enxerga páginas e visuais: as regras que dependem deles foram aplicadas e conferidas pelo autor no Desktop.

| ID | Regra | Evidência | Onde roda | Tratamento |
|---|---|---|---|---|
| R49 | O modelo semântico importa somente views do schema `analytics` | 12 tabelas importadas (7 do modelo estrela e 5 de resultados). `vw_segmentos_contrato_internet` (auxiliar) não foi importada. Fora do SQL, só `_Medidas` e a tabela auxiliar `Atributos Histórico` | Power BI (modo Importação) | Tabelas renomeadas (`Fato Retenção`, `Cliente`, `Contrato` etc.), porque `analytics vw_...` é ilegível em DAX. Rótulos em português em colunas calculadas, mantendo o valor original na coluna de origem |
| R50 | O modelo tem 6 relacionamentos, todos da fato para uma dimensão, muitos-para-um, filtro em um sentido e ativos. As tabelas de resultado não têm relacionamento | O Desktop detectou 10 relacionamentos sozinho: 4 foram removidos (as tabelas de resultado ligadas a `Cliente` e `Contrato`, e `Pareto Segmentos` a `Segmentos Prioritários`) e o da fato com `Cliente`, que estava 1:1 e nos dois sentidos, foi refeito. A fato filtrada por cada dimensão devolveu os valores da tabela de referência | Power BI (verificado por DAX) | Revisar sempre os relacionamentos que o Desktop detecta sozinho: ele os infere pelo nome da coluna e pela cardinalidade. Relacionamento criado fora do Desktop precisa de um `Calculate` para ser usado |
| R51 | As medidas DAX reconciliam com o SQL | Clientes 7.043; cancelados 1.869; taxa por clientes 26,54%; taxa por receita 30,50%; receita mensal 456.116,60; receita em risco 139.130,85; as 16 categorias iguais às tabelas de referência; linhas das tabelas de resultado 16, 3, 9, 9 e 285; 2 segmentos prioritários e cobertura de 85,42; 285 versões alteradas; mensalidade média 74,44 (cancelados) e 61,27 (ativos). Os mesmos resultados antes e depois das correções da revisão | DAX | Compara-se até os centavos: o Desktop importa os valores monetários como ponto flutuante, não como decimal fixo (mesma lógica de R20) |
| R52 | Todas as medidas vivem na tabela `_Medidas`, em pastas de exibição; os números da fato não somam sozinhos | 26 medidas em 7 pastas (Retenção, Receita, Perfil, Geral, Segmentação, Histórico, Formatação); colunas numéricas da fato sem soma automática; chaves `sk_*` ocultas | Power BI | O analista usa as medidas, e as taxas são razões calculadas em cada filtro (nunca somadas nem tiradas em média). `Permanência Média` é média, porque a medida não é aditiva |
| R53 | As taxas das views de resultado estão em pontos percentuais, e as medidas DAX em fração: cada uma tem o seu formato | Colunas das views (54,61): `0.00"%"`; variações: `+0.00" pp"`; medidas (0,5461): `0.00%`. A revisão achou colunas com `0.00%` que mostrariam 4697,00%, e o cartão de cobertura sem o símbolo; ambos corrigidos | Power BI (formatos de coluna e de medida) | O formato `0.00%` multiplica por 100 e só serve para fração. Um visual com formato próprio sobrescreve o do modelo |
| R54 | Texto dinâmico é montado a partir dos parâmetros das views, com `FORMAT` recebendo o formato como texto | `Texto Regra Segmentos` devolvia "(19%)" ao usar `FORMAT(x, 0.00)`; com `"0.00"` devolve "(18,58%)" (resultado conferido ao executar a medida antes e depois) | DAX | O texto não fica digitado, então acompanha os campos `regra_*` e `media_base_clientes` da view. O separador decimal segue o idioma do Power BI |
| R55 | Dado simulado é identificado no relatório | Página 4 com faixa de aviso de simulação; coluna `origem` ('Real' / 'SIMULADO') em `Churn por Snapshot`; cartão de referência da página 4 com `Texto Referência Histórico` ("Real: 31/01/2026 · demais snapshots simulados"); as páginas 1 a 3 leem só o snapshot real | Power BI (estende R26 e R45) | A página 4 nunca mostra "Base real" sem a ressalva de simulação |
| R56 | A publicação do Power BI se limita ao `.pbix` e ao PDF, e o `.pbix` embute uma cópia dos dados | `.gitignore`: em `PBI/` só o `.pbix` e o PDF são versionados; `.pbi/` e `.abf` ficam de fora. O `.pbix` contém linhas por cliente importadas das views. Licença registrada no projeto: "Data files © Original Authors", sem permissão explícita de redistribuição (`decisoes.md`, 2.5). O PDF só traz agregados | Git | Exceção deliberada à regra de não redistribuir dados, decidida pelo autor (`decisoes.md`, 13.8). O CSV e `data/processed/` continuam fora do Git; o README credita a fonte e informa que o `.pbix` contém uma cópia dos dados; o arquivo pode ser removido se os detentores dos direitos solicitarem |

## 7. Armadilhas do `NULL`, do SQL analítico e do Power BI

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
- `ORDER BY` em view só é aceito com `TOP` ou `OFFSET` e não garante a ordem a quem consulta; expor uma coluna de ordenação.
- `CREATE VIEW` precisa ser a primeira instrução do lote: separar as views com `GO`. Uma view que lê de outra só pode ser criada depois dela.
- `SELECT *` na lista final de uma view congela as colunas do momento da criação.
- Em `09_validacao.sql`, a tabela temporária `#validacao` vive na sessão: executar o script inteiro de uma vez.
- No DAX, o segundo argumento de `FORMAT` é um texto: `FORMAT(x, 0.00)` vira o formato "0" e arredonda para inteiro.
- O formato `0.00%` multiplica por 100. Para um valor que já está em pontos percentuais (54,61), usar `0.00"%"`.
- Tabelas sem relacionamento não respondem a segmentadores: o visual mostra a base inteira, e a página precisa avisar.
- O Desktop cria relacionamentos automáticos a partir do nome da coluna e da cardinalidade; com uma linha por cliente, ele propõe 1:1 e nos dois sentidos. Revisar um a um.
- O Power BI importa `DECIMAL` do SQL como ponto flutuante: comparar até os centavos, e não por igualdade exata.
- Um `.pbix` (e o `cache.abf` de um projeto PBIP) contém os dados importados: tratá-lo como um arquivo de dados.

## 8. Limitações conhecidas

Fronteiras do que as regras acima garantem. A lista completa, com o contexto de cada item, está em `docs/decisoes.md`, seção 11.

- **R04:** a validação de domínio das colunas categóricas foi feita por consulta e não roda automaticamente antes da carga. Um valor novo e legítimo, ou um erro de digitação, entraria nas dimensões.
- **R08:** o padrão "No internet service" foi confirmado em `OnlineSecurity` e `StreamingTV`; nas demais colunas de internet vale a mesma lógica, sem conferência individual.
- **R02:** a checagem de `validar_preparo` compara contagens (11 e 11); a regra, no sentido estrito, pede comparação linha a linha. Os testes da simulação (R33) conferem a regra em cada snapshot.
- **R12:** a trava de reexecução compara o nome do arquivo, e não o conteúdo.
- **R23 e R25:** cliente que desaparece de um snapshot não é tratado (a vigência não é encerrada).
- **R26, R42 e R43:** os snapshots simulados demonstram a técnica; os valores 27,92%, 29,08% e 285 vêm dos parâmetros da simulação e mudam se um lote for acrescentado.
- **R44:** o acesso restrito ao schema `analytics` não foi testado com um usuário de teste.
- **R51:** reconciliação até os centavos, porque os valores monetários são importados como ponto flutuante.
- **R56:** o `.pbix` publicado contém dados do dataset e o nome da instância SQL do autor nas consultas do Power Query.
