import os
from urllib.parse import quote_plus

from dotenv import load_dotenv
from sqlalchemy import create_engine

from src.extraction.leitura import RAIZ

load_dotenv(RAIZ / ".env")


def criar_engine():
    odbc = (
        f"DRIVER={{{os.environ['DB_DRIVER']}}};"
        f"SERVER={os.environ['DB_SERVER']};"
        f"DATABASE={os.environ['DB_NAME']};"
        "Trusted_Connection=yes;"
        "TrustServerCertificate=yes;"
    )
    url = f"mssql+pyodbc:///?odbc_connect={quote_plus(odbc)}"
    return create_engine(url, fast_executemany=True)


if __name__ == "__main__":
    from sqlalchemy import text

    with criar_engine().connect() as conn:
        print(conn.execute(text("SELECT DB_NAME()")).scalar())