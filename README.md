# Customer Analytics Data Warehouse (Telco)

Solução analítica ponta a ponta para estudar **churn, retenção e impacto financeiro** em uma operadora de telecomunicações: do arquivo bruto ao dashboard, passando por um Data Warehouse dimensional com histórico (SCD Tipo 1 e 2), pipeline automatizado e validação por reconciliação.

> **Persona simulada.** A stakeholder, *Marina, Diretora de Retenção e Relacionamento*, é fictícia e foi criada para dar um problema de negócio ao projeto. A operadora também é fictícia.

> **Dados simulados.** O dataset é uma foto única da base de clientes. O histórico e os snapshots posteriores ao primeiro são **simulados de forma controlada e identificados como simulação** em todas as camadas. Eles demonstram a técnica; não são conclusões sobre clientes reais.

## O problema

A empresa perde clientes, mas não sabe quantos, quais perfis e quanto isso custa em receita. As campanhas de retenção são feitas sem critério, com desconto para quem pede cancelamento, o que é caro e atinge clientes que talvez nem fossem sair. O projeto mede o churn por clientes e por receita e aponta onde concentrar o orçamento de retenção.

## Resultados

Base real: **7.043 clientes**, dos quais **1.869 cancelaram**.

| Indicador | Valor |
|---|---|
| Taxa de churn por clientes | 26,54% |
| Taxa de churn por receita | 30,50% |
| Receita mensal total / em risco | 456.116,60 / 139.130,85 |
| Mensalidade média: quem cancelou / quem ficou | 74,44 / 61,27 |

**Contrato é o corte mais forte.** Contratos mensais cancelam muito mais:

| Contrato | Clientes | Taxa por clientes | Taxa por receita |
|---|---|---|---|
| Month-to-month | 3.875 | 42,71% | 46,97% |
| One year | 1.473 | 11,27% | 14,73% |
| Two year | 1.695 | 2,83% | 4,04% |

**Onde agir.** Cruzando contrato × tipo de internet (9 segmentos), a regra adotada (churn acima da média da base e pelo menos 5% da receita em risco) aponta **2 segmentos prioritários**, que juntos explicam **85,42% da receita em risco**:

| Segmento | Churn | % da receita em risco |
|---|---|---|
| Month-to-month × Fiber optic | 54,61% | 72,22% |
| Month-to-month × DSL | 32,22% | 13,20% |

One year × Fiber optic (19,29% de churn, 7,60% da receita em risco) fica **em observação**. A Marina pediu de 3 a 5 segmentos; o projeto entrega 2 prioritários e 1 em observação, em vez de afrouxar o critério até chegar ao número. Um único segmento concentra 72,22% da receita em risco.

**O que os dados não permitem concluir.** Eles mostram quem cancelou e o perfil dessas pessoas, mas não quando nem por quê. Os percentuais descrevem a base numa foto, e não são taxa mensal nem anual. Contrato e tempo de casa andam juntos, e o dataset não separa os dois efeitos: nada aqui prova que migrar o cliente para um contrato anual reduziria o churn. As associações indicam onde olhar, não a causa.

## Arquitetura

```mermaid
flowchart LR
    A[CSV do Kaggle] --> B[Python / Pandas<br/>leitura e validação]
    S[Snapshots simulados] --> C
    B --> C[(SQL Server<br/>stg: Staging)]
    C --> D[(dw: modelo estrela<br/>SCD1 e SCD2)]
    D --> E[(analytics: views)]
    E --> F[Power BI]
```

| Camada | Responsabilidade | Tecnologias |
|---|---|---|
| Fonte | Arquivo original e dicionário de dados | Kaggle / CSV |
| Extração e validação | Leitura, inspeção e preparação | Python, Pandas |
| Staging (`stg`) | Recebe e preserva o dado como chegou, com lote e rastreabilidade | SQL Server |
| Data Warehouse (`dw`) | Dimensões, fato, histórico e regras de transformação | SQL Server, T-SQL |
| Orquestração | Executa as etapas, registra logs e trata falhas | Python, Task Scheduler |
| Consumo (`analytics`) | Views com o modelo estrela e os resultados prontos | SQL Server |
| Dashboard | Indicadores e páginas de análise | Power BI, DAX |

**Modelo dimensional.** A fato `fato_retencao` tem o grão "um cliente (versão vigente) em um snapshot". Cinco dimensões a cercam: `dim_cliente` (versionada), `dim_contrato`, `dim_pagamento`, `dim_servico` e `dim_faixa_permanencia`, além de `dim_data`. O desenho completo está em [`docs/modelo_dimensional.md`](docs/modelo_dimensional.md).

## Dashboard

A pasta [`PBI/`](PBI/) traz o arquivo `.pbix` e o PDF do relatório. O PDF mostra as páginas sem precisar abrir nada.

| Página | Pergunta |
|---|---|
| Visão geral | Quanto estamos perdendo, em clientes e em receita? |
| Perfil do churn | Em que perfis o churn se concentra? |
| Onde agir | Em quais segmentos concentrar o orçamento de retenção? |
| Histórico (simulado) | Como o histórico se comporta ao longo dos snapshots? (dados simulados) |

