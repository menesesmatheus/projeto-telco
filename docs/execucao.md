# Execução, monitoramento e recuperação do pipeline

Última atualização: 06/12/2026 (versão final).

## 1. Pré-requisitos e preparação

- Windows, SQL Server acessível com o SSMS e o ODBC Driver 18 for SQL Server. O pipeline usa autenticação do Windows.
- `.env` na raiz, copiado de `.env.example` e ajustado para a sua máquina (`DB_SERVER`, `DB_NAME`, `DB_DRIVER`).
- `.venv` criada com a Python 3.13 e `pip install -r requirements.txt` (mais `pip install pytest` para os testes).
- O CSV do Kaggle em `data/raw/WA_Fn-UseC_-Telco-Customer-Churn.csv` (o arquivo não é versionado; ver README).
- Os scripts SQL aplicados no SSMS, nesta ordem:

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

A camada analítica (views) é criada depois da primeira carga, conforme a seção 7.

## 2. Como executar

Sempre na raiz do projeto, com a `.venv` ativa:

```powershell
python -m src.orchestration.executar_pipeline                 # arquivo real
python -m src.orchestration.executar_pipeline --simulacao     # inclui snapshots SIMULADOS
python -m src.orchestration.executar_pipeline --forcar --data-referencia 2026-04-30
echo $LASTEXITCODE
```

| Opção | O que faz |
|---|---|
| (nenhuma) | carrega o arquivo real na Staging (se ainda não foi), carrega os lotes pendentes no DW e verifica |
| `--simulacao` | gera (se preciso) e carrega os snapshots **simulados**, que não são dados reais |
| `--forcar --data-referencia AAAA-MM-DD` | recarrega o arquivo real mesmo já carregado, como um novo snapshot. Serve para um extrato novo com o mesmo nome. A data precisa ser posterior à do último lote |

`--data-referencia` só vale com `--forcar`, e `--forcar` exige `--data-referencia`.

## 3. O que o pipeline faz

1. **Trava de execução única:** só uma execução por vez (bloqueio de sessão do SQL Server, liberado sozinho se o processo morrer).
2. **Registro:** abre uma linha em `dw.controle_execucao`.
3. **Staging:** carrega o arquivo como veio, sob um novo lote. Arquivo já carregado vira aviso, não falha.
4. **Simulação (opcional):** carrega os snapshots simulados em ordem cronológica.
5. **DW:** carrega, em ordem cronológica, cada lote pendente (uma transação por lote).
6. **Verificações:** reconciliação de cada lote com o seu arquivo e checagens do histórico.
7. **Fechamento:** liga os lotes à execução e grava status, código de saída, etapa que falhou e contagens.

Qualquer exceção interrompe o fluxo na etapa em que ocorreu: as etapas seguintes não rodam.

## 4. Códigos de saída

| Código | Status registrado | Significado | Ação |
|---|---|---|---|
| `0` | `SUCESSO` | tudo certo | nenhuma |
| `1` | `FALHA` | erro de execução, de conexão ou de uso | ler o log (seção 5) |
| `2` | `DIVERGENCIA` | rodou, mas o DW não bate com o gabarito | investigar antes de usar os dados |
| `3` | (sem registro) | outra execução estava em andamento; esta foi ignorada | normal em agendamento sobreposto |

O código `2` significa que o pipeline funcionou, mas o resultado não é confiável.

## 5. Logs

- **Arquivo:** `logs/pipeline.log`, rotativo (cerca de 1 MB por arquivo, 5 anteriores guardados). A pasta `logs/` não é versionada.
- **Formato:** `data hora | NÍVEL | run_id | mensagem`. O `run_id` (8 caracteres) é o mesmo da coluna `run_id` de `dw.controle_execucao`.
- **Console:** versão resumida. O traceback completo de um erro fica só no arquivo.

Para acompanhar uma execução específica:

```powershell
Select-String -Path logs\pipeline.log -Pattern "a1b2c3d4"
Select-String -Path logs\pipeline.log -Pattern "ERROR|WARNING" | Select-Object -Last 20
```

Se o banco estiver fora do ar, a execução termina com código `1` e o log em arquivo é o único registro.

## 6. Monitoramento no banco

`sql/analytics/02_monitoramento.sql` traz as consultas: últimas execuções, execuções que não terminaram, o que cada execução carregou, lotes da Staging pendentes no DW, falhas de carga e duração média.

## 7. Camada analítica e validação

Depois da primeira carga, no SSMS:

```
sql/analytics/03_vws_base_retencao_real_e_total.sql
sql/analytics/08_views_modelo_estrela.sql
sql/analytics/08_views_resultados.sql
sql/analytics/09_validacao.sql
```

- Os três primeiros criam as views do schema `analytics` (são reexecutáveis, com `CREATE OR ALTER`). Os arquivos `04` a `07` da mesma pasta são as consultas dos Blocos A a D.
- `09_validacao.sql` confere as views contra os valores de referência (7.043 clientes, 1.869 cancelados, receita em risco 139.130,85, as 16 categorias de corte, os segmentos, o modelo estrela e o histórico) e devolve `OK` ou `DIVERGE` por verificação, mais um resumo. Rode o script inteiro de uma vez.
- O grupo F5 pressupõe os 3 lotes (1 real e 2 simulados) carregados com `--simulacao`; sem eles, esse grupo mostra `DIVERGE`.
- As views leem o banco no momento da consulta, então refletem uma carga nova sem ser recriadas. O Power BI, em modo Importação, guarda uma cópia: o dashboard só mostra um lote novo depois de atualizar o modelo (menu Atualizar no Desktop).

