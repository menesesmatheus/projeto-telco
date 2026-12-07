# Registro de decisões: Customer Analytics Data Warehouse (Telco)

Formato de cada entrada: **decisão**, **alternativas consideradas**, **motivo**.
Última atualização: 06/12/2026.
Estado: **projeto concluído** (Fases 1 a 12). As limitações conhecidas estão consolidadas na seção 11.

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
Conforme a seção 3 do planejamento: `data/{raw,processed}`, `notebooks/`, `src/{extraction,transformation,loading,validation,orchestration}`, `sql/{staging,dimensions,facts,procedures,analytics}`, `logs/`, `docs/`. Acrescentadas ao longo do projeto: `src/simulation/` (Fase 8), `sql/migracoes/` (Fase 8), `scripts/` (Fase 9), `tests/` (Fase 9) e `PBI/` (Fase 11: o arquivo `.pbix` do dashboard e o PDF do relatório).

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
- **Licença do dataset:** "Data files © Original Authors", sem permissão explícita de redistribuição. O CSV **não** é versionado, e quem clona o repositório baixa o arquivo no Kaggle.
- **`data/processed/`** também é ignorado: é derivado do dataset.
- **Pastas vazias:** mantidas com `.gitkeep` e regra de exceção (`!`) no `.gitignore`. A regra usa `pasta/*` e não `pasta/`, senão a exceção não funciona.
- **`.env`** nunca é versionado; o `.env.example` (sem valores reais) é.
- **Outputs de notebooks:** removidos antes de versionar, porque podem conter linhas do dataset e caminhos da máquina.
- **No README:** link da fonte (Kaggle) e nome esperado do arquivo em `data/raw/`.
- **Exceção deliberada: o `.pbix`.** O arquivo do dashboard embute uma cópia dos dados importados. Por decisão do autor, ele é publicado junto com o PDF do relatório, porque é a entrega do dashboard. O risco e as medidas estão em 13.8.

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
- **Motivo:** schemas separam camadas e permitem permissões diferentes por camada. Na Fase 10 foi criado o schema `analytics` para as views, e o Power BI lê **somente** `analytics`, nunca `dw` nem `stg` (ver 12.8 e 13).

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
- **Limitação:** compara pelo nome do arquivo. Mesmo nome com conteúdo novo passaria (a opção `--forcar` existe justamente para esse caso, ver 10.8). Melhoria possível: hash (SHA-256).

### 4.6 Configuração em `.env`
- Servidor, banco e driver ficam em `.env` (não versionado). Mesmo com autenticação Windows, o nome do servidor é específico da máquina.

### 4.7 Reconciliação da carga (lote 1)
- 7.043 linhas lidas e carregadas; 7.043 IDs distintos; 11 `TotalCharges = ' '` preservados; Churn: Yes = 1.869, No = 5.174, igual ao Pandas.

---

## 5. Qualidade dos dados (Fase 5)

- As regras R01 a R56, com evidência, local de execução e tratamento, estão em `docs/regras_qualidade.md`.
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
- **Chave primária:** `(sk_cliente, id_lote_origem)`: um cliente aparece no máximo uma vez por lote. Bloqueia duplicação na reexecução e deixa a porta aberta para várias fotos. (Na Fase 8 a chave passou a ser `(sk_cliente, sk_data)`, ver 9.7.)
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
- **Cortes:** 0–12, 13–24, 25–48 e 49–72 meses. Adotados como premissa de projeto, sem validação com um stakeholder real (a Marina é simulada). Referência: quartis do dataset (9, 29 e 55 meses).
- **Colunas `meses_min`, `meses_max` e `ordem`:** permitem à fato achar a faixa por intervalo e ao Power BI ordenar sem depender do texto do rótulo.
- **Validação:** cobertura de 0 a 72 sem buraco nem sobreposição, por consulta.

### 6.5 Sem `dim_data` até a Fase 8
- O CSV não tem nenhuma data. Criar a dimensão antes de haver snapshots seria inventar informação.
- Ela foi criada na Fase 8, quando os snapshots (reais e simulados) passaram a ter data de referência (ver 9.6).

### 6.6 Representação de atributos
- **`SeniorCitizen` como 0/1** (`TINYINT` com `CHECK`): compacto; `SUM` conta idosos e a média é a proporção. O rótulo legível é resolvido no consumo (a view `vw_dim_cliente` já traz `idoso_rotulo`, ver 12.8).
- **Categorias "No ..." preservadas em `dim_servico`:** diferenciam "recusou" de "não tinha como contratar" (R08). Para contar recusas, filtrar `= 'No'`, nunca `<> 'Yes'`.

### 6.7 Mudança prevista para a Fase 8 (realizada: ver seção 9)
- A `UNIQUE (customer_id)` está certa com uma foto só. O SCD2 guarda várias versões do mesmo cliente; a restrição foi trocada por um índice único filtrado (uma versão atual por cliente), com colunas de vigência (`data_inicio`, `data_fim`, indicador de versão atual).
- A chave primária da fato passou a incluir a chave da data quando a `dim_data` passou a existir.

---

## 7. Carga do DW (Fase 7)

### 7.1 Padrão das cargas de dimensão
- `INSERT ... SELECT DISTINCT` a partir da Staging, filtrando o **último lote com `SUCESSO`**, com `NOT EXISTS` comparando todas as colunas da `UNIQUE`.
- **Por que `NOT EXISTS` se há `UNIQUE`:** a `UNIQUE` é a proteção (o banco recusa a duplicata e dá erro); o `NOT EXISTS` é o comportamento desejado (o script nem tenta inserir o que existe). Sem ele, a segunda execução falharia.
- **Valor novo na origem:** é inserido e ganha chave nova. Bom para valor legítimo, risco para erro de digitação (R04).
- **Limitação:** a carga das dimensões simples não atualiza atributos de um cliente existente. Isso é o SCD, tratado na Fase 8 para `dim_cliente`.

### 7.2 Carga da fato
- **`LEFT JOIN` nas dimensões, e não `INNER JOIN`:** com `INNER JOIN`, um cliente sem par sumiria em silêncio; com `LEFT JOIN`, a chave vem `NULL`, viola o `NOT NULL` e a carga falha alto.
- **`total_cobrado`:** `NULLIF(LTRIM(RTRIM(...)), '')` antes do `TRY_CAST`, tornando a regra R02 explícita.
- **Proteção:** `THROW` se não houver lote `SUCESSO`; `NOT EXISTS` na chave da fato para a carga ser reexecutável.