O Power BI lê **somente o schema `analytics`**, nunca `dw` nem `stg`. Ele importa as views do modelo estrela (para as medidas DAX) e as views de resultados prontos (classificação, segmentos prioritários, Pareto e histórico). As 26 medidas ficam na tabela `_Medidas`, e foram reconciliadas com as consultas SQL (7.043 clientes, 1.869 cancelados, 26,54%, 30,50%, 456.116,60 e 139.130,85, além das 16 categorias de corte).

O `.pbix` contém uma cópia dos dados importados e o nome da instância SQL do autor nas consultas. Para atualizar o modelo na sua máquina, troque o servidor nas consultas do Power Query. Veja a seção "Dados, licença e simulação".

## Stack

Python 3.13 · Pandas · SQLAlchemy · PyODBC · SQL Server (T-SQL) · Power BI / DAX · pytest · Git/GitHub

## Estrutura do repositório

```
Projeto_Telco_DW/
├── data/
│   ├── raw/                  # CSV original (não versionado)
│   └── processed/            # arquivos derivados e snapshots simulados (não versionados)
├── notebooks/                # exploração (Fases 1 e 3)
├── src/
│   ├── extraction/           # leitura do CSV
│   ├── transformation/       # preparo dos dados
│   ├── loading/              # conexão, carga da Staging e do DW
│   ├── validation/           # reconciliação e verificações do histórico
│   ├── simulation/           # gerador de snapshots simulados
│   ├── orchestration/        # pipeline, logs e controle de execução
│   └── config.py             # configurações centrais
├── sql/
│   ├── staging/              # banco, schema stg e tabelas de entrada
│   ├── dimensions/           # schema dw, dimensões, dim_data e dim_cliente (SCD)
│   ├── facts/                # fato_retencao
│   ├── procedures/           # controle de carga, procedure de carga, controle de execução
│   ├── migracoes/            # migração da Fase 8 (reconstrução do DW)
│   └── analytics/            # consultas dos Blocos A a D, views e validação
├── scripts/                  # agendamento no Windows Task Scheduler
├── tests/                    # testes automatizados (pytest)
├── PBI/                      # dashboard (.pbix) e PDF do relatório
├── docs/                     # decisões, regras de qualidade, modelo e execução
├── logs/                     # logs do pipeline (não versionados)
├── .env.example
├── pytest.ini
└── requirements.txt
```

## Como reproduzir

Pré-requisitos: Windows, Python 3.13, SQL Server com o SSMS, ODBC Driver 18 for SQL Server e, para abrir o dashboard, o Power BI Desktop. O pipeline usa autenticação do Windows.

**1. Ambiente**

