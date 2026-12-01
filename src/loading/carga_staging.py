from datetime import date
from pathlib import Path

import pandas as pd
from sqlalchemy import text

from src.config import DATA_REFERENCIA_REAL
from src.extraction.leitura import CAMINHO_CSV
from src.loading.conexao import criar_engine


class ArquivoJaCarregado(Exception):
    """Lançada quando o arquivo já tem um lote com status SUCESSO."""


class DataReferenciaInvalida(Exception):
    """Lançada quando a data de referência não é posterior à do último lote carregado."""


def arquivo_ja_carregado(conn, arquivo: str) -> bool:
    resultado = conn.execute(
        text(
            "SELECT COUNT(*) FROM stg.controle_lote "
            "WHERE arquivo_origem = :arq AND status = 'SUCESSO'"
        ),
        {"arq": arquivo},
    )
    return resultado.scalar() > 0


def validar_data_referencia(conn, data_referencia: date) -> None:
    """O DW exige ordem cronológica. Recusar aqui evita um lote que o DW nunca aceitaria."""
    ultima = conn.execute(
        text("SELECT MAX(data_referencia) FROM stg.controle_lote WHERE status = 'SUCESSO'")
    ).scalar()
    if ultima is not None and data_referencia <= ultima:
        raise DataReferenciaInvalida(
            f"Data de referência {data_referencia} deve ser posterior à do último lote ({ultima})"
        )


def abrir_lote(conn, arquivo: str, data_referencia: date, simulado: bool) -> int:
    resultado = conn.execute(
        text(
            "INSERT INTO stg.controle_lote (arquivo_origem, data_referencia, simulado) "
            "OUTPUT INSERTED.id_lote VALUES (:arq, :dref, :sim)"
        ),
        {"arq": arquivo, "dref": data_referencia, "sim": 1 if simulado else 0},
    )
    return resultado.scalar()


def fechar_lote(conn, id_lote, lidas, carregadas, status):
    conn.execute(
        text(
            "UPDATE stg.controle_lote "
            "SET data_fim = SYSDATETIME(), linhas_lidas = :lidas, "
            "linhas_carregadas = :carregadas, status = :status "
            "WHERE id_lote = :id"
        ),
        {"lidas": lidas, "carregadas": carregadas, "status": status, "id": id_lote},
    )


def carregar_staging(
    caminho: Path = CAMINHO_CSV,
    data_referencia: date = DATA_REFERENCIA_REAL,
    simulado: bool = False,
    forcar: bool = False,
) -> int:
    """Carrega um arquivo (snapshot completo) na Staging, como veio, sob um novo lote.

    `forcar=True` ignora a trava de "arquivo já carregado" (extrato novo com o mesmo nome).
    A data de referência continua precisando ser posterior à do último lote.
    """
    engine = criar_engine()
    arquivo = caminho.name

    with engine.begin() as conn:
        if not forcar and arquivo_ja_carregado(conn, arquivo):
            raise ArquivoJaCarregado(f"Arquivo {arquivo} já carregado")
        validar_data_referencia(conn, data_referencia)
        id_lote = abrir_lote(conn, arquivo, data_referencia, simulado)

    try:
        df = pd.read_csv(caminho, dtype=str, keep_default_na=False)
        df["id_lote"] = id_lote
        df["arquivo_origem"] = arquivo
        df.to_sql(
            name="telco_clientes", schema="stg", con=engine, if_exists="append", index=False
        )
        with engine.begin() as conn:
            fechar_lote(conn, id_lote, len(df), len(df), "SUCESSO")
    except Exception:
        with engine.begin() as conn:
            fechar_lote(conn, id_lote, None, 0, "FALHA")
        raise

    return id_lote


if __name__ == "__main__":
    lote = carregar_staging()
    print(f"Lote {lote} carregado com sucesso")