### 7.3 Ordem de carga e limpeza
- **Carga:** as cinco dimensões primeiro, a fato por último (a fato referencia as dimensões).
- **Limpeza:** ordem inversa (fato, depois dimensões). Com `FOREIGN KEY`, o `TRUNCATE` é recusado nas tabelas referenciadas, mesmo vazias; usar `DELETE`. O `DELETE` não zera o `IDENTITY`.
- A orquestração da Fase 9 respeita essa ordem.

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
  - **Custo:** sem arquivo novo, o pipeline "passa" sem fazer nada de novo; por isso o aviso é impresso e vai para o log.
- **Exceção própria `ArquivoJaCarregado`:** capturar `ValueError` seria largo demais, porque esse erro surge por outros motivos e um defeito real seria tratado como "já carregado".
- **Códigos de saída (contrato com a automação):** `0` tudo certo; `1` erro de execução (conexão, leitura, procedure); `2` o pipeline rodou, mas o DW não bate com o gabarito. Nenhuma falha é engolida: a mensagem vai para o erro padrão e o código é diferente de zero.
- **Cenários testados:** (1) estado atual: aviso de arquivo já carregado, procedure com tudo 0, reconciliação `OK`, código 0; (2) DW limpo: repovoado e reconciliado, código 0; (3) `DB_NAME` inexistente no `.env`: mensagem de erro e código 1.

### 7.7 Reconciliação automática (`src/validation/reconciliacao.py`)
- **Gabarito independente:** as métricas do Pandas (CSV bruto, por `ler_csv_bruto` e `preparar_telco`) são comparadas com as do DW (SQL). Comparar com a Staging seria mais fraco: Staging e DW passam pelo mesmo SQL e herdariam o mesmo erro de regra.
- **Métricas:** linhas (7.043), cancelados (1.869), receita total (456.116,60), receita dos cancelados (139.130,85) e `total_cobrado` nulos (11). Todas `OK`.
- **`round(float(...), 2)`:** o SQL devolve `Decimal` (exato) e o Pandas devolve `float` (binário). Somar milhares de floats acumula ruído de arredondamento, e um `==` direto falharia mesmo com os dois lados certos. Compara-se até os centavos.
- **Divergência é falha:** qualquer métrica `DIVERGENTE` encerra o pipeline com código 2.
- **Escopo do DW:** desde a Fase 8, cada lote é reconciliado com o seu próprio arquivo (ver 9.10).

---

## 8. Definições de negócio e primeiros resultados

### 8.1 Definição técnica de churn
- Coluna `Churn`, valores `Yes` / `No`. `Yes` = cliente cancelou.
- **O que a coluna não diz:** quando saiu, por que saiu, nem a periodicidade da taxa.

### 8.2 Fórmulas de taxa de churn
- **Por clientes:** 1.869 / 7.043 = **26,5%**.
- **Por receita mensal** (`MonthlyCharges`): 139.130,85 / 456.116,60 = **30,5%**.
- **Leitura:** quem cancelou pagava em média mais (≈ 74,4) que quem ficou (≈ 61,3). As duas visões são mantidas nos dashboards.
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
- Histórico (SCD2) e cargas incrementais são **simulados e identificados como simulação**.

### 8.5 O que é comunicado à Marina
Os dados mostram quem cancelou e as características desses clientes, mas não quando nem por quê. Por isso o projeto entrega comparações entre segmentos (contrato, permanência, pagamento, serviços), e não tendência ao longo do tempo. Os percentuais descrevem a base nesta foto e não podem ser lidos como taxa mensal ou anual. Associações, como a do contrato mensal, indicam onde olhar, mas não provam causa. Essas ressalvas aparecem no rodapé de cada página do dashboard (13.5) e no README.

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

## 11. Limitações conhecidas e fora de escopo

O projeto está concluído. Estas são as fronteiras do que ele entrega, registradas para que ninguém leia o resultado além do que ele sustenta.

**Dados e análise**
- O dataset é uma foto única, sem datas: não há série temporal, taxa mensal ou anual, nem coortes reais (8.4). Quando e por que o cliente saiu não está nos dados.
- Os resultados são associações. Contrato e tempo de casa andam juntos (8.3), e o dataset não separa os dois efeitos; nada aqui prova causa.
- O histórico (SCD2) e os snapshots seguintes ao primeiro são **simulados** (9.2). Demonstram a técnica, e a tendência de alta do churn vem dos parâmetros da simulação, não de clientes reais (12.7).
- As faixas de permanência e os limites das regras de classificação, de relevância e de Pareto são premissas de projeto, sem validação com um stakeholder real, porque a Marina é uma persona simulada (6.4, 12.4 e 12.5).
- A moeda do dataset não é informada; os valores aparecem sem símbolo (13.4).

**Pipeline**
- Cliente que desaparece de um snapshot não é tratado (9.12).
- A trava de reexecução compara o nome do arquivo, e não o conteúdo; a opção `--forcar` cobre o caso de extrato novo com o mesmo nome (4.5 e 10.8).
- O pipeline foi desenhado para um lote real e snapshots simulados. Carregar um segundo lote real depois dos simulados exigiria guardar cada extrato com nome próprio e descartar os lotes simulados, porque o SCD2 compararia o extrato real com o estado já alterado pela simulação.
- Não há alerta ativo de falha: ela fica no log, na tabela de execuções e no código de saída (10.9). A agenda é local e depende de a máquina estar ligada.
- A validação de domínio das colunas categóricas (R04) foi feita por consulta; não é uma etapa automática antes da carga. O padrão "No internet service" foi confirmado em `OnlineSecurity` e `StreamingTV`; as demais colunas de internet seguem a mesma lógica, mas não foram conferidas uma a uma (R08).
- A quarta checagem de `validar_preparo` compara contagens (11 e 11), e a regra R02 exigiria comparar linha a linha. A regra vale nos dados atuais e é validada nos testes da simulação (R33).

**Power BI**
- Modo Importação: o dashboard só mostra um lote novo depois de atualizar o modelo. Publicar no Power BI Service e agendar a atualização está fora do escopo.
- O desenho de produção prevê um usuário do Power BI com `SELECT` apenas no schema `analytics`. O acesso restrito (as views leem o `dw` por ownership chaining, que exige o mesmo dono nos dois schemas) não foi testado: no ambiente do projeto, o Power BI conecta com a conta Windows do autor.
- O `.pbix` contém o nome da instância SQL do autor nas consultas do Power Query. Não é credencial, mas é específico da máquina: quem quiser atualizar o modelo precisa trocar o servidor nas consultas.
- O Power BI importa os valores monetários como número de ponto flutuante; as reconciliações comparam até os centavos (R51).
- O `.pbix` publicado embute uma cópia dos dados do dataset (13.8).

---

## 12. Consultas analíticas (Fase 10)

