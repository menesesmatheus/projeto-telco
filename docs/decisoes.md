# Registro de decisões: Customer Analytics Data Warehouse (Telco)

Formato de cada entrada: **decisão**, **alternativas consideradas**, **motivo**.
Última atualização: 30/11/2026.

---

## 0. Contexto do projeto

**Stakeholder (simulado):** Marina, Diretora de Retenção e Relacionamento de uma operadora de telecom fictícia. *A persona é simulada e deve ser identificada como tal no README.*

**Problema:** a empresa perde clientes, mas não sabe quantos, quais perfis e quanto isso custa em receita. As campanhas de retenção são feitas sem critério, com desconto para quem pede cancelamento, o que é caro e atinge clientes que talvez nem fossem sair. Este projeto constrói um Data Warehouse sobre a base de clientes para medir o churn por clientes e por receita, e para apontar os segmentos onde concentrar o orçamento de retenção do próximo trimestre.

**Decisão que ela toma com este trabalho:** em quais perfis de clientes concentrar o orçamento de retenção e que tipo de ação aplicar a cada um.

**Bom resultado para ela:**
- número de churn confiável e explicável;
- 3 a 5 segmentos com churn alto e relevância financeira, com impacto em receita mensal;
- clareza sobre o que os dados não permitem concluir;
- dashboard que a equipe dela consiga abrir sozinha.

---

## 1. Ambiente

### 1.1 Python 3.13 (e não 3.15)
- **Alternativas:** manter a 3.15 (versão muito nova).
- **Motivo:** bibliotecas como `pandas` e `pyodbc` publicam binários (wheels) por versão do Python; em versões recém-lançadas eles podem não existir, e a compilação no Windows costuma falhar.

### 1.2 Ambiente virtual `.venv` na raiz do projeto
- **Alternativas:** instalar pacotes no Python global.
- **Motivo:** isolamento por projeto, reprodutibilidade e versão do Python fixa. A `.venv` nunca é movida ou copiada (guarda caminhos absolutos); é recriada por comando.
- **Verificação:** `where.exe python` mostra o `python.exe` da `.venv` em primeiro lugar; `sys.executable` no notebook contém `Projeto_Telco_DW\.venv`.

### 1.3 Pasta raiz sem espaços: `Projeto_Telco_DW`
- **Alternativas:** manter `Projeto Telco`.
- **Motivo:** segue o planejamento e evita aspas em todo caminho. Como a `.venv` guarda caminhos absolutos, ela foi recriada após renomear.

### 1.4 `requirements.txt` gerado com `pip freeze`, na raiz
- **Alternativas:** lista manual (`pandas`, `ipykernel`).
- **Motivo:** o `freeze` trava versões exatas, inclusive dependências transitivas, garantindo reprodução fiel. **Desvantagem:** arquivo longo, não distingue o que foi pedido do que veio de carona.
- **Local:** raiz, onde o terminal é aberto e onde quem clona procura.
- **Manutenção:** atualizado ao instalar `sqlalchemy`, `pyodbc` e `python-dotenv`.

### 1.5 Política de execução do PowerShell com escopo `Process`
- O VS Code ativa a `.venv` com `Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned`.
- **Motivo do escopo `Process`:** a mudança vale só para aquela sessão do terminal e desaparece ao fechá-lo. `CurrentUser` persiste para a conta do usuário e `LocalMachine` afeta todos os usuários e exige administrador. Pelo princípio do menor privilégio, o menor escopo que resolve o problema é o mais seguro.

### 1.6 Extensões Python e Jupyter no VS Code
- O seletor de kernel só listou a `.venv` depois de instalar as extensões Python e Jupyter.

### 1.7 Driver ODBC 18 e `TrustServerCertificate=yes`
- **Alternativas:** driver 17 (também instalado, mantido como reserva).
- **Motivo:** o 18 é o mais recente. Ele exige criptografia por padrão, e o servidor local usa certificado autoassinado; por isso `TrustServerCertificate=yes`. Aceitável em desenvolvimento local, **não** em produção.
- **Autenticação:** Windows (`Trusted_Connection=yes`), sem usuário e senha.

---

## 2. Organização do código

### 2.1 Estrutura de pastas
Conforme a seção 3 do planejamento: `data/{raw,processed}`, `notebooks/`, `src/{extraction,transformation,loading,validation,orchestration}`, `sql/{staging,dimensions,facts,procedures,analytics}`, `logs/`, `docs/`.

### 2.2 Regra: notebook para investigar, `src/` para o que vira pipeline
- **Pergunta-guia:** "Isto é uma pergunta que faço aos dados, ou uma regra que o pipeline vai aplicar?"
- **Motivo:** notebooks dependem da ordem de execução e não são agendáveis nem testáveis.

