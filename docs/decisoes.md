# Registro de decisões: Customer Analytics Data Warehouse (Telco)

Formato de cada entrada: **decisão**, **alternativas consideradas**, **motivo**.
Itens marcados com `[PREENCHER]` são para você escrever com as suas palavras.
Última atualização: 27/11/2026.

---

## 0. Contexto do projeto

**Stakeholder (simulado):** Marina, Diretora de Retenção e Relacionamento de uma operadora de telecom fictícia. *A persona é simulada e deve ser identificada como tal no README.*

**Decisão que ela toma com este trabalho:** em quais perfis de clientes concentrar o orçamento de retenção do próximo trimestre e que tipo de ação aplicar a cada um.

**Bom resultado para ela:**
- número de churn confiável e explicável;
- 3 a 5 segmentos com churn alto e relevância financeira, com impacto em receita mensal;
- clareza sobre o que os dados não permitem concluir;
- dashboard que a equipe dela consiga abrir sozinha.

**Problema em minhas palavras:** `[PREENCHER: 3 a 4 linhas, baseadas na fala da Marina]`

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
- **Motivo:** o `freeze` trava versões exatas, inclusive dependências transitivas. **Desvantagem:** arquivo longo, não distingue o que foi pedido do que veio de carona.
- **Local:** raiz, onde o terminal é aberto e onde quem clona procura.
- **Manutenção:** atualizado ao instalar `sqlalchemy`, `pyodbc` e `python-dotenv`.

### 1.5 Política de execução do PowerShell com escopo `Process`
- O VS Code ativa a `.venv` com `Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned`.
- **Por que `Process` é o escopo mais seguro:** `[PREENCHER: 1 frase, comparando com CurrentUser e LocalMachine]`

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

### 2.5 Git e dados
- **Licença do dataset:** "Data files © Original Authors", sem permissão explícita de redistribuição. O CSV **não** é versionado.
- **`data/processed/`** também é ignorado: é derivado do dataset.
- **Pastas vazias:** mantidas com `.gitkeep` e regra de exceção (`!`) no `.gitignore`.
- **`.env`** nunca é versionado; o `.env.example` (sem valores reais) é.
- **No README:** link da fonte (Kaggle) e nome esperado do arquivo em `data/raw/`.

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
- **Conversões:** `TotalCharges` → número (`to_numeric(errors='coerce')`); `Churn_flag` = `Churn` mapeado para 1/0, mantendo `Churn` original.
- **Validação:** média de `Churn_flag` = 0,26537 = taxa por contagem; 11 nulos em `TotalCharges`; 22 colunas; original inalterado.
- **Papel:** gabarito de reconciliação para a Fase 7, **não** é a entrada da Staging.
- **Pipeline:** `ler_csv_bruto` → `preparar_telco` → `validar_preparo` → `to_csv(index=False)`. `index=False` evita a coluna `Unnamed: 0`.

---

## 4. Staging (Fase 4)

### 4.1 ELT: a Staging recebe o arquivo bruto
- **Alternativa:** carregar o `telco_preparado.csv` (ETL).
- **Motivo:** (1) o processado já perdeu informação (o espaço virou `NaN`); (2) já embute decisões em aberto; (3) com o mesmo dado nos dois lados, o gabarito deixaria de ser independente; (4) o planejamento prevê a limpeza depois da Staging.
- **Quando a alternativa venceria:** volume muito grande ou política que proíba dado sujo no banco.

### 4.2 Banco `Projeto_Telco`, schema `stg`
- **Alternativa:** tudo em `dbo`.
- **Motivo:** schemas separam camadas (`stg`, `dw`, `analytics`) e permitem permissões diferentes por camada.

### 4.3 Tudo `VARCHAR(50)` na tabela `stg.telco_clientes`
- **Alternativas:** tipos fiéis ao arquivo (`INT`, `DECIMAL`).
- **Motivo:** a Staging não pode rejeitar dado; rejeitar esconde o problema. `DECIMAL` em `TotalCharges` quebraria nos 11 espaços.
- **Tamanho:** o maior valor (`Bank transfer (automatic)`) tem 25 caracteres; 50 dá folga. Um tamanho único é simples, mas frágil se surgirem textos maiores.
- **Custo:** toda coluna numérica precisa de `TRY_CAST` na passagem para o DW.
- **Sem `PRIMARY KEY` em `customerID`:** uma chave única impediria dois lotes e contradiz o propósito de `id_lote`.
- **Nomes originais preservados**, com `[Partner]` e `[Contract]` entre colchetes por precaução (a Staging espelha a origem).