### 12.1 Escopo, arquivos e estado
| Arquivo (`sql/analytics/`) | Conteúdo | Estado |
|---|---|---|
| `01_historico_simulado.sql` | consultas exploratórias que dependem de histórico (Fase 8) | feito |
| `02_monitoramento.sql` | monitoramento do pipeline (Fase 9) | feito |
| `03_vws_base_retencao_real_e_total.sql` | views base `analytics.vw_base_retencao_real` e `_total` | feito |
| `04_taxa_churn_por_corte.sql` | Bloco A: churn por clientes e por receita, por corte | feito; conferido |
| `05_segmentos_prioritarios.sql` | Bloco B: segmentos contrato × internet para a Marina | feito; conferido |
| `06_ranking_pareto.sql` | Bloco C: ranking, participação e Pareto | feito; conferido |
| `07_lag_lead.sql` | Bloco D: churn por snapshot e histórico SCD2 | feito; conferido |
| `08_views_modelo_estrela.sql` | Bloco E: 7 views do modelo estrela (fato real e dimensões) | feito; validado no grupo F4 |
| `08_views_resultados.sql` | Bloco E: 6 views de resultados prontos | feito; validado nos grupos F1, F2, F3 e F5 |
| `09_validacao.sql` | Bloco F: validação das views contra o gabarito | feito; 0 divergências |

A Fase 10 está concluída pelo critério do planejamento: os resultados foram testados e compreendidos.

### 12.2 Views base no schema `analytics`
- **Decisão:** duas views que juntam a fato a todas as dimensões, com uma linha por cliente por snapshot e a receita em risco definida uma vez (`mensalidade * churn_flag`):
  - `vw_base_retencao_real`: só o snapshot **real** mais recente (`simulado = 0`, carga com `SUCESSO`, `data_referencia` igual à maior data real);
  - `vw_base_retencao_total`: todos os lotes com `SUCESSO`, reais e simulados.
- **Alternativa:** cada consulta repetir os `JOIN`s com a fato e as dimensões. **Motivo da escolha:** a regra de filtro do snapshot, que o roteiro aponta como o primeiro suspeito quando os números não batem, fica em um único lugar, e as consultas ficam curtas.
- **Por que a view real filtra pela maior data real, e não por `id_lote`:** se um novo extrato real for carregado com `--forcar`, a view passa a mostrar esse snapshot. Os valores de referência do roteiro (7.043 clientes, 1.869 cancelados, 139.130,85) valem para o lote real inicial; um extrato real diferente teria outros totais.
- **Ligação com `dim_cliente`:** pelo `sk_cliente` da fato, ou seja, a versão do cliente que valia na data do snapshot.
- **O `JOIN` com `dw.controle_carga` não duplica linhas:** o índice único filtrado permite um só `SUCESSO` por lote.
- **A view total não expõe a coluna `simulado`.** No Bloco E ela não foi alterada: `vw_churn_por_snapshot` obtém a informação com um `JOIN` em `dw.controle_carga`.
- **O mesmo filtro de snapshot existe em `vw_base_retencao_real` e em `vw_fato_retencao` (12.8).** O grupo F4 de `09_validacao.sql` confere que as duas têm as mesmas linhas.

### 12.3 Convenções comuns às consultas e às views
- **Taxas:** por clientes = `SUM(cancelado) / COUNT(customer_id)`; por receita = `SUM(receita_em_risco) / SUM(mensalidade)`. `NULLIF` no denominador. `TotalCharges` não entra (R09).
- **Valores brutos até o fim:** classificações, comparações e variações usam a taxa sem arredondar; o `CAST ... DECIMAL` só aparece no `SELECT` final. Arredondar antes muda resultados (por exemplo, 27,92 − 26,54 daria 1,38 em vez de 1,39).
- **Parâmetros declarados em CTE:** fatores, pisos e limites vivem numa CTE `parametros`. Médias e totais vêm de consulta, nunca de número digitado. O único lugar com números fixos é a validação (`09_validacao.sql`), porque eles são o gabarito.
- **`COUNT(coluna)` em vez de `COUNT(*)`** quando há `LEFT JOIN`.
- **Filtro sobre resultado de função de janela** exige uma CTE: a janela é calculada depois do `WHERE`.
- **Regras para transformar consulta em view:**
  - sem `ORDER BY` (o SQL Server o recusa em view, e a ordem não seria garantida a quem consome); cada view expõe uma coluna de ordenação (`ordem_exibicao` ou `posicao_pareto`), calculada com `ROW_NUMBER` e desempate;
  - sem `USE` nem `GO` dentro da view; `GO` separa as views no script, porque `CREATE VIEW` precisa ser a primeira instrução do lote;
  - sem `SELECT *` na lista final, para a view não congelar as colunas;
  - `CREATE OR ALTER`, para o script ser reexecutável; a CTE `parametros` fica no topo de cada view que tem regra, e mudar um limite exige recriar a view.
- **Lógica compartilhada vive em uma view só:** a agregação contrato × internet, que existia igual nos Blocos B e C, virou `vw_segmentos_contrato_internet`.
- **Unidade das taxas nas views de resultado:** pontos percentuais (54,61, e não 0,5461). Quem consome precisa formatar como `0.00"%"` e não como `0.00%` (ver 13.7).

### 12.4 Bloco A: churn por corte
- **Empilhar os cortes com `CROSS APPLY (VALUES ...)`:** uma só consulta para contrato, forma de pagamento, faixa de permanência, tipo de internet e idoso, no lugar de cinco consultas com `UNION`.
- **Categoria com zero clientes não pode sumir:** a consulta parte de uma grade de categorias esperadas e a base entra por `LEFT JOIN`. A grade vem das dimensões (`dim_contrato`, `dim_pagamento`, `dim_faixa_permanencia`, `dim_servico`). **Idoso não tem dimensão:** a lista fixa `Idoso` / `Não Idoso` no `VALUES` é a única fonte.
- **Categoria vazia** aparece com 0 clientes, somas 0 (`COALESCE`), taxa `NULL` e classificação "Sem clientes", em vez de cair em "Baixo" por causa do `NULL`.
- **Classificação (Alto / Moderado / Baixo):**
  - Alto: taxa ≥ 1,5 × a média da base; Moderado: ≥ 0,8 × a média; Baixo: abaixo disso. A média é calculada na consulta e os fatores vivem na CTE `parametros`.
  - **Por que 1,5 e 0,8:** convenção relativa à média, sem base estatística própria. A escolha é sensível ao corte; por isso o efeito é mostrado. Com médias de 26,54% (clientes) e 30,50% (receita), os limites são ≈ 39,8% / 21,2% por clientes e ≈ 45,8% / 24,4% por receita.
  - **As duas classificações divergem em alguns casos, e isso é leitura, não erro:** Fiber optic (41,89% por clientes, 40,35% por receita) e Idoso (41,68% e 42,15%) são "Alto" por clientes e "Moderado" por receita, porque a média por receita é mais alta (30,50%) e o limite sobe. A faixa de 25 a 48 meses (20,39% por clientes) fica "Baixo", a 0,8 ponto do limite, e por receita (26,13%) fica "Moderado".