### 2.3 Caminhos com `pathlib`
- **Notebook:** `RAIZ = Path.cwd().parent`. Limitação: só funciona se o notebook rodar de dentro de `notebooks/`.
- **Scripts em `src/`:** `RAIZ = Path(__file__).resolve().parents[2]`. A raiz passa a independer de onde o terminal foi aberto.
- **Descartados:** caminho relativo solto (depende do CWD) e caminho absoluto fixo (quebra em outra máquina).
- **Origem do problema inicial:** o terminal do VS Code abre na pasta aberta no workspace, e a pasta raiz estava um nível acima do esperado.

### 2.4 Execução como módulo
- Os scripts rodam da raiz com `python -m src.loading.carga_staging`. O `-m` torna os imports `from src... import ...` possíveis; o botão ▶ do VS Code pode falhar nesses imports.

### 2.5 Git, dados e notebooks
- **Licença do dataset:** "Data files © Original Authors", sem permissão explícita de redistribuição. O CSV **não** é versionado.
- **`data/processed/`** também é ignorado: é derivado do dataset.
- **Pastas vazias:** mantidas com `.gitkeep` e regra de exceção (`!`) no `.gitignore`. A regra usa `pasta/*` e não `pasta/`, senão a exceção não funciona.
- **`.env`** nunca é versionado; o `.env.example` (sem valores reais) é.
- **Outputs de notebooks:** removidos antes de versionar, porque podem conter linhas do dataset e caminhos da máquina.
- **No README:** link da fonte (Kaggle) e nome esperado do arquivo em `data/raw/`.

### 2.6 Convenção de nomes no DW
- **Decisão:** nomes em português e `snake_case`, singular (`dim_cliente`, `fato_retencao`, `forma_pagamento`). Prefixos `dim_` e `fato_`; chaves substitutas `sk_*`; constraints `pk_`, `fk_`, `uq_`, `ck_` seguidas de tabela e coluna.
- **Motivo:** consistência. A Staging espelha a origem (inglês, CamelCase); a tradução acontece no `INSERT ... SELECT`.

---

## 3. Exploração e preparo (Fases 1 e 3)

Dataset: 7.043 linhas × 21 colunas. Detalhes e evidências em `docs/regras_qualidade.md`.

### 3.1 Achados principais
- `customerID` é único (R01).
- `TotalCharges` tem 11 vazios que o Pandas lê como texto (um único valor não numérico faz a coluna inteira virar texto) e que `isna()` não enxerga. Todos têm `tenure = 0` (R02).
- `No` e `No internet service` / `No phone service` são categorias distintas (R08).
- `SeniorCitizen` é categórica codificada em 0/1; a média é uma proporção (R05).
- `TotalCharges` diverge de `tenure × MonthlyCharges` em 5,4% das linhas (R09).

### 3.2 Tratamento de `TotalCharges` vazio: `NULL`, não 0
- **Alternativas:** substituir por 0.
- **Motivo:** `NULL` diz "ainda não existe total"; `0` diria "o cliente pagou zero", que é falso. O zero também puxaria médias para baixo. O planejamento proíbe substituir por zero automaticamente.
- **Cuidados:** `COUNT(*)` ≠ `COUNT(TotalCharges)`; filtrar com `IS NULL`.

### 3.3 Arquivo preparado em `data/processed/`
- `telco_preparado.csv` guarda o resultado já transformado; `raw` permanece intocado.
- **Conversões:** `TotalCharges` → número; `Churn_flag` = `Churn` mapeado para 1/0, mantendo `Churn` original.
- **Validação:** média de `Churn_flag` = 0,26537 = taxa por contagem; 11 nulos em `TotalCharges`; 22 colunas; original inalterado.
- **Papel:** gabarito de reconciliação, **não** é a entrada da Staging.
- **Pipeline:** `ler_csv_bruto` → `preparar_telco` → `validar_preparo` → `to_csv(index=False)`. `index=False` evita a coluna `Unnamed: 0`.

---

## 4. Staging (Fase 4)

### 4.1 ELT: a Staging recebe o arquivo bruto
- **Alternativa:** carregar o `telco_preparado.csv` (ETL).
- **Motivo:** (1) o processado já perdeu informação (o espaço virou `NaN`); (2) já embute decisões em aberto; (3) com o mesmo dado nos dois lados, o gabarito deixaria de ser independente; (4) o planejamento prevê a limpeza depois da Staging.
- **Quando a alternativa venceria:** volume muito grande ou política que proíba dado sujo no banco.

### 4.2 Banco `Projeto_Telco`, schemas `stg` e `dw`
- **Alternativa:** tudo em `dbo`.
- **Motivo:** schemas separam camadas e permitem permissões diferentes por camada (por exemplo, o Power BI lê só `dw`).

### 4.3 Tudo `VARCHAR(50)` na tabela `stg.telco_clientes`
- **Alternativas:** tipos fiéis ao arquivo (`INT`, `DECIMAL`).
- **Motivo:** a Staging não pode rejeitar dado; rejeitar esconde o problema. `DECIMAL` em `TotalCharges` quebraria nos 11 espaços.
- **Tamanho:** o maior valor (`Bank transfer (automatic)`) tem 25 caracteres; 50 dá folga.
- **Custo:** toda coluna numérica precisa de `TRY_CAST` na passagem para o DW.
- **Sem `PRIMARY KEY` em `customerID`:** uma chave única impediria dois lotes e contradiz o propósito de `id_lote`.
- **Nomes originais preservados**, com `[Partner]` e `[Contract]` entre colchetes por precaução.