## 8. Agendamento (Windows Task Scheduler)

```powershell
.\scripts\agendar_pipeline.ps1 -Hora 06:00
Start-ScheduledTask -TaskName Pipeline_Telco_DW
Get-ScheduledTaskInfo -TaskName Pipeline_Telco_DW
```

- O script usa o Python da `.venv` e define a pasta de trabalho como a raiz do projeto. Sem isso, o Task Scheduler roda de outra pasta e os caminhos quebram.
- A tarefa roda com a sua conta e só com o usuário conectado, porque a autenticação do SQL Server é a do Windows. Para rodar sem login, é preciso informar a senha da conta nas propriedades da tarefa.
- `LastTaskResult` mostra o código de saída: `0` é sucesso; `1`, `2` e `3` seguem a tabela da seção 4.
- `-MultipleInstances IgnoreNew` evita a sobreposição; a trava do pipeline é a segunda proteção.
- Para remover: `Unregister-ScheduledTask -TaskName Pipeline_Telco_DW -Confirm:$false`.

## 9. Recuperação

**Falha na Staging.** O lote fica com status `FALHA` e nenhuma linha entra na tabela de dados. Corrija a causa e rode de novo: a trava só considera lotes com `SUCESSO`.

**Falha na carga do DW.** A transação da procedure é desfeita, e a tentativa fica em `dw.controle_carga` com status `FALHA` e a mensagem. Corrija a causa e rode de novo: o lote continua pendente e será tentado outra vez.

**Lote na Staging que o DW nunca aceitaria** (por exemplo, data fora de `dim_data`), bloqueando as execuções seguintes. Descarte o lote:

```sql
UPDATE stg.controle_lote SET status = 'DESCARTADO' WHERE id_lote = <id>;
DELETE FROM stg.telco_clientes WHERE id_lote = <id>;
```

**Lote já carregado no DW e que precisa ser desfeito.** Não há exclusão cirúrgica: o SCD2 fecha e abre versões em sequência. O caminho seguro é reconstruir o DW a partir da Staging, que preserva o dado original (`sql/migracoes/01_fase8_reset_dw.sql` e recarga).

**Execução que ficou `EM_ANDAMENTO`.** O processo morreu de forma brusca. A trava já foi liberada. Marque a linha para não confundir o monitoramento:

```sql
UPDATE dw.controle_execucao SET status = 'FALHA', data_fim = SYSDATETIME(),
       mensagem_erro = 'encerrada de forma brusca'
WHERE id_execucao = <id> AND status = 'EM_ANDAMENTO';
```

## 10. Novos lotes

**Mais um snapshot simulado.** O pipeline carrega os snapshots já definidos, mas não cria um novo sozinho:

1. Incluir a data em `DATAS_SIMULADAS` (`src/config.py`), posterior ao último lote e dentro de `dim_data` (até 31/12/2027).
2. Incluir um dicionário em `PARAMETROS` (`src/simulation/gerar_snapshots.py`). O gerador usa `zip(DATAS_SIMULADAS, PARAMETROS)`, que trunca em silêncio: se faltar um dos dois, o snapshot não é gerado, sem erro.
3. Apagar `manifesto.json` em `data/processed/simulacao/`, porque o orquestrador só chama o gerador quando o manifesto não existe.
4. Rodar o pipeline com `--simulacao`: os snapshots já carregados aparecem como aviso, e só o novo é carregado.
5. Atualizar o grupo F5 de `sql/analytics/09_validacao.sql` (taxas, número de linhas e versões fechadas), porque o gabarito vale para os 3 lotes atuais.

**Novo extrato real.** O caminho é `--forcar --data-referencia` (seção 2), com a data posterior à do último lote, inclusive os simulados. O pipeline lê sempre o mesmo caminho de arquivo e compara cada lote com o arquivo que o originou; por isso um segundo lote real depois dos simulados exige guardar cada extrato com nome próprio e descartar os lotes simulados antes (seção 9). Essa situação está fora do desenho atual do projeto (`docs/decisoes.md`, seção 11).

## 11. Testes

```powershell
pip install pytest
python -m pytest
```

São 34 testes, que não usam o banco: cobrem os logs, a trava de execução, as tentativas de conexão, o fluxo do orquestrador (sucesso, falhas em cada etapa, divergência, execução em andamento, argumentos inválidos, Ctrl+C), o cálculo dos contadores do histórico e a simulação (reprodutibilidade e invariantes). O teste da simulação é ignorado se o CSV não estiver em `data/raw/`. As verificações contra o banco rodam dentro do próprio pipeline e em `09_validacao.sql`.

## 12. Limitações

- A agenda é local: o computador precisa estar ligado e o SQL Server disponível no horário.
- Não há alerta automático (e-mail ou mensagem): a falha fica no log, na tabela e no código de saída do Task Scheduler.
- Cliente que some de um snapshot não é tratado (`docs/decisoes.md`, 9.12).
- A trava de reexecução compara o nome do arquivo, e não o conteúdo; `--forcar` cobre o caso de extrato novo com o mesmo nome.
- A lista completa de limitações do projeto está na seção 11 de `docs/decisoes.md`.