### 4.4 Colunas de controle e `stg.controle_lote`
- **Colunas:** `id_lote` (`INT NOT NULL`), `data_carga` (`DATETIME2 NOT NULL DEFAULT SYSDATETIME()`), `arquivo_origem`.
- **Por que `data_carga` tem `DEFAULT` e `id_lote` não:** o banco sabe a hora de agora; só o Python sabe qual execução e qual arquivo.
- **Para que serve:** reexecução controlada, reconciliação por lote, auditoria ("de onde veio este número?") e base para cargas incrementais (Fase 8).
- **`controle_lote`:** `id_lote IDENTITY`, `arquivo_origem`, `data_inicio`, `data_fim`, `linhas_lidas`, `linhas_carregadas`, `status`.
- **Status:** `EM_ANDAMENTO`, `SUCESSO`, `FALHA`, `DESCARTADO`. O lote é aberto **antes** da carga para deixar rastro se ela quebrar. `DESCARTADO` marca um lote cujas linhas foram apagadas da Staging, sem apagar o registro de auditoria.

### 4.5 Trava de reexecução (idempotência)
- **Alternativas:** `TRUNCATE` a cada carga (perde histórico); só filtrar por lote no DW (não impede duplicação silenciosa).
- **Decisão:** trava por arquivo, mais o DW lendo apenas o último lote com `SUCESSO`.
- **Como funciona:** `arquivo_ja_carregado` consulta `controle_lote`; se há lote `SUCESSO` para o arquivo, levanta `ValueError` **antes** de abrir o lote.
- **Por que fora do `try` que marca `FALHA`:** uma carga recusada nunca começou; recusar é uma decisão, não uma falha.
- **Limitação:** a trava compara pelo nome do arquivo. Mesmo nome com conteúdo novo passaria. Melhoria futura: hash (SHA-256).

### 4.6 Configuração em `.env`
- Servidor, banco e driver ficam em `.env` (não versionado). Mesmo com autenticação Windows, o nome do servidor é específico da máquina.

### 4.7 Reconciliação da carga (lote 1)
- 7.043 linhas lidas e carregadas; 7.043 IDs distintos; 11 `TotalCharges = ' '` preservados; Churn: Yes = 1.869, No = 5.174, igual ao Pandas.

---

## 5. Qualidade dos dados (Fase 5)

- As regras R01 a R13, com evidência, local de execução e tratamento, estão em `docs/regras_qualidade.md`.
- Domínios de texto validados (nenhum valor estranho); `tenure` 0 a 72; `MonthlyCharges` 18,25 a 118,75; `SeniorCitizen` só 0/1.

---

## 6. Definições de negócio

### 6.1 Definição técnica de churn
- Coluna `Churn`, valores `Yes` / `No`. `Yes` = cliente cancelou.
- **O que a coluna não diz:** quando saiu, por que saiu, nem a periodicidade da taxa.

### 6.2 Fórmulas de taxa de churn
- **Por clientes:** 1.869 / 7.043 = **26,5%**.
- **Por receita mensal** (`MonthlyCharges`): 139.130,85 / 456.116,60 = **30,5%**.
- **Leitura:** quem cancelou pagava em média mais (≈ 74,4) que quem ficou (≈ 61,3). As duas visões serão mantidas nos dashboards.
- **Cuidado:** são percentuais sobre a base na foto, não taxa mensal nem anual.

### 6.3 Granularidade da fonte e limitação de data
- **Uma linha = um cliente em um único momento** (foto), com a marcação de quem já cancelou.
- Sem data: não há série temporal, periodicidade da taxa nem coortes reais. `tenure` dá uma noção indireta de tempo.
- Histórico (SCD2) e cargas incrementais serão **simulados e identificados como simulação**.

### 6.4 Limitação a comunicar à Marina
`[PREENCHER: como você vai avisá-la de que o dataset não permite tendência temporal nem motivo do cancelamento]`

---

## 7. Pendências

- [ ] Preencher os campos `[PREENCHER]` acima.
- [ ] Decidir o destino do PDF de planejamento (`docs/` ou fora do repositório).
- [ ] Confirmar o padrão "No internet service" nas 6 colunas de internet.
- [ ] Revisar a quarta checagem de `validar_preparo` (comparar linha a linha).
- [ ] Criar `docs/pandas_receitas.md`.
- [ ] Escrever o README.
- [ ] **Próximo:** Fase 6 (processo de negócio, granularidade, métricas e dimensões).