### 4.4 Colunas de controle e `stg.controle_lote`
- **Colunas:** `id_lote` (`INT NOT NULL`), `data_carga` (`DATETIME2 NOT NULL DEFAULT SYSDATETIME()`), `arquivo_origem`.
- **Por que `data_carga` tem `DEFAULT` e `id_lote` não:** o banco sabe a hora de agora; só o Python sabe qual execução e qual arquivo.
- **Para que serve:** reexecução controlada, reconciliação por lote, auditoria e base para cargas incrementais (Fase 8).
- **Status:** `EM_ANDAMENTO`, `SUCESSO`, `FALHA`, `DESCARTADO`. O lote é aberto **antes** da carga para deixar rastro se ela quebrar. `DESCARTADO` marca um lote cujas linhas foram apagadas, sem apagar o registro de auditoria.

### 4.5 Trava de reexecução (idempotência)
- **Alternativas:** `TRUNCATE` a cada carga (perde histórico); só filtrar por lote no DW (não impede duplicação silenciosa).
- **Decisão:** trava por arquivo, mais o DW lendo apenas o último lote com `SUCESSO`.
- **Como funciona:** `arquivo_ja_carregado` consulta `controle_lote`; se há lote `SUCESSO` para o arquivo, levanta `ArquivoJaCarregado` (exceção própria, ver 7.6) **antes** de abrir o lote.
- **Por que fora do `try` que marca `FALHA`:** uma carga recusada nunca começou; recusar é uma decisão, não uma falha.
- **Limitação:** compara pelo nome do arquivo. Mesmo nome com conteúdo novo passaria. Melhoria futura: hash (SHA-256).

### 4.6 Configuração em `.env`
- Servidor, banco e driver ficam em `.env` (não versionado). Mesmo com autenticação Windows, o nome do servidor é específico da máquina.

### 4.7 Reconciliação da carga (lote 1)
- 7.043 linhas lidas e carregadas; 7.043 IDs distintos; 11 `TotalCharges = ' '` preservados; Churn: Yes = 1.869, No = 5.174, igual ao Pandas.

---

## 5. Qualidade dos dados (Fase 5)

- As regras R01 a R33, com evidência, local de execução e tratamento, estão em `docs/regras_qualidade.md`.
- Domínios de texto validados (nenhum valor estranho); `tenure` de 0 a 72; `MonthlyCharges` de 18,25 a 118,75; `SeniorCitizen` só 0/1.

---

## 6. Modelagem dimensional (Fase 6)

Desenho completo em `docs/modelo_dimensional.md`.

### 6.1 Processo de negócio e granularidade
- **Processo:** retenção de clientes (quem cancelou e quanto isso custa).
- **Granularidade:** uma linha da fato é um cliente em uma foto (um único momento).
- **Descartado:** "um pagamento por linha". O CSV não tem pagamentos nem datas: a soma de `tenure` daria cerca de 228 mil linhas, contra 7.043 clientes reais.

### 6.2 Fato `fato_retencao`
- **Nome:** `fato_retencao`, por nomear o processo e evitar confusão com `dim_cliente`. A tabela contém toda a base; `churn_flag` marca quem cancelou.
- **Alternativas de nome:** `fato_churn` (pode sugerir "só cancelados") e `fato_cliente_snapshot`.
- **Chave primária:** `(sk_cliente, id_lote_origem)`: um cliente aparece no máximo uma vez por lote. Bloqueia duplicação na reexecução e deixa a porta aberta para várias fotos.
- **Medidas:** `churn_flag` (aditiva), `mensalidade` (aditiva), `total_cobrado` (aditiva, com `NULL` nos 11 clientes de `tenure = 0`), `meses_permanencia` (não aditiva; usar média). Taxas não são guardadas: são razões calculadas na consulta.
- **Valores absolutos preservados:** `meses_permanencia` guarda o `tenure` original; a faixa é só um agrupamento derivado.
- **Chaves estrangeiras `NOT NULL`** para as cinco dimensões, com `FOREIGN KEY`.

### 6.3 Dimensões
| Dimensão | Linhas | Identificação (`UNIQUE`) |
|---|---|---|
| `dim_cliente` | 7.043 versões iniciais (cresce com o histórico, ver seção 9) | `(customer_id, data_inicio)` e uma única versão atual por cliente |
| `dim_contrato` | 3 | `contrato` |
| `dim_pagamento` | 8 | `(fatura_digital, forma_pagamento)` |
| `dim_servico` | 322 | as 9 colunas de serviço |
| `dim_faixa_permanencia` | 4 | `rotulo` e `ordem` |

