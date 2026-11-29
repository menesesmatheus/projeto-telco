import pandas as pd
from sqlalchemy import text

from src.extraction.leitura import CAMINHO_CSV
from src.loading.conexao import criar_engine

class ArquivoJaCarregado(Exception):
    """Lançada quando o arquivo já tem um lote com status SUCESSO."""

def abrir_lote(conn, arquivo: str) -> int:
    resultado = conn.execute(
        text(
            "INSERT INTO stg.controle_lote (arquivo_origem) "
            "OUTPUT INSERTED.id_lote VALUES (:arq)"
        ),
        {"arq": arquivo},
    )
    return resultado.scalar()


def arquivo_ja_carregado(conn, arquivo: str) -> bool:
    resultado = conn.execute(
            text(
                "SELECT COUNT(*) FROM stg.controle_lote WHERE arquivo_origem = :arq AND status = 'SUCESSO';"                
            ),
            {"arq": arquivo},
        )
    return resultado.scalar() > 0
       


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


def carregar_staging(caminho=CAMINHO_CSV) -> int:
    engine = criar_engine()
    arquivo = caminho.name


            
    with engine.begin() as conn:
        if arquivo_ja_carregado(conn, arquivo):
            raise ArquivoJaCarregado(f"Arquivo {arquivo} já carregado")
        id_lote = abrir_lote(conn, arquivo)

    try:
        df = pd.read_csv(caminho,
            dtype = {
            "customerID": "string",
            "gender": "string",
            "SeniorCitizen": "string",
            "Partner": "string",
            "Dependents": "string",
            "tenure": "string",
            "PhoneService": "string",
            "MultipleLines": "string",
            "InternetService": "string",
            "OnlineSecurity": "string",
            "OnlineBackup": "string",
            "DeviceProtection": "string",
            "TechSupport": "string",
            "StreamingTV": "string",
            "StreamingMovies": "string",
            "Contract": "string",
            "PaperlessBilling": "string",
            "PaymentMethod": "string",
            "MonthlyCharges": "string",
            "TotalCharges": "string",
            "Churn": "string"
            }, keep_default_na=False
        )

        df['id_lote'] = id_lote
        df['arquivo_origem'] = arquivo

        df.to_sql(
        name="telco_clientes",
        schema="stg",
        con=engine,
        if_exists="append",
        index=False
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