- **Ordenação:** as faixas saem na ordem do cadastro (`dim_faixa_permanencia.ordem`); os demais cortes, do maior para o menor churn por clientes. A coluna `ordem` e o `RANK` improvisado saíram do `SELECT`: ordenar é papel do `ORDER BY`, e a coluna misturava dois significados (ordem de cadastro e posto no ranking, que pode empatar). Na view, a sequência dos cortes é `ordem_corte` e a ordem dentro de cada corte é `ordem_exibicao`, com `categoria` como desempate determinístico.
- **View:** `vw_churn_por_corte` (16 linhas).
- **Validação:** cada corte fecha com os totais da base e as 16 categorias batem com as tabelas de referência do roteiro (grupos F1 e F2 de `09_validacao.sql`).

### 12.5 Bloco B: segmentos prioritários para a Marina
- **Pedido:** 3 a 5 segmentos com churn alto e relevância financeira, no cruzamento contrato × tipo de internet (9 segmentos).
- **Regra (parâmetros na CTE `parametros`):**
  - **Churn alto:** taxa de churn por clientes do segmento ≥ 1,0 × a média da base (acima da média).
  - **Churn em atenção:** taxa ≥ 0,7 × a média da base.
  - **Relevante:** participação do segmento na receita em risco total ≥ 5%.
  - **Prioritário** = relevante + churn alto. **Em observação** = relevante + churn em atenção (e não alto).
  - A média da base e a receita em risco total vêm de uma CTE (`media_base`), sem número fixo. Na view, elas são calculadas sobre `vw_segmentos_contrato_internet`, com o mesmo resultado da consulta original.
- **Por que a média da base:** referência simples, explicável para a Marina e calculada pelos dados.
- **Por que 5% de participação:** é um piso de relevância. Abaixo disso, o segmento explica menos de um vigésimo da receita em risco, e uma ação dedicada dificilmente se paga. O resultado não é crítico a esse número: 2% dá o mesmo resultado (ver sensibilidade).
- **Resultado (média da base 26,54%), conferido no grupo F3:**
  - Prioritários: Month-to-month × Fiber optic (54,61% de churn, 72,22% da receita em risco) e Month-to-month × DSL (32,22%, 13,20%). Juntos cobrem 85,42% da receita em risco.
  - Em observação: One year × Fiber optic (19,29%, 7,60%). Com ele, a cobertura chega a 93,02%.
  - Fora da lista: Month-to-month × No (18,89% de churn, mas só 1,44% da receita em risco: passa no churn e falha na relevância) e os demais, com churn baixo.
- **Sensibilidade (número de segmentos que passam, relevantes e com churn ≥ fator × média):**

| Fator × média | Piso 2% | Piso 5% | Piso 10% |
|---|---|---|---|
| 1,0 | 2 | 2 | 2 |
| 0,8 | 2 | 2 | 2 |
| 0,7 | 3 | 3 | 2 |
| 0,5 | 3 | 3 | 2 |

  A segunda consulta de `05_segmentos_prioritarios.sql` reproduz essa tabela; ela é uma análise para decidir os limites e por isso não virou view. One year × Fiber optic só entra com fator de no máximo ≈ 0,73 (19,29 / 26,54), por isso aparece como "em observação" e não como prioritário.
- **O que a Marina recebe:** a regra estrita dá 2 segmentos, abaixo dos 3 a 5 pedidos. Em vez de afrouxar o critério até chegar ao número, o projeto entrega 2 prioritários e 1 em observação, e explica por quê: com apenas 9 combinações e uma concentração tão forte, há poucos segmentos com churn realmente alto.
- **Concentração:** um único segmento explica 72,22% da receita em risco. A recomendação mais útil pode ser concentrar o orçamento ali, e não espalhá-lo.
- **Ressalvas:** contrato e tempo de casa andam juntos (8.3), e Fiber pode refletir perfil de cliente ou preço. Os dados indicam onde olhar, e não provam causa.
- **View:** `vw_segmentos_prioritarios` (9 linhas), com `ordem_exibicao` e com os parâmetros expostos nas colunas `regra_fator_alto`, `regra_fator_atencao` e `regra_participacao_minima_pct`, para o dashboard mostrar qual critério foi aplicado.
- **Dois usos de "alto", com vocabulários separados:** no Bloco A, "Alto" é ≥ 1,5 × a média e descreve cada categoria numa escala; no Bloco B, "churn alto" é ≥ 1,0 × a média e serve, junto com a relevância financeira, para escolher segmentos. Para os dois não se confundirem, o dashboard usa os rótulos Alto / Moderado / Baixo só na página 2 (classificação por categoria) e Prioritário / Em observação na página 3 (seleção de segmentos).

### 12.6 Bloco C: ranking, participação e Pareto
- **Estrutura:** uma CTE agrega os 9 segmentos; as janelas rodam sobre essas 9 linhas, em CTEs encadeadas (ranking e participação, depois acumulado, depois indicador de Pareto). Uma janela não enxerga o alias criado no mesmo `SELECT`, então cada passo lê o anterior.
- **Ranking dentro de cada contrato:** `RANK() OVER (PARTITION BY contrato ORDER BY receita_em_risco DESC)`.
- **`RANK`, e não `ROW_NUMBER` ou `DENSE_RANK`:**

| Função | Dois segmentos empatados em 1º |
|---|---|
| `ROW_NUMBER` | 1, 2, 3. Nunca repete; o desempate é arbitrário se não for definido. |
| `RANK` | 1, 1, 3. Repete e pula. |
| `DENSE_RANK` | 1, 1, 2. Repete e não pula. |

  Com receita em risco ao centavo, empate é improvável. Se ocorrer, o `RANK` preserva a informação (dois em primeiro, o seguinte em terceiro), que o `ROW_NUMBER` esconderia e o `DENSE_RANK` mascararia no salto. O `ROW_NUMBER` seria a escolha para "exatamente uma linha por posição", com desempate explícito.
- **Participação no total sem `GROUP BY` extra:** `receita_em_risco / SUM(receita_em_risco) OVER ()`, multiplicado por 100. O total vale para as linhas presentes naquele ponto da consulta; filtrar antes da janela mudaria o denominador.
- **Participação acumulada:** `SUM(participacao) OVER (ORDER BY receita_em_risco DESC, contrato, servico_internet ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)`.
  - **`ROWS` e não o padrão `RANGE`:** com só `ORDER BY` no `OVER`, o SQL Server usa `RANGE`, que dá o mesmo acumulado a linhas empatadas. `ROWS` acumula linha a linha.
  - **Desempate completo no `ORDER BY`** (`contrato, servico_internet`), para o resultado ser reproduzível.
  - **Atenção ao `DESC`:** ele vale só para a coluna ao lado; `ORDER BY receita_em_risco, servico_internet DESC` ordenaria a receita de forma crescente.