- **Dimensões por combinação distinta** (3, 8, 322) são menores do que repetir o `customerID` em cada uma e não perdem informação, porque a fato liga cada cliente à sua combinação.
- **A `UNIQUE` nunca inclui a chave substituta:** ela já é única pela `PRIMARY KEY`, e incluí-la tornaria a restrição inútil.
- **Chaves substitutas (`IDENTITY`)** isolam o DW de mudanças na chave natural e permitem o SCD2 da Fase 8.

### 6.4 Faixas de permanência
- **Cortes:** 0–12, 13–24, 25–48 e 49–72 meses. Proposta adotada como premissa, a validar com a Marina. Referência: quartis do dataset (9, 29 e 55 meses).
- **Colunas `meses_min`, `meses_max` e `ordem`:** permitem à fato achar a faixa por intervalo e ao Power BI ordenar sem depender do texto do rótulo.
- **Validação:** cobertura de 0 a 72 sem buraco nem sobreposição, por consulta.

### 6.5 Sem `dim_data` até a Fase 8
- O CSV não tem nenhuma data. Criar a dimensão antes de haver snapshots seria inventar informação.
- Ela foi criada na Fase 8, quando os snapshots (reais e simulados) passaram a ter data de referência (ver 9.6).

### 6.6 Representação de atributos
- **`SeniorCitizen` como 0/1** (`TINYINT` com `CHECK`): compacto; `SUM` conta idosos e a média é a proporção. O rótulo legível é resolvido no Power BI.
- **Categorias "No ..." preservadas em `dim_servico`:** diferenciam "recusou" de "não tinha como contratar" (R08). Para contar recusas, filtrar `= 'No'`, nunca `<> 'Yes'`.

### 6.7 Mudança prevista para a Fase 8 (realizada: ver seção 9)
- A `UNIQUE (customer_id)` está certa com uma foto só. O SCD2 guarda várias versões do mesmo cliente; a restrição será trocada por um índice único filtrado (uma versão atual por cliente), com colunas de vigência (`data_inicio`, `data_fim`, indicador de versão atual).
- A chave primária da fato passará a incluir a chave da data quando `dim_data` existir.

---

## 7. Carga do DW (Fase 7)

### 7.1 Padrão das cargas de dimensão
- `INSERT ... SELECT DISTINCT` a partir da Staging, filtrando o **último lote com `SUCESSO`**, com `NOT EXISTS` comparando todas as colunas da `UNIQUE`.
- **Por que `NOT EXISTS` se há `UNIQUE`:** a `UNIQUE` é a proteção (o banco recusa a duplicata e dá erro); o `NOT EXISTS` é o comportamento desejado (o script nem tenta inserir o que existe). Sem ele, a segunda execução falharia.
- **Valor novo na origem:** é inserido e ganha chave nova. Bom para valor legítimo, risco para erro de digitação; por isso a validação de domínio (R04) precisa rodar antes.
- **Limitação:** a carga não atualiza atributos de um cliente existente. Isso é o SCD (Fase 8).

### 7.2 Carga da fato
- **`LEFT JOIN` nas dimensões, e não `INNER JOIN`:** com `INNER JOIN`, um cliente sem par sumiria em silêncio; com `LEFT JOIN`, a chave vem `NULL`, viola o `NOT NULL` e a carga falha alto.
- **`total_cobrado`:** `NULLIF(LTRIM(RTRIM(...)), '')` antes do `TRY_CAST`, tornando a regra R02 explícita.
- **Proteção:** `THROW` se não houver lote `SUCESSO`; `NOT EXISTS` na chave `(sk_cliente, id_lote_origem)` para a carga ser reexecutável.

### 7.3 Ordem de carga e limpeza
- **Carga:** as cinco dimensões primeiro, a fato por último (a fato referencia as dimensões).
- **Limpeza:** ordem inversa (fato, depois dimensões). Com `FOREIGN KEY`, o `TRUNCATE` é recusado nas tabelas referenciadas, mesmo vazias; usar `DELETE`. O `DELETE` não zera o `IDENTITY`.
- A orquestração da Fase 9 precisa respeitar essa ordem.

### 7.4 Reconciliação Staging × DW
- Fato: 7.043 linhas; 1.869 cancelados; receita total 456.116,60; receita dos cancelados 139.130,85; 11 `total_cobrado` nulos; taxa por clientes 26,54%; taxa por receita 30,50%. Todos iguais ao gabarito do Pandas.
- Dimensões: 3, 8, 4, 322 e 7.043 linhas, estáveis em duas execuções; reconciliação por `LEFT JOIN` igual a 0 em todas; granularidade da fato sem repetições.

