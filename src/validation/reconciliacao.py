"""Reconciliação: gabarito do Pandas (arquivo de cada lote) x DW (fato filtrada pelo lote)."""
import pandas as pd
from sqlalchemy import text

from src.config import localizar_arquivo
from src.loading.conexao import criar_engine
from src.transformation.preparo import preparar_telco

SQL_LOTES_DW = """
SELECT c.id_lote, l.arquivo_origem, c.simulado
FROM dw.controle_carga AS c
JOIN stg.controle_lote AS l ON l.id_lote = c.id_lote
WHERE c.status = 'SUCESSO'
ORDER BY c.data_referencia, c.id_lote
"""

SQL_METRICAS_DW = """
SELECT
    COUNT(*)                                               AS linhas,
    SUM(CAST(churn_flag AS INT))                           AS cancelados,
    SUM(mensalidade)                                       AS receita_total,
    SUM(CASE WHEN churn_flag = 1 THEN mensalidade END)     AS receita_cancelados,
    SUM(CASE WHEN total_cobrado IS NULL THEN 1 ELSE 0 END) AS total_nulo
FROM dw.fato_retencao
WHERE id_lote_origem = :id_lote
"""


def metricas_dw(id_lote: int, engine=None) -> dict:
    engine = engine or criar_engine()
    with engine.connect() as conn:
        return dict(conn.execute(text(SQL_METRICAS_DW), {"id_lote": id_lote}).mappings().one())


def metricas_pandas(caminho) -> dict:
    df = preparar_telco(pd.read_csv(caminho))
    return {
        "linhas": len(df),
        "cancelados": int(df["Churn_flag"].sum()),
        "receita_total": float(df["MonthlyCharges"].sum()),
        "receita_cancelados": float(df.loc[df["Churn_flag"] == 1, "MonthlyCharges"].sum()),
        "total_nulo": int(df["TotalCharges"].isna().sum()),
    }


def reconciliar_lote(id_lote: int, arquivo: str, engine=None) -> list[dict]:
    esperado = metricas_pandas(localizar_arquivo(arquivo))
    obtido = metricas_dw(id_lote, engine)
    return [
        {
            "lote": id_lote,
            "metrica": nome,
            "pandas": valor,
            "dw": obtido[nome],
            "ok": round(float(valor), 2) == round(float(obtido[nome]), 2),
        }
        for nome, valor in esperado.items()
    ]


def reconciliar_todos(engine=None) -> list[dict]:
    """Reconcilia cada lote carregado no DW (reais e simulados) com o seu próprio arquivo."""
    engine = engine or criar_engine()
    with engine.connect() as conn:
        lotes = conn.execute(text(SQL_LOTES_DW)).mappings().all()
    relatorio = []
    for lote in lotes:
        for item in reconciliar_lote(lote["id_lote"], lote["arquivo_origem"], engine):
            item["simulado"] = bool(lote["simulado"])
            relatorio.append(item)
    return relatorio