- **Indicador de Pareto:** `CASE WHEN participacao_acumulada - participacao < limite_pareto THEN 1 ELSE 0 END`. Compara o acumulado **anterior** da linha com o limite, para incluir o segmento que cruza a linha dos 80%; comparar o acumulado da própria linha o deixaria de fora. O limite de 80 (convenção) vive na CTE `parametros`. A contagem de segmentos dentro do Pareto sai de `SUM(dentro_pareto) OVER ()`.
- **Resultado, conferido no grupo F3:** 2 segmentos (Month-to-month × Fiber optic e Month-to-month × DSL) explicam 85,42% da receita em risco; o primeiro sozinho tem 72,22%. As participações somam 100% e o último acumulado é 100,00, porque o arredondamento só ocorre no `SELECT` final. Fiber optic é o primeiro do ranking nos três contratos.
- **View:** `vw_pareto_segmentos` (9 linhas), com `posicao_pareto` e `limite_pareto`. A duplicação da agregação entre os Blocos B e C foi resolvida no Bloco E: as duas views leem de `vw_segmentos_contrato_internet`.

### 12.7 Bloco D: LAG e LEAD
> Só o primeiro snapshot (31/01/2026) é real. Os outros dois são simulados. A "tendência" de alta do churn vem dos parâmetros da simulação (120 e 100 novos cancelamentos em `gerar_snapshots.py`) e **não é um achado** sobre clientes. O bloco demonstra a técnica.

- **Churn por snapshot, com variação (D1):**
  - A variação, em pontos percentuais, é a taxa atual menos `LAG(taxa) OVER (ORDER BY data_snapshot)`, calculada sobre taxas brutas.
  - **`LAG` sem valor padrão:** a primeira linha fica `NULL`, que diz "não há snapshot anterior". Um padrão de 0 inventaria uma variação de 26,54 pontos.
  - **Base:** a view total, com `JOIN` em `dw.controle_carga` para obter a coluna `simulado`, que aparece no resultado.
  - **Valores, conferidos no grupo F5:** 26,54% (real), 27,92% e 29,08% (simulados); variação `NULL`, +1,39 e +1,16 pontos percentuais.
  - **Duas nuances:** a primeira variação compara um snapshot real com um simulado; e os clientes novos entram com permanência zero e aumentam o denominador (7.043, 7.123 e 7.183), então parte da variação vem disso, e não só dos novos cancelamentos.
  - **View:** `vw_churn_por_snapshot` (3 linhas), com a coluna `origem` ('Real' ou 'SIMULADO') para rotular a simulação na tela.
- **Histórico do cliente (D2):**
  - `LAG(parceiro) OVER (PARTITION BY customer_id ORDER BY data_inicio)`, e o mesmo para `dependentes` e `idoso`, mostrando valor anterior e atual em cada versão.
  - **Lê `dw.dim_cliente` direto:** a granularidade da consulta é a versão; a view de retenção tem uma linha por cliente por snapshot e não serve para isso.
  - **O filtro `WHERE parceiro_anterior IS NOT NULL` fica fora da CTE** (filtro sobre janela) e deixa só as versões criadas por mudança.
  - **Colunas `mudou_*`:** uma versão nasce porque algum atributo SCD2 mudou, não necessariamente o parceiro; as colunas mostram o que mudou em cada versão. A coluna `versao_simulada` (de `stg.controle_lote`) mostra que todas essas mudanças vêm de lotes simulados.
  - **View:** `vw_historico_cliente`, uma linha por mudança (285 linhas, conferidas no grupo F5).
- **Provas (D3, em `07_lag_lead.sql`):**
  - Versões fechadas e `LAG` não nulo de parceiro, dependentes e idoso: 285 cada (150 do primeiro snapshot simulado e 135 do segundo, pelos parâmetros da simulação).
  - `LAG` de gênero igual ao valor atual em todas as linhas: prova de que o SCD Tipo 1 sobrescreve todas as versões e não guarda história.
  - `LEAD(data_inicio)` igual a `data_fim` em todas as versões, ou seja, vigências sem buraco (mesma ideia da verificação R23 do pipeline).

### 12.8 Consumo pelo Power BI: só o schema `analytics`
> O que foi montado no Power BI a partir desta decisão está na seção 13.

- **Decisão:** o Power BI lê **somente** o schema `analytics`, nunca `dw` nem `stg`. O schema expõe dois tipos de view, com papéis distintos:
  - **Modelo estrela** (`08_views_modelo_estrela.sql`, 7 views): `vw_fato_retencao`, `vw_dim_cliente`, `vw_dim_contrato`, `vw_dim_pagamento`, `vw_dim_servico`, `vw_dim_faixa_permanencia` e `vw_dim_data`. São importadas e relacionadas (um-para-muitos, dimensão para fato, filtro em uma direção), e as medidas DAX (churn por clientes, churn por receita, receita em risco) são calculadas sobre elas.
  - **Resultados prontos** (`08_views_resultados.sql`, 5 views de consumo): `vw_churn_por_corte`, `vw_segmentos_prioritarios`, `vw_pareto_segmentos`, `vw_churn_por_snapshot` e `vw_historico_cliente`. São tabelas soltas, sem relacionamento, para o que é regra de negócio ou difícil em DAX (classificação, regra de segmentos, Pareto, `LAG` entre snapshots). A sexta view do arquivo, `vw_segmentos_contrato_internet`, é auxiliar: o Power BI não precisa importá-la.
- **Ponto de partida e o que mudou:** a intenção inicial era só views agregadas, como num ambiente de produção em que o analista não acessa o `dw`. Ao montar o plano, ficou claro que "só views" e "sem modelo estrela" são coisas separadas: sem fato e dimensões não há modelo no Power BI. A solução manteve a intenção (acesso só por views) e fez as views exporem o próprio modelo estrela.
- **Alternativas descartadas:**
  - **Power BI lendo o `dw` direto:** acopla os dashboards à estrutura de engenharia. A Fase 8 mudou a fato e `dim_cliente`, e isso teria quebrado os relatórios. Com views no meio, o contrato com o Power BI fica estável: a estrutura interna muda, a view é ajustada e o dashboard não percebe.
  - **Só views agregadas:** taxa de churn não é aditiva. Com resultados já agregados, o Power BI não recalcula a taxa quando o usuário filtra por outra dimensão, e somar ou tirar a média de taxas dá errado.
  - **Uma única view achatada (`vw_base_retencao_real`):** serve a um dashboard rápido, mas não permite dimensões separadas nem relacionamentos.
  - **Fato com todos os snapshots e uma dimensão de snapshot com a flag `simulado`:** é mais flexível, mas depende de o analista aplicar o filtro certo em cada visual.