### 7.5 Procedure `dw.sp_carregar_dw`: carga atômica
> Versão da Fase 7. Na Fase 8 a procedure passou a receber `@id_lote` e a tratar histórico (seção 9.8). Os princípios abaixo (transação única, `THROW;`, lacunas de `IDENTITY`) continuam valendo.
- **Decisão:** uma procedure com as seis cargas (cinco dimensões e a fato) dentro de uma transação, com `BEGIN TRY` / `BEGIN CATCH`, `ROLLBACK` e `THROW;`.
- **Alternativa:** uma procedure por tabela mais uma coordenadora. **Motivo da escolha:** uma transação precisa envolver todas as cargas, e a ordem fica garantida em um lugar. O custo (não reexecutar uma tabela isolada) é pequeno, porque cada bloco tem `NOT EXISTS`.
- **`SET XACT_ABORT ON`:** o SQL Server marca a transação como perdida ao primeiro erro de execução.
- **`THROW;` sem argumentos:** repropaga o erro original. Sem ele, a procedure terminaria "com sucesso" depois do `ROLLBACK` e o Python não saberia da falha.
- **Checagem de lote fora do `TRY`:** se não há lote `SUCESSO`, nenhuma transação foi aberta, e não há nada a desfazer.
- **Resumo:** a procedure devolve uma linha com o lote e as linhas inseridas por tabela (`@@ROWCOUNT`), que o Python usa no log.
- **Lacunas no `IDENTITY`:** o `ROLLBACK` desfaz as linhas, mas não devolve os números das chaves substitutas. Depois de uma falha, a numeração continua de um valor mais alto. É esperado e inofensivo, porque a chave não tem significado de negócio.
- **Testes:** (1) com o DW limpo, a primeira execução insere 3, 8, 4, 322, 7.043 e 7.043 linhas e a segunda insere 0 em tudo; (2) com uma restrição impossível adicionada à fato, a carga falha depois de as dimensões entrarem e as cinco tabelas voltam a 0 linhas.

### 7.6 Orquestração em Python (`src/orchestration/executar_pipeline.py`)
- **Fluxo:** `carregar_staging` → `carregar_dw` (`EXEC dw.sp_carregar_dw`) → `reconciliar`. Cada etapa é uma função em módulo próprio; o orquestrador decide a ordem e o que fazer em falha, o que permite testar por partes.
- **Duas transações na chamada:** o driver abre uma transação e a procedure abre outra (`@@TRANCOUNT` chega a 2). O `COMMIT` interno só decrementa o contador; quem confirma é o `with engine.begin()` ao sair, e o `ROLLBACK` do `CATCH` desfaz tudo de uma vez.
- **Arquivo já carregado (opção B):** é um aviso e não uma falha; o pipeline segue para o DW.
  - **Alternativas:** (A) parar com erro; (C) parâmetro `--forcar`.
  - **Motivo:** o DW é idempotente (`NOT EXISTS` e a chave da fato fazem a segunda execução inserir 0 linhas), então o pipeline pode rodar em horário fixo, com ou sem arquivo novo.
  - **Custo:** sem arquivo novo, o pipeline "passa" sem fazer nada de novo; por isso o aviso é impresso e, na Fase 9, vai para o log.
- **Exceção própria `ArquivoJaCarregado`:** capturar `ValueError` seria largo demais, porque esse erro surge por outros motivos e um defeito real seria tratado como "já carregado".
- **Códigos de saída (contrato com a automação):** `0` tudo certo; `1` erro de execução (conexão, leitura, procedure); `2` o pipeline rodou, mas o DW não bate com o gabarito. Nenhuma falha é engolida: a mensagem vai para o erro padrão e o código é diferente de zero.
- **Cenários testados:** (1) estado atual: aviso de arquivo já carregado, procedure com tudo 0, reconciliação `OK`, código 0; (2) DW limpo: repovoado e reconciliado, código 0; (3) `DB_NAME` inexistente no `.env`: mensagem de erro e código 1.

### 7.7 Reconciliação automática (`src/validation/reconciliacao.py`)
- **Gabarito independente:** as métricas do Pandas (CSV bruto, por `ler_csv_bruto` e `preparar_telco`) são comparadas com as do DW (SQL). Comparar com a Staging seria mais fraco: Staging e DW passam pelo mesmo SQL e herdariam o mesmo erro de regra.
- **Métricas:** linhas (7.043), cancelados (1.869), receita total (456.116,60), receita dos cancelados (139.130,85) e `total_cobrado` nulos (11). Todas `OK`.
- **`round(float(...), 2)`:** o SQL devolve `Decimal` (exato) e o Pandas devolve `float` (binário). Somar milhares de floats acumula ruído de arredondamento, e um `==` direto falharia mesmo com os dois lados certos. Compara-se até os centavos.
- **Divergência é falha:** qualquer métrica `DIVERGENTE` encerra o pipeline com código 2.
- **Escopo do DW:** a consulta olha só o último lote com `SUCESSO`, para a reconciliação não somar lotes antigos quando existirem.

---

## 8. Definições de negócio e primeiros resultados

### 8.1 Definição técnica de churn
- Coluna `Churn`, valores `Yes` / `No`. `Yes` = cliente cancelou.
- **O que a coluna não diz:** quando saiu, por que saiu, nem a periodicidade da taxa.

### 8.2 Fórmulas de taxa de churn
- **Por clientes:** 1.869 / 7.043 = **26,5%**.
- **Por receita mensal** (`MonthlyCharges`): 139.130,85 / 456.116,60 = **30,5%**.
- **Leitura:** quem cancelou pagava em média mais (≈ 74,4) que quem ficou (≈ 61,3). As duas visões serão mantidas nos dashboards.
- **Cuidado:** são percentuais sobre a base na foto, não taxa mensal nem anual.

