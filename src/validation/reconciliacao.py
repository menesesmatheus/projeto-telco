from sqlalchemy import text

from src.extraction.leitura import ler_csv_bruto
from src.loading.conexao import criar_engine
from src.transformation.preparo import preparar_telco

SQL_METRICAS_DW = """
SELECT
    COUNT(*)                                               AS linhas,
    SUM(CAST(churn_flag AS INT))                           AS cancelados,
    SUM(mensalidade)                                       AS receita_total,
    SUM(CASE WHEN churn_flag = 1 THEN mensalidade END)     AS receita_cancelados,
    SUM(CASE WHEN total_cobrado IS NULL THEN 1 ELSE 0 END) AS total_nulo
FROM dw.fato_retencao
WHERE id_lote_origem = (SELECT MAX(id_lote)
                        FROM stg.controle_lote
                        WHERE status = 'SUCESSO')
"""


def metricas_dw(engine=None) -> dict:
    engine = engine or criar_engine()
    with engine.connect() as conn:
        return dict(conn.execute(text(SQL_METRICAS_DW)).mappings().one())


def metricas_pandas() -> dict:
    df = preparar_telco(ler_csv_bruto())
    return {
        "linhas": len(df),
        "cancelados": int(df["Churn_flag"].sum()),
        "receita_total": float(df["MonthlyCharges"].sum()),
        "receita_cancelados": float(
            df.loc[df["Churn_flag"] == 1, "MonthlyCharges"].sum()
        ),
        "total_nulo": int(df["TotalCharges"].isna().sum()),
    }


def reconciliar(engine=None) -> list[dict]:
    esperado = metricas_pandas()
    obtido = metricas_dw(engine)
    relatorio = []
    for nome, valor_esperado in esperado.items():
        valor_obtido = obtido[nome]
        ok = round(float(valor_esperado), 2) == round(float(valor_obtido), 2)
        relatorio.append(
            {"metrica": nome, "pandas": valor_esperado, "dw": valor_obtido, "ok": ok}
        )
    return relatorio