- **A fato do modelo só tem o snapshot real.** `vw_fato_retencao` usa o mesmo filtro de `vw_base_retencao_real` (carga `SUCESSO`, `simulado = 0`, maior data real). Assim, as páginas principais saem corretas sem filtro nenhum: cada cliente aparece uma vez e não há dado simulado misturado. A história vai pela view agregada `vw_churn_por_snapshot`, com a coluna `origem`, em página separada e rotulada como simulação (R26).
- **`vw_dim_cliente` só traz as versões referenciadas pela fato real:** ficam de fora os clientes `SIM-` e as versões criadas por lotes simulados. Acrescentei a coluna `idoso_rotulo` ('Idoso' / 'Não Idoso'), que resolve o rótulo legível (6.6) na própria view.
- **Dimensões pequenas (contrato, pagamento, serviço, faixa e data) são cópias completas**, com os mesmos nomes de coluna e de chave do `dw`, para o Power BI detectar os relacionamentos pelo nome. Na faixa de permanência, o rótulo deve ser ordenado pela coluna `ordem`.
- **Medidas e reconciliação:** as medidas DAX foram reconciliadas com as consultas SQL e com `09_validacao.sql` (critério de sucesso do planejamento). O resultado está em 13.6.
- **Permissões:** o desenho de produção é um usuário do Power BI com `SELECT` só no schema `analytics`, sem acesso a `dw` e `stg`. As views leem o `dw` por ownership chaining, que exige o mesmo dono nos dois schemas. Esse acesso restrito não foi testado (seção 11).
- **Atualização:** no modo Importação, o Power BI guarda uma cópia dos dados. O dashboard só mostra um lote novo depois de atualizar o modelo.

### 12.9 Bloco F: validação
- **Arquivo:** `sql/analytics/09_validacao.sql`. É o único arquivo da fase com números fixos no código, porque eles são o gabarito: se uma view mudar e deixar de bater, o arquivo acusa.
- **O que lê:** as **views entregues**, e não as consultas originais. A prova é do que o Power BI consome.
- **Como funciona:** o script grava cada verificação (grupo, descrição, valor esperado, valor obtido) numa tabela temporária e devolve uma linha por verificação, com `status` `OK` ou `DIVERGE`, e um resumo com o total de verificações e de divergências.
- **Grupos:**
  - **F0, base real:** 7.043 clientes, 1.869 cancelados, receita total 456.116,60 e receita em risco 139.130,85.
  - **F1, fechamento por corte:** em cada um dos 5 cortes, o número de categorias (3, 4, 4, 3 e 2) e a soma de clientes, cancelados e receita em risco igual aos totais da base.
  - **F2, referência por categoria:** as 16 categorias contra as tabelas do roteiro (clientes, cancelados, taxa por clientes e taxa por receita).
  - **F3, segmentos:** 9 linhas, totais, último acumulado do Pareto igual a 100,00, 2 segmentos dentro do Pareto, 2 prioritários, 1 em observação, Fiber optic em primeiro nos 3 contratos e os 9 segmentos contra a tabela de referência.
  - **F4, modelo estrela:** totais da fato, mesmas linhas de `vw_base_retencao_real`, grão `(sk_cliente, sk_data)` sem repetição, nenhuma linha da fato sem par nas 6 dimensões, `vw_dim_cliente` com 7.043 linhas e clientes distintos e sem clientes `SIM-`, e tamanho das dimensões (3, 8, 322, 4 e 730).
  - **F5, snapshots e histórico:** as 3 linhas de `vw_churn_por_snapshot` (simulado, taxa e variação), 285 linhas em `vw_historico_cliente`, 285 versões fechadas em `dim_cliente` e nenhuma mudança vinda de lote real.
- **Resultado:** todas as verificações `OK`, 0 divergências.
- **Pré-requisito do grupo F5:** o gabarito vale para os 3 lotes atuais (1 real e 2 simulados); sem `--simulacao` esse grupo mostra `DIVERGE`. Os demais grupos usam o lote real e não mudam com lotes simulados.

### 12.10 Efeito de novos lotes sobre as views
- **Views que mudam com um novo lote simulado:** `vw_churn_por_snapshot` (ganha uma linha, com a variação calculada pelo `LAG`), `vw_base_retencao_total` e `vw_historico_cliente` (ganha versões, se o lote tiver mudanças SCD2).
- **Views que não mudam, de propósito:** `vw_base_retencao_real`, o modelo estrela (a fato e `vw_dim_cliente` filtram o snapshot real) e as views dos Blocos A a C. O dashboard principal fica estável.
- **O pipeline não cria o lote sozinho.** Para ter um terceiro snapshot simulado:
  - incluir a data em `DATAS_SIMULADAS` (`src/config.py`), posterior ao último lote e dentro de `dim_data` (até 31/12/2027);
  - incluir um dicionário em `PARAMETROS` (`gerar_snapshots.py`). O gerador usa `zip(DATAS_SIMULADAS, PARAMETROS)`, que trunca em silêncio: se faltar um dos dois, o snapshot simplesmente não é gerado, sem erro;
  - apagar `manifesto.json` em `data/processed/simulacao/`, porque o orquestrador só chama `gerar_snapshots()` quando o manifesto não existe.
- **O que atualizar junto:** o grupo F5 de `09_validacao.sql` (taxas, número de linhas, 285 versões), a seção 9.2 e as regras R42 e R43. A segunda variação (+1,16) e os denominadores (7.043, 7.123 e 7.183) mudam com o novo lote.
- **Power BI:** as views atualizam no banco assim que o pipeline carrega o lote, mas o modelo importado só reflete o lote novo após a atualização (12.8).

---

## 13. Power BI (Fase 11)

Entrega em `PBI/`: o arquivo `.pbix` do dashboard e o PDF do relatório. O projeto foi construído no formato PBIP (modelo em TMDL e relatório em definição de texto), com o tema `Telco_Navy_20261205`.

### 13.1 Escopo e estado
- **Concluído:** modelo semântico (tabelas, relacionamentos, medidas), 4 páginas, reconciliação com o SQL, revisão do projeto com as correções de modelo e de visual aplicadas, `.pbix` e PDF publicados.
- **Como foi construído:** o relatório e os visuais foram montados no Power BI Desktop; o modelo semântico foi configurado e verificado por um MCP de modelagem do Power BI (relacionamentos, medidas, formatos e consultas DAX de reconciliação). O MCP só enxerga o modelo, e não as páginas e os visuais; os ajustes de visual foram feitos e conferidos pelo autor no Desktop.