### 8.3 Hipótese da Marina: contratos mensais cancelam mais (confirmada)
| Contrato | Clientes | Taxa por clientes | Taxa por receita |
|---|---|---|---|
| Month-to-month | 3.875 | 42,7% | 47,0% |
| One year | 1.473 | 11,3% | 14,7% |
| Two year | 1.695 | 2,8% | 4,0% |

- **Ressalva:** contrato e tempo de casa andam juntos (`tenure` médio: 18, 42 e 57 meses). O dataset não separa os dois efeitos, então não sustenta a conclusão de que migrar o cliente para contrato anual reduziria o churn.

### 8.4 Granularidade da fonte e limitação de data
- **Uma linha = um cliente em um único momento** (foto), com a marcação de quem já cancelou.
- Sem data: não há série temporal, periodicidade da taxa nem coortes reais. `tenure` dá uma noção indireta de tempo.
- Histórico (SCD2) e cargas incrementais serão **simulados e identificados como simulação**.

### 8.5 O que será comunicado à Marina
Os dados mostram quem cancelou e as características desses clientes, mas não quando nem por quê. Por isso o projeto entrega comparações entre segmentos (contrato, permanência, pagamento, serviços), e não tendência ao longo do tempo. Os percentuais descrevem a base nesta foto e não podem ser lidos como taxa mensal ou anual. Associações, como a do contrato mensal, indicam onde olhar, mas não provam causa. Essas ressalvas aparecerão no dashboard e no README, ao lado de cada número.

---

## 9. Histórico e cargas incrementais (Fase 8)

### 9.1 Full Load e Incremental Load
- **Full Load:** a primeira carga bem-sucedida do DW (o lote real, 7.043 clientes). Registrada em `dw.controle_carga` com `tipo_carga = 'FULL'`.
- **Incremental Load:** as cargas seguintes. A Staging recebe um snapshot completo (o extrato da fonte é sempre inteiro), mas o DW só aplica o que mudou: dimensões inserem combinações novas, `dim_cliente` detecta clientes novos e alterados, e a fato ganha uma linha por cliente por snapshot.
- **Regra do tipo:** `FULL` se ainda não existe carga com sucesso; `INCREMENTAL` caso contrário.

### 9.2 Snapshots simulados, identificados como simulação
- **Por quê:** o dataset é uma foto única. Sem outros momentos, não há como demonstrar SCD nem carga incremental.
- **Como:** `src/simulation/gerar_snapshots.py` gera dois snapshots (28/02/2026 e 31/03/2026) a partir do dataset, com mudanças controladas e semente fixa (reprodutível). Mudanças: novos cancelamentos, +1 mês de permanência, mudança de idoso/parceiro/dependentes (SCD2), correção de gênero (SCD1), migração de contrato mensal para anual e clientes novos.
- **Identificação (três camadas):** arquivos com prefixo `telco_snapshot_sim_`; clientes novos com ID `SIM-S<n>-<seq>`; `simulado = 1` em `stg.controle_lote` e `dw.controle_carga`. O `manifesto.json` traz o aviso "DADOS SIMULADOS".
- **Onde ficam:** `data/processed/simulacao/`, ignorado pelo Git (derivado do dataset sem licença de redistribuição). O gerador é versionado.
- **Simplificações assumidas:** `tenure` limitado a 72 (teto das faixas); clientes que cancelam permanecem na base com `Churn = Yes`; nenhum cliente deixa de aparecer entre snapshots.

### 9.3 Data de referência do lote real
- O dataset não informa data. O projeto **atribui** 31/01/2026 ao lote real (`src/config.py`), para ele ocupar um lugar na linha do tempo. A data é uma premissa, e o lote continua marcado como real (`simulado = 0`).

### 9.4 Tipo de SCD por atributo
| Atributo | Tipo | Motivo |
|---|---|---|
| `genero` | Tipo 1 (sobrescreve) | uma mudança é correção de cadastro, não um fato da vida; guardar histórico perpetuaria o erro |
| `idoso`, `parceiro`, `dependentes` | Tipo 2 (nova versão) | mudanças reais; a análise precisa saber como o cliente era na época |
- O Tipo 1 atualiza **todas** as versões do cliente, para o histórico não ficar com valores diferentes de um dado que foi corrigido.
- Atributos de contrato e pagamento não são versionados na `dim_cliente`: a mudança aparece na fato, que aponta para outra linha de `dim_contrato` ou `dim_pagamento` no snapshot seguinte.

### 9.5 `dim_cliente` versionada
- **Colunas novas:** `data_inicio`, `data_fim`, `versao_atual`, `id_lote_origem`.
- **Vigência:** intervalo fechado no início e aberto no fim, `[data_inicio, data_fim)`. A versão atual tem `data_fim = 9999-12-31`. Com esse intervalo, a busca é `data >= inicio AND data < fim` e as vigências se encaixam sem sobreposição.
- **Restrições:** `UNIQUE (customer_id, data_inicio)`; índice único filtrado (`WHERE versao_atual = 1`) garante uma única versão atual por cliente; `CHECK (data_fim > data_inicio)`; `CHECK` ligando `versao_atual` a `data_fim`.
- **Substitui** a `UNIQUE (customer_id)` da Fase 6, como previsto.

