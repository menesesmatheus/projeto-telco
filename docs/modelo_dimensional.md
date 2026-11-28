# Modelo dimensional (Star Schema)

Última atualização: 28/11/2026. Decisões e justificativas em `docs/decisoes.md` (seção 6).

## Processo de negócio e granularidade

- **Processo:** retenção de clientes (quem cancelou e quanto isso custa).
- **Granularidade:** uma linha de `fato_retencao` é um cliente em uma foto (um único momento). O CSV não tem datas nem pagamentos, só um registro por cliente.

## Diagrama

```mermaid
erDiagram
    dim_cliente           ||--o{ fato_retencao : "sk_cliente"
    dim_contrato          ||--o{ fato_retencao : "sk_contrato"
    dim_pagamento         ||--o{ fato_retencao : "sk_pagamento"
    dim_servico           ||--o{ fato_retencao : "sk_servico"
    dim_faixa_permanencia ||--o{ fato_retencao : "sk_faixa_permanencia"
```

## Tabela fato: `dw.fato_retencao`

| Coluna | Tipo | Origem | Medida | Observação |
|---|---|---|---|---|
| `sk_cliente` | INT, FK | `dim_cliente` | chave | parte da chave primária |
| `sk_contrato` | INT, FK | `dim_contrato` | chave | |
| `sk_pagamento` | INT, FK | `dim_pagamento` | chave | |
| `sk_servico` | INT, FK | `dim_servico` | chave | |
| `sk_faixa_permanencia` | INT, FK | `dim_faixa_permanencia` | chave | |
| `churn_flag` | TINYINT | `Churn` (1/0) | aditiva | a soma é o número de cancelados |
| `mensalidade` | DECIMAL(10,2) | `MonthlyCharges` | aditiva | base da receita mensal em risco |
| `total_cobrado` | DECIMAL(10,2), NULL | `TotalCharges` | aditiva | 11 nulos (`tenure = 0`); não estima receita perdida |
| `meses_permanencia` | SMALLINT | `tenure` | não aditiva | usar média; guarda o valor original |
| `id_lote_origem` | INT | `stg.id_lote` | rastreabilidade | parte da chave primária |
| `data_carga` | DATETIME2 | `SYSDATETIME()` | rastreabilidade | preenchida pelo banco |

- **Chave primária:** `(sk_cliente, id_lote_origem)`.
- **Taxas não são colunas:** a taxa de churn é calculada na consulta (`AVG(churn_flag)`) ou numa medida DAX. A receita em risco é `SUM(mensalidade * churn_flag)`.
- **A tabela contém toda a base**, e não só os cancelados; `churn_flag` marca quem cancelou.

## Dimensões

### `dw.dim_cliente` (7.043 linhas)
| Coluna | Tipo | Origem |
|---|---|---|
| `sk_cliente` | INT IDENTITY, PK | gerada |
| `customer_id` | VARCHAR(20), `UNIQUE` | `customerID` (chave natural) |
| `genero` | VARCHAR(10) | `gender` |
| `idoso` | TINYINT, `CHECK (0, 1)` | `SeniorCitizen` |
| `parceiro` | VARCHAR(3) | `Partner` |
| `dependentes` | VARCHAR(3) | `Dependents` |

### `dw.dim_contrato` (3 linhas)
| Coluna | Tipo | Origem |
|---|---|---|
| `sk_contrato` | INT IDENTITY, PK | gerada |
| `contrato` | VARCHAR(28), `UNIQUE` | `Contract` |

### `dw.dim_pagamento` (8 linhas)
| Coluna | Tipo | Origem |
|---|---|---|
| `sk_pagamento` | INT IDENTITY, PK | gerada |
| `fatura_digital` | VARCHAR(6) | `PaperlessBilling` |
| `forma_pagamento` | VARCHAR(35) | `PaymentMethod` |

`UNIQUE (fatura_digital, forma_pagamento)`.

### `dw.dim_servico` (322 linhas)
| Coluna | Origem |
|---|---|
| `sk_servico` (INT IDENTITY, PK) | gerada |
| `servico_telefone` | `PhoneService` |
| `multiplas_linhas` | `MultipleLines` |
| `servico_internet` | `InternetService` |
| `seguranca_online` | `OnlineSecurity` |
| `backup_online` | `OnlineBackup` |
| `protecao_dispositivo` | `DeviceProtection` |
| `suporte_tecnico` | `TechSupport` |
| `streaming_tv` | `StreamingTV` |
| `streaming_filmes` | `StreamingMovies` |

Todas `VARCHAR(30) NOT NULL`, com `UNIQUE` sobre as 9 colunas. As três categorias ("No", "Yes", "No internet service" / "No phone service") são preservadas.

### `dw.dim_faixa_permanencia` (4 linhas)
| `sk_faixa_permanencia` | `rotulo` | `meses_min` | `meses_max` | `ordem` |
|---|---|---|---|---|
| 1 | 0 a 12 meses | 0 | 12 | 1 |
| 2 | 13 a 24 meses | 13 | 24 | 2 |
| 3 | 25 a 48 meses | 25 | 48 | 3 |
| 4 | 49 a 72 meses | 49 | 72 | 4 |

`UNIQUE` em `rotulo` e em `ordem`; `CHECK (meses_min <= meses_max)`. A fato liga cada cliente à faixa por intervalo: `tenure BETWEEN meses_min AND meses_max`. Os cortes são uma premissa a validar com o negócio.

## Fora do modelo (por enquanto)

- **`dim_data`:** o dataset não tem data. Entra na Fase 8, com snapshots simulados identificados como simulação.
- **Associação cliente-serviço** (uma linha por cliente e serviço): `dim_servico` já responde "churn por tipo de serviço". A associação só seria necessária para análises por serviço individual com peso diferente por contratação.

## Ordem de carga e limpeza

- **Carga:** `dim_contrato`, `dim_pagamento`, `dim_faixa_permanencia`, `dim_servico`, `dim_cliente` e, por último, `fato_retencao`.
- **Limpeza:** ordem inversa, com `DELETE` (o `TRUNCATE` é recusado em tabela referenciada por `FOREIGN KEY`).

## Mudanças previstas (Fase 8)

- `dim_cliente`: colunas de vigência (`data_inicio`, `data_fim`, indicador de versão atual) e índice único filtrado no lugar da `UNIQUE (customer_id)`.
- `dim_data` e chave da data na `fato_retencao`.
