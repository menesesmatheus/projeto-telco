# Registro de decisões: Customer Analytics Data Warehouse (Telco)

Formato de cada entrada: **decisão**, **alternativas consideradas**, **motivo**.
Última atualização: 28/11/2026.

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
- **Como funciona:** `arquivo_ja_carregado` consulta `controle_lote`; se há lote `SUCESSO` para o arquivo, levanta `ValueError` **antes** de abrir o lote.
- **Por que fora do `try` que marca `FALHA`:** uma carga recusada nunca começou; recusar é uma decisão, não uma falha.
- **Limitação:** compara pelo nome do arquivo. Mesmo nome com conteúdo novo passaria. Melhoria futura: hash (SHA-256).

### 4.6 Configuração em `.env`
- Servidor, banco e driver ficam em `.env` (não versionado). Mesmo com autenticação Windows, o nome do servidor é específico da máquina.

### 4.7 Reconciliação da carga (lote 1)
- 7.043 linhas lidas e carregadas; 7.043 IDs distintos; 11 `TotalCharges = ' '` preservados; Churn: Yes = 1.869, No = 5.174, igual ao Pandas.

---

## 5. Qualidade dos dados (Fase 5)

- As regras R01 a R18, com evidência, local de execução e tratamento, estão em `docs/regras_qualidade.md`.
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
| `dim_cliente` | 7.043 | `customer_id` |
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

### 6.5 Sem `dim_data` por enquanto
- O CSV não tem nenhuma data. Criar a dimensão agora seria inventar informação.
- Ela entra na Fase 8, com snapshots simulados identificados como simulação.

### 6.6 Representação de atributos
- **`SeniorCitizen` como 0/1** (`TINYINT` com `CHECK`): compacto; `SUM` conta idosos e a média é a proporção. O rótulo legível é resolvido no Power BI.
- **Categorias "No ..." preservadas em `dim_servico`:** diferenciam "recusou" de "não tinha como contratar" (R08). Para contar recusas, filtrar `= 'No'`, nunca `<> 'Yes'`.

### 6.7 Mudança prevista para a Fase 8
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

## 9. Pendências

- [ ] Procedure `dw.sp_carregar_dw` com transação (`TRY/CATCH`, `ROLLBACK`) e teste de falha.
- [ ] Script Python que executa Staging → DW em sequência (Fase 9) e registra log.
- [ ] Confirmar o padrão "No internet service" nas 6 colunas de internet (R08).
- [ ] Revisar a quarta checagem de `validar_preparo` (comparar linha a linha, regra R02).
- [ ] Atualizar o desenho do modelo com os nomes finais (feito em `modelo_dimensional.md`).
- [ ] Criar `docs/pandas_receitas.md`.
- [ ] Escrever o README.
- [ ] Fase 8: SCD1/SCD2, `dim_data` e snapshots simulados.