### 13.2 Tabelas do modelo
- **Importação (modo Importação)** das views do schema `analytics`: 7 do modelo estrela e 5 de resultados prontos (12.8). `vw_segmentos_contrato_internet` é auxiliar e não foi importada.
- **Nomes legíveis:** as tabelas chegaram como `analytics vw_...`, ilegível em DAX. Foram renomeadas: `Fato Retenção`, `Cliente`, `Contrato`, `Pagamento`, `Serviço`, `Faixa Permanência`, `Data`, `Churn por Corte`, `Churn por Snapshot`, `Segmentos Prioritários`, `Pareto Segmentos` e `Histórico Cliente`.
- **Tabelas que não vêm do SQL:** `_Medidas` (13.4) e `Atributos Histórico` (tabela auxiliar solta, com os três atributos SCD2, que alimenta o gráfico de alterações da página 4).
- **Rótulos em português:** colunas calculadas `Contrato Exibição` (Mensal, Anual, Bienal), `Internet Exibição` (DSL, Fibra óptica, Sem internet) e `segmento` ("contrato × internet") em `Segmentos Prioritários` e `Pareto Segmentos`. O valor original em inglês permanece nas colunas de origem, que são a base da reconciliação. **Motivo:** `No` num segmentador é ambíguo ("sem internet"), e o dashboard é para uma diretora brasileira.
- **Colunas:** chaves `sk_*` e `id_lote_origem` ocultas; colunas numéricas da fato sem soma automática (o analista usa as medidas); `Faixa Permanência[rotulo]` ordenado por `ordem`.
- **Tipos numéricos:** o Desktop importa os `DECIMAL` do SQL como número decimal de ponto flutuante. O fechamento é exato nos totais; por prudência, as reconciliações comparam até os centavos.

### 13.3 Relacionamentos
- **Decisão:** 6 relacionamentos, todos da fato para uma dimensão, muitos-para-um, filtro em um sentido, ativos: `Fato Retenção` para `Cliente`, `Contrato`, `Pagamento`, `Serviço`, `Faixa Permanência` e `Data`, pelas chaves `sk_*`.
- **Cinco relacionamentos detectados automaticamente foram removidos ou refeitos:**
  - `Histórico Cliente` para `Cliente`, `Segmentos Prioritários` para `Contrato` e `Pareto Segmentos` para `Contrato`: as tabelas de resultado são soltas por decisão. Ligadas, um filtro de contrato ou de cliente as alteraria sem querer.
  - `Pareto Segmentos` para `Segmentos Prioritários` por `clientes`: inativo, 1:1, nome de coluna coincidente. Sem sentido de negócio.
  - `Fato Retenção` para `Cliente`: estava 1:1 e com filtro nos dois sentidos, porque com um só snapshot a fato tem uma linha por cliente. Foi refeito como muitos-para-um, que é o grão correto da fato (um cliente por snapshot), e em um só sentido, para evitar filtro circular.
- **Consequência para os visuais:** segmentadores só filtram o que passa pela fato. As tabelas de resultado ficam fixas, e as páginas 2 e 3 avisam isso.

### 13.4 Medidas: tabela `_Medidas`
- **Decisão:** todas as medidas vivem numa tabela própria, `_Medidas`, criada como tabela calculada vazia (`{BLANK()}`), com a coluna técnica `Value` oculta. As pastas de exibição agrupam as medidas dentro dela.
- **Alternativa:** medidas na tabela fato. **Motivo da escolha:** o analista acha tudo em um lugar (o `_` leva a tabela ao topo da lista de campos); as medidas ficam separadas dos dados e não dependem de uma tabela que pode ser recriada se a view da fato mudar.
- **26 medidas em 7 pastas:**
  - **Retenção:** `Clientes`, `Cancelados`, `Taxa de Churn (Clientes)`, `Taxa de Churn (Receita)`, `Média da Base (Clientes)`, `Média da Base (Receita)`.
  - **Receita:** `Receita Mensal`, `Receita em Risco`, `% da Receita em Risco`, `Mensalidade Média Cancelados`, `Mensalidade Média Ativos`.
  - **Perfil:** `Permanência Média (meses)`.
  - **Geral:** `Data de Referência`, `Texto Data de Referência`, `Texto Referência Histórico`.
  - **Segmentação:** `Qtd Segmentos Prioritários`, `Cobertura Receita Prioritária`, `Texto Regra Segmentos`.
  - **Histórico:** `Versões Cliente Alteradas`, `Alterações Parceiro`, `Alterações Dependentes`, `Alterações Idoso`, `Qtd Alterações Histórico`.
  - **Formatação:** `Cor Classificação Clientes`, `Cor Classificação Receita`, `Cor Situação Segmento`.
- **Decisões de cálculo:**
  - As taxas são razões calculadas na medida (`DIVIDE`), nunca somadas nem tiradas em média, para funcionarem em qualquer filtro (12.8). São frações, com formato `0.00%`.
  - `Média da Base (Clientes)` usa `REMOVEFILTERS()`, para servir de linha de referência fixa; `% da Receita em Risco` usa `ALLSELECTED()`, para ser a participação dentro da seleção visível.
  - `Permanência Média (meses)` é média, porque a medida não é aditiva (6.2).
  - **Moeda sem símbolo:** o dataset não informa a moeda. As medidas de mensalidade e de receita usam `#,0.00`, sem "R$".
  - As colunas das views de resultado são **pontos percentuais**, e as medidas são frações. Por isso as colunas usam `0.00"%"` e as medidas `0.00%` (13.7).
- **Textos dinâmicos:** `Texto Regra Segmentos` monta a regra da página 3 a partir dos campos `regra_*` e `media_base_clientes` da view, de modo que o texto não fica digitado nem sai de sincronia com o SQL. `Texto Data de Referência` e `Texto Referência Histórico` alimentam os cartões de referência.

### 13.5 Desenho das páginas
- **Princípios:** tela 16:9 com cabeçalho e cartão de referência de data; as duas taxas (clientes e receita) sempre lado a lado (8.2); uma linha de rodapé com a ressalva de leitura em cada página (8.5); cor sempre acompanhada de rótulo em texto; dado simulado só na página 4, com faixa de aviso (R26); as tabelas de resultado não reagem a segmentadores.
- **As 4 páginas:**

