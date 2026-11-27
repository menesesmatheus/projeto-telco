# Regras de qualidade dos dados

Dataset: Telco Customer Churn (7.043 linhas, 21 colunas). Última atualização: 27/11/2026.

Princípio: **a Staging preserva o dado como chegou; as regras abaixo são aplicadas na passagem Staging → DW** (ELT). Nenhum registro é descartado sem regra definida.

> A coluna "Onde roda" segue o guia "Python ou SQL?" do planejamento: validar arquivo antes da carga é Python; converter tipos e padronizar dentro do banco é SQL. Revise cada linha e confirme que você consegue defendê-la.

## 1. Regras de integridade e conteúdo

| ID | Regra | Coluna(s) | Evidência | Onde roda | Tratamento |
|---|---|---|---|---|---|
| R01 | `customerID` é único e sem espaços/variação de caixa | `customerID` | 7.043 distintos em 7.043 linhas; 0 duplicados; 0 IDs alterados por `strip().upper()` (Pandas); 7.043 distintos na Staging (SQL) | Python (validação antes da carga) + SQL (reconciliação) | Nenhum. É a chave natural do cliente |
| R02 | `TotalCharges` vazio ⇔ `tenure = 0` | `TotalCharges`, `tenure` | 11 vazios (texto `' '`, não `NaN`); 11 com `tenure = 0`; 0 casos cruzados | Python (valida a regra) + SQL (aplica o tratamento) | `NULLIF(TotalCharges, ' ')` + `TRY_CAST` → `NULL`. Não usar 0: "ainda não existe total" ≠ "pagou zero" |
| R03 | Domínio de `Churn` é `Yes`/`No` | `Churn` | Yes = 1.869; No = 5.174 (Pandas e SQL); 0 valores fora do domínio | SQL | `CASE WHEN Churn = 'Yes' THEN 1 ELSE 0 END` |
| R04 | Colunas categóricas só têm valores esperados | `gender`, `Contract`, `PaymentMethod`, `InternetService`, `PaperlessBilling` | `GROUP BY` em cada coluna: nenhum valor estranho. `gender`: 3.488 / 3.555; `InternetService`: 2.421 / 3.096 / 1.526; `PaperlessBilling`: 2.872 / 4.171 | SQL | Nenhum |
| R05 | `SeniorCitizen` é categórica (0/1) | `SeniorCitizen` | 5.901 com 0 e 1.142 com 1; 0 valores fora de 0/1. Média = proporção (≈ 16,2%) | SQL | Representação (0/1 ou rótulo): decidir na Fase 6 |
| R06 | `tenure` é inteiro entre 0 e 72 | `tenure` | 0 valores inválidos; mín. 0, máx. 72 | SQL | `TRY_CAST(... AS INT)` |
| R07 | `MonthlyCharges` é decimal positivo | `MonthlyCharges` | 0 valores inválidos; mín. 18,25, máx. 118,75 | SQL | `TRY_CAST(... AS DECIMAL(10,2))` |

## 2. Regras semânticas (informam a modelagem)

| ID | Regra | Coluna(s) | Evidência | Onde roda | Tratamento |
|---|---|---|---|---|---|
| R08 | `No internet service` e `No phone service` não equivalem a `No` | `MultipleLines`, `OnlineSecurity`, `OnlineBackup`, `DeviceProtection`, `TechSupport`, `StreamingTV`, `StreamingMovies` | `No phone service` (682) ⇔ `PhoneService = No`; `No internet service` (1.526) ⇔ `InternetService = No` (confirmado em `OnlineSecurity` e `StreamingTV`; demais colunas de internet a confirmar) | SQL | Preservar na Staging. Representação no DW: decidir na Fase 6 |
| R09 | `TotalCharges` não é igual a `tenure × MonthlyCharges` | `TotalCharges`, `MonthlyCharges`, `tenure` | Mediana da diferença 0,00; 381 linhas (≈ 5,4%) divergem mais de 10%. Hipótese (sem histórico, não verificável): mudança de plano, descontos | Informativa (não rejeita registros) | Receita em risco usa `MonthlyCharges`; `TotalCharges` não estima receita perdida |

## 3. Regras de carga (pipeline)

| ID | Regra | Evidência | Onde roda | Tratamento |
|---|---|---|---|---|
| R10 | A Staging espelha a origem: tudo `VARCHAR(50)`, sem conversão | 7.043 linhas carregadas; 11 espaços preservados (`TotalCharges = ' '`) | Python (leitura com `dtype=str`, `keep_default_na=False`) | Conversão de tipos fica para o DW |
| R11 | Toda linha da Staging tem lote, data e arquivo de origem | `id_lote NOT NULL`, `data_carga` com `DEFAULT SYSDATETIME()`, `arquivo_origem` | SQL (estrutura) + Python (preenche lote e arquivo) | Reprocessar = descartar o lote (`DESCARTADO`) |
| R12 | Um arquivo com lote `SUCESSO` não é recarregado | Segunda execução recusada com `ValueError`; `controle_lote` manteve só o lote 1 | Python (trava antes de abrir o lote) | **Limitação:** compara pelo nome do arquivo; mesmo nome com conteúdo novo passaria. Melhoria futura: hash (SHA-256) |
| R13 | Reconciliação origem × Staging | CSV: 7.043 linhas, 1.869 Yes; Staging: 7.043 linhas, 1.869 Yes | SQL | Repetir a reconciliação em Staging × DW (Fase 7) |

## 4. Armadilhas do `NULL` (para a camada DW)

- `COUNT(*)` conta linhas (7.043); `COUNT(TotalCharges)` ignora os `NULL` (7.032).
- Filtrar nulos exige `IS NULL`; `= NULL` nunca é verdadeiro.
- Médias e somas de `TotalCharges` ignoram os 11 clientes com `tenure = 0`.

## 5. Pendências

- [ ] Confirmar o padrão "No internet service" nas 6 colunas de internet (R08).
- [ ] Revisar a quarta checagem de `validar_preparo`: ela compara contagens (11 e 11); a regra R02 exige comparar **linha a linha**.
- [ ] Preencher o `TRY_CAST` e o `NULLIF` nos scripts SQL do DW (Fase 7).