### 9.6 `dim_data`
- Uma linha por dia, de 01/01/2026 a 31/12/2027 (730 linhas). `sk_data` no formato `yyyymmdd`.
- **Exceção à chave substituta sem significado:** a chave da data é legível, ordenável e estável. Nomes de mês escritos com `CHOOSE`, para não depender do idioma do servidor.

### 9.7 `fato_retencao` v2
- **Grão:** um cliente (versão vigente) em um snapshot (data). Nova chave `sk_data` e chave primária `(sk_cliente, sk_data)`.
- **Ligação com `dim_cliente`:** por `customer_id` e pela vigência na data do snapshot, para a fato guardar a versão que valia **naquele momento**.
- `id_lote_origem` permanece como rastreabilidade, mas deixou de fazer parte da chave: o lote é um acidente da carga, a data é o que identifica o snapshot.

### 9.8 `dw.controle_carga` e procedure por lote
- **`dw.controle_carga`:** uma linha por tentativa de carga (lote, tipo, data, simulado, contadores, status, mensagem de erro). Índice único filtrado permite **um** `SUCESSO` por lote, o que impede carregar o mesmo lote duas vezes.
- **`sp_carregar_dw(@id_lote)`:** carrega um lote por chamada. O Python lista os lotes pendentes (Staging com sucesso e sem carga no DW) em ordem cronológica e chama a procedure para cada um.
- **Erros da procedure:** 50001 (lote inexistente ou sem data), 50002 (já carregado), 50003 (fora de ordem cronológica), 50004 (data fora de `dim_data`). A ordem cronológica é obrigatória, porque o SCD2 fecha e abre versões em sequência.
- **Registro de falha:** o `ROLLBACK` desfaz o registro de sucesso junto com a carga, então a falha é registrada pelo Python (`registrar_falha`) em `dw.controle_carga`, com a mensagem.
- **Contadores:** clientes novos (versões inseridas menos versões fechadas), clientes com SCD1 (distintos) e versões fechadas por SCD2.

### 9.9 Migração por reconstrução
- A fato e `dim_cliente` mudam de estrutura. Como o DW é derivado da Staging (ELT), a migração descarta essas duas tabelas (e `controle_carga`) e recarrega os lotes. As outras dimensões ficam. O script é reexecutável (`DROP ... IF EXISTS`). A Staging, intacta, é o que torna isso seguro.

### 9.10 Verificações do histórico (`src/validation/historico.py`)
- **Contadores independentes:** os contadores de cada carga (novos, SCD1, SCD2, linhas) são comparados com os obtidos **comparando os arquivos** snapshot contra snapshot. É um caminho independente da procedure, na mesma lógica da reconciliação com o Pandas.
- **Estrutura:** uma versão atual por cliente; vigências sem buraco nem sobreposição; fato apontando para versão vigente na data; linhas da fato por lote iguais às da Staging; simulação identificável.
- **Reexecução:** recarregar um lote já carregado é recusado e não altera a fato.

### 9.11 Orquestração
- `python -m src.orchestration.executar_pipeline` roda o arquivo real; com `--simulacao` inclui os snapshots simulados. As verificações rodam sempre; qualquer divergência encerra com código 2.

### 9.12 Limitações conhecidas
- Cliente que desaparece de um snapshot não é tratado (a carga não encerra a vigência nem registra cancelamento).
- O gerador usa números aleatórios com semente fixa. As contagens (novos, SCD1, SCD2, linhas) dependem só dos parâmetros; quais clientes são sorteados, e portanto receitas e cancelados por snapshot, podem variar com a versão do NumPy. Por isso as verificações comparam cada lote com o seu próprio arquivo.
- Os resultados sobre os lotes simulados demonstram a técnica e **não** são conclusões sobre clientes reais.

---

## 10. Automação e monitoramento (Fase 9)

Instruções de uso em `docs/execucao.md`.

### 10.1 Logs: arquivo rotativo, com o id da execução em cada linha
- **Decisão:** `logs/pipeline.log` rotativo (cerca de 1 MB, 5 anteriores), formato `data | nível | run_id | mensagem`, mais um console resumido.
- **Alternativa:** um arquivo por execução. **Motivo da escolha:** um único arquivo rotativo não exige rotina de limpeza, e o `run_id` em cada linha permite isolar uma execução com `Select-String`.
- **Traceback só no arquivo:** o console mostra a mensagem curta; o detalhe técnico fica no log.
- **O log é o último recurso:** se o banco estiver fora do ar, é o único registro da execução.
- `print()` deu lugar ao módulo `logging`, que dá níveis, carimbo de tempo, rotação e destino configurável.