| Página | Pergunta | Conteúdo |
|---|---|---|
| Visão geral | quanto estamos perdendo? | cartões (clientes, cancelados, taxa por clientes, receita em risco, taxa por receita); colunas por contrato e por faixa de permanência, com a média da base como referência; segmentadores de internet, forma de pagamento e idoso (única página que reage a segmentadores, porque lê da fato) |
| Perfil do churn | em que perfis o churn se concentra? | matriz de `Churn por Corte` com as duas taxas e as duas classificações; barras da taxa por categoria; cartões da média por clientes e por receita |
| Onde agir | em quais segmentos agir? | cartões (segmentos prioritários e cobertura da receita em risco); tabela dos 9 segmentos com a situação; Pareto (participação e acumulado, com a referência de 80%); caixa com a regra aplicada |
| Histórico (simulado) | como o histórico se comporta? | faixa de aviso de dados simulados; churn por snapshot com a origem; tabela com a variação em pontos percentuais; cartão de versões alteradas e gráfico do que mudou (parceiro, dependentes, idoso) |

- **Não há uma quinta página ("Sobre os dados"), por decisão do autor.** O conteúdo que ela teria (fonte do dataset, persona simulada, definição de churn, o que os dados não permitem concluir e a reconciliação com o SQL) está no README. As ressalvas de leitura aparecem no rodapé de cada página.
- **Ressalva dita ao leitor:** os percentuais descrevem a base numa foto, e não são taxa mensal nem anual; a associação (contrato mensal, Fiber) indica onde olhar, mas não prova causa; só o primeiro snapshot é real.

### 13.6 Reconciliação DAX × SQL
Executada por consultas DAX no modelo aberto, antes e depois das correções de 13.7, com os mesmos resultados:

| Verificação | DAX | Gabarito |
|---|---|---|
| Clientes / cancelados | 7.043 / 1.869 | 7.043 / 1.869 |
| Taxa por clientes / por receita | 26,54% / 30,50% | 26,54% / 30,50% |
| Receita mensal / em risco | 456.116,60 / 139.130,85 | 456.116,60 / 139.130,85 |
| Média da base por receita | 30,50% | 30,50% |
| 16 categorias (contrato, faixa, internet, pagamento, idoso) | clientes, cancelados e taxas iguais | tabelas de referência do roteiro |
| Linhas das tabelas de resultado | 16, 3, 9, 9 e 285 | 16, 3, 9, 9 e 285 |
| Dimensões | 7.043 clientes, 322 serviços, 730 datas | R14 e R46 |
| Segmentos prioritários / cobertura | 2 / 85,42 | 2 / 85,42% |
| Versões de cliente alteradas | 285 | 285 |
| Mensalidade média: cancelados / ativos | 74,44 / 61,27 | ≈ 74,4 / ≈ 61,3 (8.2) |

A fato filtrada por cada dimensão, por meio dos relacionamentos, devolveu os valores da tabela de referência, o que confirma que os relacionamentos propagam o filtro como esperado.

### 13.7 Revisão do projeto e correções
Revisão feita pelos arquivos do projeto (modelo e relatório). As correções de modelo foram aplicadas e reconciliadas por DAX; as de visual foram aplicadas e conferidas pelo autor no Desktop.

| Item | Problema | Correção |
|---|---|---|
| `Texto Regra Segmentos` | `FORMAT(x, 0.00)` passa o formato como número; a medida devolvia "(19%)" em vez de "(18,58%)" (confirmado ao executar a medida) | formato como texto (`"0.00"`, `"0.0"`, `"0"`) em todos os números; resultado "18,58%" |
| Cobertura e colunas de taxa | as views dão pontos percentuais (54,61); o formato `0.00` não mostrava "%" | `0.00"%"` em `Cobertura Receita Prioritária` e nas colunas de taxa e de participação das 4 tabelas de resultado |
| Colunas com `0.00%` | o formato multiplica por 100: 46,97 viraria 4697,00% | `0.00"%"`; variações com sufixo `pp` (`+0,00 pp`) |
| Medidas `Ressalva ...` (3) | duplicavam os rodapés, que são texto fixo, e poderiam sair de sincronia | removidas |
| Moeda | "R$" só nas medidas de mensalidade média; o resto sem símbolo e o dataset não informa a moeda | `#,0.00` em todas |
| Cartão de referência da página 4 | mostrava "Base real, foto de 31/01/2026" numa página de dados simulados | medida `Texto Referência Histórico` ("Real: 31/01/2026 · demais snapshots simulados") aplicada ao cartão |
| Cores do desenho | as medidas `Cor ...` existiam, mas matriz e tabela não tinham formatação condicional | formatação condicional aplicada com as 3 medidas |
| Rodapé da página 2 | "Fiber optic" no meio de textos em português; sobreposição de 4 px com o cartão da média | "Fibra óptica"; largura do rodapé ajustada |
| Mensalidade média | "quem cancelou pagava mais" não aparecia em nenhum visual | as duas medidas (cancelados e ativos) estão no modelo, na pasta Receita, disponíveis para cartões |

### 13.8 Publicação e dados: o `.pbix`
- **Decisão:** o repositório publica, na pasta `PBI/`, o arquivo `.pbix` e o PDF do relatório, e nada mais dessa pasta. O `.gitignore` ignora o restante de `PBI/` (arquivos de trabalho do projeto PBIP, a pasta `.pbi/`, caches `.abf`).
- **Motivo:** o `.pbix` é a entrega do dashboard e permite a quem baixa o repositório abrir o modelo, as medidas e as páginas no Power BI Desktop; o PDF mostra as páginas sem precisar abrir nada.
- **O risco assumido:** o `.pbix` embute uma cópia dos dados importados das views, incluindo linhas por cliente (identificador do cliente, atributos e mensalidade). A licença do dataset é registrada neste projeto como "Data files © Original Authors", sem permissão explícita de redistribuição (2.5). O autor decidiu publicar mesmo assim, ciente de que isso é uma exceção à regra de não redistribuir os dados, e assume essa escolha.
- **Medidas que reduzem o risco:**
  - o CSV original e o `data/processed/` continuam fora do Git; o `.pbix` traz apenas o que as views entregam, e não o arquivo de origem;
  - o README informa a fonte (Kaggle), o crédito aos autores originais e que o `.pbix` contém uma cópia dos dados;
  - o PDF só traz agregados (nenhuma página mostra linhas por cliente);
  - o `.pbix` pode ser removido do repositório se os detentores dos direitos solicitarem.
- **O que o `.pbix` também contém:** o nome da instância SQL do autor nas consultas do Power Query (limitação em 11).
- **Alternativas consideradas:** (1) não publicar o `.pbix` e entregar só o projeto PBIP, que é texto e não leva dados; (2) publicar um template `.pbit`, que não leva dados mas exige o SQL Server para atualizar. Foram descartadas porque o autor preferiu entregar o arquivo que abre direto com os dados.

### 13.9 Atualização
- O modelo está em modo Importação (12.8). O dashboard só mostra um lote novo depois de atualizar o modelo (menu Atualizar no Desktop). O pipeline atualiza as views no banco, mas não o modelo do Power BI.
