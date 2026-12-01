# Execução, monitoramento e recuperação do pipeline

Última atualização: 30/11/2026 (Fase 9).

## 1. Pré-requisitos

- SQL Server acessível, com os scripts de `sql/` aplicados (ordem em `docs/decisoes.md`).
- `.env` na raiz, copiado de `.env.example` e ajustado para a sua máquina.
- `.venv` criada com a Python 3.13 e `pip install -r requirements.txt`.
- O CSV do Kaggle em `data/raw/` (o arquivo não é versionado; ver README).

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

## 7. Agendamento (Windows Task Scheduler)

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

## 8. Recuperação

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

## 9. Testes

```powershell
pip install pytest
python -m pytest
```

Os testes não usam o banco: cobrem os logs, a trava de execução, as tentativas de conexão, o fluxo do orquestrador (sucesso, falhas em cada etapa, divergência, execução em andamento, argumentos inválidos, Ctrl+C), o cálculo dos contadores do histórico e a simulação (reprodutibilidade e invariantes). As verificações contra o banco rodam dentro do próprio pipeline.

## 10. Limitações

- A agenda é local: o computador precisa estar ligado e o SQL Server disponível no horário.
- Não há alerta automático (e-mail ou mensagem): a falha fica no log, na tabela e no código de saída do Task Scheduler.
- Cliente que some de um snapshot não é tratado (ver `docs/decisoes.md`).