### 10.2 Configurações centralizadas em `src/config.py`
- Datas de referência, pastas, parâmetros de log, tentativas de conexão, nome da trava e códigos de saída. O que muda de ambiente continua no `.env` (servidor, banco, driver).

### 10.3 Histórico de execuções: `dw.controle_execucao`
- **Uma linha por execução:** modo, `forcar`, início, fim, status, código de saída, etapa que falhou, mensagem, contagens (lotes na Staging, lotes no DW, linhas da fato, verificações e falhas), usuário, máquina e arquivo de log.
- **`run_id`** liga a linha da tabela às linhas do log.
- **Vínculo com os lotes:** `stg.controle_lote` e `dw.controle_carga` ganharam `id_execucao`, preenchido ao fim da execução para todos os lotes criados desde o início dela (inclusive os que falharam). O vínculo é "soft", sem `FOREIGN KEY`, para não travar a manutenção das tabelas de controle.
- **Status:** `EM_ANDAMENTO`, `SUCESSO`, `FALHA` e `DIVERGENCIA` (rodou, mas uma verificação falhou).

### 10.4 Falha crítica interrompe o fluxo
- Cada etapa roda dentro de um bloco que registra qual era (`STAGING`, `SIMULACAO`, `DW`, `VERIFICACAO`). Qualquer exceção encerra o fluxo e as etapas seguintes não rodam.
- **Registrar o fim não pode esconder o resultado:** se a gravação do fechamento falhar, o erro é logado e o código de saída original é mantido.
- **Ctrl+C** registra a interrupção (`INTERRUPCAO`) e propaga.

### 10.5 Execução única: bloqueio de sessão do SQL Server
- **Decisão:** `sp_getapplock` com dono `Session`, mantido numa conexão durante toda a execução.
- **Alternativas:** arquivo de trava (fica preso se o processo morrer) e linha de status `EM_ANDAMENTO` (exige limite de tempo para saber se está viva).
- **Motivo:** se o processo morrer, a conexão cai e o bloqueio desaparece sozinho. O bloqueio é liberado explicitamente ao final, porque a conexão volta ao pool.
- Segunda execução simultânea sai com código 3, sem registro e sem tocar nos dados.

### 10.6 Tentativas na conexão
- Três tentativas, com espera de 5 segundos, apenas ao abrir a conexão da trava. O resto da execução falha rápido: repetir uma carga no meio do caminho esconderia problemas.

### 10.7 Códigos de saída (contrato com o Task Scheduler)
- `0` sucesso; `1` erro; `2` divergência; `3` já em execução. Erros de uso (argumentos inválidos) também saem com `1`, para não colidir com o `2` que o `argparse` usaria por padrão.

### 10.8 Opção C: `--forcar --data-referencia`
- **Para que serve:** carregar um extrato novo com o mesmo nome do arquivo já carregado. Era a limitação da trava por nome de arquivo (4.5).
- **Regras:** `--forcar` exige `--data-referencia` e vice-versa. A data precisa ser posterior à do último lote.
- **Validação de data na Staging:** a Staging passou a recusar, em qualquer carga, um lote com data de referência igual ou anterior à do último lote com sucesso. Antes, um lote assim entrava na Staging e o DW o recusava para sempre, bloqueando as execuções seguintes.

### 10.9 Agendamento: Windows Task Scheduler
- `scripts/agendar_pipeline.ps1` registra a tarefa com o Python da `.venv` e a **pasta de trabalho na raiz** do projeto. É o mesmo problema de diretório de trabalho do início do projeto: o Task Scheduler roda de outra pasta.
- Roda com a conta do usuário e só com ele conectado, porque a autenticação é a do Windows.
- `-MultipleInstances IgnoreNew` e a trava são duas camadas contra sobreposição.
- **Limitação:** a agenda é local e não há alerta ativo (e-mail ou mensagem). A falha aparece no log, na tabela e em `LastTaskResult`.

### 10.10 Testes automatizados
- 34 testes com `pytest`, sem acesso ao banco: logs, trava, tentativas, fluxo do orquestrador (sucesso, falha em cada etapa, divergência, execução em andamento, argumentos, Ctrl+C), contadores do histórico e simulação.
- O teste do aviso de arquivo já carregado foi validado por mutação: trocar a exceção tratada faz o teste falhar.
- As verificações contra o banco continuam sendo as do próprio pipeline (reconciliação e histórico).

---

## 11. Pendências

- [ ] Tratar cliente que desaparece do snapshot (encerrar vigência).
- [ ] Alerta ativo de falha (e-mail ou mensagem); hoje a falha fica no log, na tabela e no código de saída.
- [ ] Fase 10: consultas analíticas em SQL (churn, retenção e receita) e views.
- [ ] Implementar a validação de domínio (R04) em `src/validation/` para rodar antes da carga.
- [ ] Confirmar o padrão "No internet service" nas 6 colunas de internet (R08).
- [ ] Revisar a quarta checagem de `validar_preparo` (comparar linha a linha, regra R02).
- [ ] Criar `docs/pandas_receitas.md`.
- [ ] Escrever o README.