Clone o repositório e abra um terminal na pasta raiz (`Projeto_Telco_DW`):

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
pip install pytest
```

Se o PowerShell bloquear a ativação, libere só a sessão atual: `Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned`.

**2. Configuração.** Copie `.env.example` para `.env` e ajuste `DB_SERVER` (sua instância), `DB_NAME` e `DB_DRIVER`.

**3. Dados.** Baixe o dataset no Kaggle e salve em `data/raw/WA_Fn-UseC_-Telco-Customer-Churn.csv`: <https://www.kaggle.com/datasets/blastchar/telco-customer-churn>.

**4. Banco.** No SSMS, execute os scripts nesta ordem:

```
sql/staging/01_criar_banco_schema.sql
sql/staging/02_criar_tabelas_staging.sql
sql/staging/04_alterar_controle_lote.sql
sql/dimensions/00_criar_schema_dw.sql
sql/dimensions/01_criar_dims.sql
sql/dimensions/06_dim_data.sql
sql/dimensions/07_dim_cliente_scd.sql
sql/facts/02_fato_retencao_v2.sql
sql/procedures/00_controle_carga_dw.sql
sql/procedures/01_sp_carregar_dw.sql
sql/procedures/02_controle_execucao.sql
```

**5. Pipeline.** Da raiz do projeto, com a `.venv` ativa:

```powershell
python -m src.orchestration.executar_pipeline --simulacao
echo $LASTEXITCODE
```

Sem `--simulacao`, só o arquivo real é carregado. O código de saída informa o resultado: `0` sucesso, `1` erro, `2` divergência com o gabarito, `3` já em execução. Instruções de monitoramento, logs, recuperação e agendamento: [`docs/execucao.md`](docs/execucao.md).

**6. Camada analítica.** No SSMS, execute `sql/analytics/03_vws_base_retencao_real_e_total.sql`, `sql/analytics/08_views_modelo_estrela.sql` e `sql/analytics/08_views_resultados.sql`. Os arquivos `04` a `07` são as consultas dos Blocos A a D.

**7. Validação.** Execute `sql/analytics/09_validacao.sql`: ele confere as views contra os valores de referência (todas as verificações devem dar `OK`). O grupo F5 pressupõe os 3 lotes carregados com `--simulacao`.

**8. Testes.**

```powershell
python -m pytest
```

São 34 testes, que não usam o banco (logs, trava de execução, tentativas de conexão, fluxo do orquestrador, contadores do histórico e simulação). O teste da simulação é ignorado se o CSV não estiver em `data/raw/`.

## Decisões técnicas em destaque

- **ELT com Staging bruta.** A Staging guarda tudo como `VARCHAR`, sem rejeitar dado, e a limpeza acontece na passagem para o DW. O gabarito de reconciliação vem do Pandas, um caminho independente do SQL.
- **`NULL` e não zero** nos 11 `TotalCharges` vazios: "ainda não existe total" é diferente de "pagou zero".
- **Grão da fato definido antes das tabelas:** um cliente (versão vigente) em um snapshot. Sem datas no dataset, descartou-se "um pagamento por linha".
- **SCD por atributo:** gênero é Tipo 1 (correção de cadastro); idoso, parceiro e dependentes são Tipo 2 (mudança real, com vigência `[início, fim)`).
- **Carga atômica e idempotente:** uma transação por lote, `THROW;` que preserva o erro original, ordem cronológica obrigatória e reexecução recusada sem efeito.
- **Pipeline observável:** log rotativo com `run_id` em cada linha, histórico de execuções em tabela, bloqueio de execução única no SQL Server e códigos de saída para o agendador.
- **Taxas são razões, não colunas:** calculadas por consulta ou medida DAX, porque taxa não é aditiva.
- **Views como contrato de consumo:** o Power BI só lê `analytics`, e mudanças internas no DW não quebram o dashboard.

Cada decisão está registrada com as alternativas consideradas e o motivo em [`docs/decisoes.md`](docs/decisoes.md).

## Qualidade e validação

- **56 regras de qualidade** documentadas em [`docs/regras_qualidade.md`](docs/regras_qualidade.md), cada uma com evidência, local de execução (Python, SQL ou DAX) e tratamento.
- **Reconciliação em três camadas:** origem × Staging × DW no pipeline, com divergência encerrando a execução com código 2; views × gabarito em `09_validacao.sql`; medidas DAX × SQL no modelo do Power BI.
- **Resultados deste README conferidos:** todos os números acima foram comparados com as tabelas de referência do projeto.

## Limitações

- O dataset é uma foto única: não há série temporal, taxa mensal ou anual, nem coortes reais.
- Os resultados são associações. Nada prova causa.
- O histórico e os snapshots seguintes ao primeiro são simulados, e a alta do churn entre eles vem dos parâmetros da simulação.
- As faixas de permanência e os limites das regras de classificação são premissas de projeto, sem validação com um stakeholder real.
- Cliente que desaparece de um snapshot não é tratado, e a trava de reexecução compara o nome do arquivo, e não o conteúdo.
- O pipeline foi desenhado para um lote real e snapshots simulados; um segundo lote real exigiria guardar cada extrato com nome próprio e descartar os lotes simulados.
- A agenda do pipeline é local e não há alerta ativo de falha.
- O modelo do Power BI está em modo Importação: um lote novo só aparece depois de atualizar o modelo. O acesso restrito ao schema `analytics` para um usuário de leitura é o desenho previsto e não foi testado.

A lista completa, com o contexto de cada item, está na seção 11 de [`docs/decisoes.md`](docs/decisoes.md).

## Dados, licença e simulação

- **Fonte:** Telco Customer Churn, no Kaggle: <https://www.kaggle.com/datasets/blastchar/telco-customer-churn>. Os dados pertencem aos autores originais ("Data files © Original Authors", sem permissão explícita de redistribuição). Crédito integral a eles.
- **O CSV original não está neste repositório.** Quem quiser reproduzir o projeto baixa o arquivo no Kaggle.
- **O `.pbix` em `PBI/` contém uma cópia dos dados** importados das views (inclusive linhas por cliente e os snapshots simulados). Ele foi publicado de propósito, como a entrega do dashboard, e é a única exceção à regra de não redistribuir o dataset. Se você é um dos detentores dos direitos e quer que o arquivo seja removido, abra uma issue neste repositório.
- **O PDF só tem agregados:** nenhuma página mostra linhas por cliente.
- **Simulação:** os arquivos `telco_snapshot_sim_*`, os clientes com ID `SIM-*` e as colunas `simulado` e `origem` identificam o que não é real. A data de referência do lote real (31/01/2026) foi atribuída pelo projeto, porque o dataset não informa data.
- **Credenciais:** nenhuma é versionada. O `.env` fica de fora do Git, e a autenticação do SQL Server é a do Windows.

## Documentação

| Arquivo | Conteúdo |
|---|---|
| [`docs/decisoes.md`](docs/decisoes.md) | Registro de decisões: alternativas consideradas e motivos, da Fase 1 ao Power BI, e as limitações conhecidas |
| [`docs/regras_qualidade.md`](docs/regras_qualidade.md) | Regras R01 a R56 com evidência, local de execução e tratamento |
| [`docs/modelo_dimensional.md`](docs/modelo_dimensional.md) | Star schema: grão, fato, dimensões e tabelas de controle |
| [`docs/execucao.md`](docs/execucao.md) | Como executar, monitorar, agendar e recuperar o pipeline |
