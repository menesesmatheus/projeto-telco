"""Configurações centrais do projeto: datas de referência, pastas, logs e códigos de saída."""
from datetime import date

from src.extraction.leitura import RAIZ

# ---------------------------------------------------------------- datas
# O dataset real não traz data. Esta data é ATRIBUÍDA pelo projeto ao lote real,
# para que ele ocupe uma posição na linha do tempo do histórico.
DATA_REFERENCIA_REAL = date(2026, 1, 31)

# Datas dos snapshots SIMULADOS (fim de mês, depois do lote real).
DATAS_SIMULADAS = [date(2026, 2, 28), date(2026, 3, 31)]

# ---------------------------------------------------------------- pastas e arquivos
DIR_RAW = RAIZ / "data" / "raw"
DIR_SIMULACAO = RAIZ / "data" / "processed" / "simulacao"
PREFIXO_SIMULADO = "telco_snapshot_sim_"
SEMENTE = 42

# ---------------------------------------------------------------- logs
DIR_LOGS = RAIZ / "logs"
LOG_ARQUIVO = DIR_LOGS / "pipeline.log"
LOG_MAX_BYTES = 1_000_000   # ao passar de ~1 MB o arquivo é rotacionado
LOG_BACKUPS = 5             # pipeline.log.1 ... pipeline.log.5 (os mais antigos são descartados)

# ---------------------------------------------------------------- execução
RECURSO_TRAVA = "pipeline_telco_dw"   # nome do bloqueio de execução única no SQL Server
TENTATIVAS_CONEXAO = 3
ESPERA_CONEXAO_S = 5

# Códigos de saída: o contrato com a automação (Task Scheduler)
COD_OK = 0             # tudo certo
COD_ERRO = 1           # erro de execução ou de uso
COD_DIVERGENCIA = 2    # rodou, mas uma verificação falhou
COD_EM_EXECUCAO = 3    # outra execução está em andamento; esta foi ignorada


def localizar_arquivo(nome: str):
    """Acha um arquivo de carga pelo nome, em data/raw ou na pasta de simulação."""
    for pasta in (DIR_RAW, DIR_SIMULACAO):
        candidato = pasta / nome
        if candidato.exists():
            return candidato
    raise FileNotFoundError(
        f"Arquivo de carga '{nome}' não encontrado em data/raw nem em data/processed/simulacao"
    )
