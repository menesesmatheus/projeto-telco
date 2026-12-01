# Modelo dimensional (Star Schema)

Última atualização: 30/11/2026 (Fase 9). Decisões e justificativas em `docs/decisoes.md` (seções 6 e 9).

## Processo de negócio e granularidade

- **Processo:** retenção de clientes (quem cancelou e quanto isso custa).
- **Granularidade:** uma linha de `fato_retencao` é um cliente, na versão vigente, em um snapshot (data de referência). O lote real tem uma única foto; os snapshots seguintes são SIMULADOS.

## Diagrama

```mermaid
erDiagram
    dim_cliente           ||--o{ fato_retencao : "sk_cliente (versão vigente)"
    dim_contrato          ||--o{ fato_retencao : "sk_contrato"
    dim_pagamento         ||--o{ fato_retencao : "sk_pagamento"
    dim_servico           ||--o{ fato_retencao : "sk_servico"
    dim_faixa_permanencia ||--o{ fato_retencao : "sk_faixa_permanencia"
    dim_data              ||--o{ fato_retencao : "sk_data"
```

## Tabela fato: `dw.fato_retencao`

| Coluna | Tipo | Origem | Medida | Observação |
|---|---|---|---|---|
| `sk_cliente` | INT, FK | `dim_cliente` | chave | versão vigente na data do snapshot; parte da chave primária |
| `sk_contrato` | INT, FK | `dim_contrato` | chave | |
| `sk_pagamento` | INT, FK | `dim_pagamento` | chave | |
| `sk_servico` | INT, FK | `dim_servico` | chave | |
| `sk_faixa_permanencia` | INT, FK | `dim_faixa_permanencia` | chave | |
| `sk_data` | INT, FK | `dim_data` | chave | `yyyymmdd`; parte da chave primária |
| `churn_flag` | TINYINT | `Churn` (1/0) | aditiva | a soma é o número de cancelados |
| `mensalidade` | DECIMAL(10,2) | `MonthlyCharges` | aditiva | base da receita mensal em risco |
| `total_cobrado` | DECIMAL(10,2), NULL | `TotalCharges` | aditiva | nulo quando `tenure = 0`; não estima receita perdida |
| `meses_permanencia` | SMALLINT | `tenure` | não aditiva | usar média; guarda o valor original |
| `id_lote_origem` | INT | `stg.id_lote` | rastreabilidade | |
| `data_carga` | DATETIME2 | `SYSDATETIME()` | rastreabilidade | preenchida pelo banco |

- **Chave primária:** `(sk_cliente, sk_data)`.
- **Taxas não são colunas:** a taxa de churn é `AVG(churn_flag)` na consulta ou medida DAX; a receita em risco é `SUM(mensalidade * churn_flag)`.
- **A tabela contém toda a base de cada snapshot**, e não só os cancelados.

## Dimensões

### `dw.dim_cliente` (com histórico)
| Coluna | Tipo | Origem | SCD |
|---|---|---|---|
| `sk_cliente` | INT IDENTITY, PK | gerada | |
| `customer_id` | VARCHAR(20) | `customerID` (chave natural) | |
| `genero` | VARCHAR(10) | `gender` | Tipo 1 |
| `idoso` | TINYINT, `CHECK (0, 1)` | `SeniorCitizen` | Tipo 2 |
| `parceiro` | VARCHAR(3) | `Partner` | Tipo 2 |
| `dependentes` | VARCHAR(3) | `Dependents` | Tipo 2 |
| `data_inicio` | DATE | data de referência do snapshot em que a versão surgiu | |
| `data_fim` | DATE | início da versão seguinte; `9999-12-31` na atual | |
| `versao_atual` | BIT | 1 na versão vigente | |
| `id_lote_origem` | INT | lote que criou a versão | |

- Vigência `[data_inicio, data_fim)`. `UNIQUE (customer_id, data_inicio)` e índice único filtrado (`versao_atual = 1`).
- Um cliente tem uma linha por versão: 1 versão se nunca mudou, 2 ou mais se algum atributo Tipo 2 mudou.

### `dw.dim_data` (730 linhas)
| Coluna | Tipo |
|---|---|
| `sk_data` | INT, PK (`yyyymmdd`) |
| `data` | DATE, `UNIQUE` |
| `ano`, `mes`, `trimestre` | SMALLINT / TINYINT |
| `nome_mes` | VARCHAR(12) |
| `ano_mes` | CHAR(7) (`2026-02`) |
| `ultimo_dia_mes` | BIT |

Cobre 01/01/2026 a 31/12/2027. A carga recusa um lote cuja data esteja fora do calendário.

### `dw.dim_contrato` (3 linhas)
`sk_contrato` (INT IDENTITY, PK), `contrato` VARCHAR(28) com `UNIQUE`.

### `dw.dim_pagamento` (8 linhas)
`sk_pagamento` (INT IDENTITY, PK), `fatura_digital` VARCHAR(6), `forma_pagamento` VARCHAR(35); `UNIQUE (fatura_digital, forma_pagamento)`.

### `dw.dim_servico` (322 linhas)
`sk_servico` (INT IDENTITY, PK) e nove colunas `VARCHAR(30) NOT NULL`: `servico_telefone`, `multiplas_linhas`, `servico_internet`, `seguranca_online`, `backup_online`, `protecao_dispositivo`, `suporte_tecnico`, `streaming_tv`, `streaming_filmes`; `UNIQUE` sobre as nove. As três categorias ("No", "Yes", "No internet service" / "No phone service") são preservadas.

### `dw.dim_faixa_permanencia` (4 linhas)
| `rotulo` | `meses_min` | `meses_max` | `ordem` |
|---|---|---|---|
| 0 a 12 meses | 0 | 12 | 1 |
| 13 a 24 meses | 13 | 24 | 2 |
| 25 a 48 meses | 25 | 48 | 3 |
| 49 a 72 meses | 49 | 72 | 4 |

A fato liga cada cliente à faixa por intervalo (`tenure BETWEEN meses_min AND meses_max`). Os cortes são uma premissa a validar com o negócio.

## Tabelas de controle

- **`stg.controle_lote`:** lote da Staging, com `data_referencia` e `simulado`.
- **`dw.controle_carga`:** uma linha por tentativa de carga do DW (tipo `FULL`/`INCREMENTAL`, contadores, status, erro). Índice único filtrado: um `SUCESSO` por lote.
- **`dw.controle_execucao` (Fase 9):** uma linha por execução do pipeline (modo, início, fim, status, código de saída, etapa que falhou, contagens, `run_id` do log). `stg.controle_lote` e `dw.controle_carga` têm `id_execucao` para ligar cada lote à execução que o criou.

## Ordem de carga e limpeza

- **Carga (por lote, em ordem cronológica):** `dim_contrato`, `dim_pagamento`, `dim_faixa_permanencia`, `dim_servico`, `dim_cliente` (SCD) e, por último, `fato_retencao`. `dim_data` é carregada uma vez, antes.
- **Limpeza:** ordem inversa, com `DELETE` (o `TRUNCATE` é recusado em tabela referenciada por `FOREIGN KEY`).

## Fora do modelo (por enquanto)

- **Associação cliente-serviço:** `dim_servico` já responde "churn por tipo de serviço".
- **Cliente que desaparece do snapshot:** não é tratado (pendência).
