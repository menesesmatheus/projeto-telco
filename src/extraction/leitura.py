from pathlib import Path
import pandas as pd

RAIZ = Path(__file__).resolve().parents[2]
CAMINHO_CSV = RAIZ / "data" / "raw" / "WA_Fn-UseC_-Telco-Customer-Churn.csv"


def ler_csv_bruto(caminho: Path = CAMINHO_CSV) -> pd.DataFrame:
    if not caminho.exists():
        raise FileNotFoundError(f"CSV não encontrado em: {caminho}")
    return pd.read_csv(caminho)