"""Configurações centrais do projeto (datas de referência e pastas)."""
from datetime import date
from pathlib import Path

from src.extraction.leitura import RAIZ

# O dataset real não traz data. Esta data é ATRIBUÍDA pelo projeto ao lote real,
# para que ele ocupe uma posição na linha do tempo do histórico.
DATA_REFERENCIA_REAL = date(2026, 1, 31)

# Datas dos snapshots SIMULADOS (fim de mês, depois do lote real).
DATAS_SIMULADAS = [date(2026, 2, 28), date(2026, 3, 31)]

DIR_RAW = RAIZ / "data" / "raw"
DIR_SIMULACAO = RAIZ / "data" / "processed" / "simulacao"
PREFIXO_SIMULADO = "telco_snapshot_sim_"
SEMENTE = 42


def localizar_arquivo(nome: str) -> Path:
    """Acha um arquivo de carga pelo nome, em data/raw ou na pasta de simulação."""
    for pasta in (DIR_RAW, DIR_SIMULACAO):
        candidato = pasta / nome
        if candidato.exists():
            return candidato
    raise FileNotFoundError(
        f"Arquivo de carga '{nome}' não encontrado em data/raw nem em data/processed/simulacao"
    )
