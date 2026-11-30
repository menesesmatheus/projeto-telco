"""Verificações do histórico (SCD) e das cargas incrementais.

Duas ideias guiam este módulo:
  1. Os contadores que o DW registrou (novos, SCD1, SCD2) são comparados com os que
     saem de comparar os ARQUIVOS, snapshot contra snapshot. É um caminho independente
     da procedure, como a reconciliação com o Pandas é independente do SQL.
  2. As regras estruturais do histórico (uma versão atual por cliente, vigências sem
     buraco, fato apontando para a versão vigente) são checadas por consulta.
"""
import pandas as pd
from sqlalchemy import text

from src.config import localizar_arquivo
from src.loading.carga_dw import carregar_lote_dw
from src.loading.conexao import criar_engine

COLUNAS_SCD2 = ["SeniorCitizen", "Partner", "Dependents"]
COLUNAS_SCD1 = ["gender"]


def _ler(caminho) -> pd.DataFrame:
    return pd.read_csv(caminho, dtype=str, keep_default_na=False).set_index("customerID")


def deltas_esperados(anterior, atual) -> dict:
    """Compara dois snapshots (DataFrames indexados por customerID) e conta as mudanças."""
    if anterior is None:
        return {"clientes_novos": len(atual), "clientes_scd1": 0, "versoes_scd2": 0, "linhas_fato": len(atual)}
    comuns = atual.index.intersection(anterior.index)
    a, b = anterior.loc[comuns], atual.loc[comuns]
    muda_scd1 = (a[COLUNAS_SCD1] != b[COLUNAS_SCD1]).any(axis=1)
    muda_scd2 = (a[COLUNAS_SCD2] != b[COLUNAS_SCD2]).any(axis=1)
    return {
        "clientes_novos": len(atual.index.difference(anterior.index)),
        "clientes_scd1": int(muda_scd1.sum()),
        "versoes_scd2": int(muda_scd2.sum()),
        "linhas_fato": len(atual),
    }


SQL_LOTES = """
SELECT c.id_lote, l.arquivo_origem, c.clientes_novos, c.clientes_scd1, c.versoes_scd2, c.linhas_fato
FROM dw.controle_carga AS c
JOIN stg.controle_lote AS l ON l.id_lote = c.id_lote
WHERE c.status = 'SUCESSO'
ORDER BY c.data_referencia, c.id_lote
"""


def verificar_contadores(engine) -> list[dict]:
    resultados, anterior = [], None
    with engine.connect() as conn:
        lotes = conn.execute(text(SQL_LOTES)).mappings().all()
    for lote in lotes:
        atual = _ler(localizar_arquivo(lote["arquivo_origem"]))
        esperado = deltas_esperados(anterior, atual)
        for chave, valor in esperado.items():
            resultados.append({
                "verificacao": f"lote {lote['id_lote']}: {chave}",
                "esperado": valor,
                "obtido": lote[chave],
                "ok": valor == lote[chave],
            })
        anterior = atual
    return resultados


# Cada consulta deve devolver 0 (nenhuma violação).
CONSULTAS_ESTRUTURA = {
    "clientes sem exatamente 1 versão atual": """
        SELECT COUNT(*) FROM (
            SELECT customer_id FROM dw.dim_cliente
            GROUP BY customer_id
            HAVING SUM(CAST(versao_atual AS INT)) <> 1) AS x""",
    "vigências com buraco ou sobreposição": """
        SELECT COUNT(*) FROM (
            SELECT data_fim,
                   LEAD(data_inicio) OVER (PARTITION BY customer_id ORDER BY data_inicio) AS prox
            FROM dw.dim_cliente) AS x
        WHERE prox IS NOT NULL AND prox <> data_fim""",
    "fato apontando para versão não vigente na data": """
        SELECT COUNT(*)
        FROM dw.fato_retencao AS f
        JOIN dw.dim_cliente AS c ON c.sk_cliente = f.sk_cliente
        JOIN dw.dim_data    AS d ON d.sk_data    = f.sk_data
        WHERE d.data < c.data_inicio OR d.data >= c.data_fim""",
    "lotes com linhas da fato diferentes das da Staging": """
        SELECT COUNT(*) FROM (
            SELECT c.id_lote,
                   (SELECT COUNT(*) FROM stg.telco_clientes AS s WHERE s.id_lote = c.id_lote) AS n_stg,
                   (SELECT COUNT(*) FROM dw.fato_retencao   AS f WHERE f.id_lote_origem = c.id_lote) AS n_fato
            FROM dw.controle_carga AS c WHERE c.status = 'SUCESSO') AS x
        WHERE n_stg <> n_fato""",
    "clientes SIM- vindos de lote não simulado": """
        SELECT COUNT(*)
        FROM dw.dim_cliente AS c
        JOIN stg.controle_lote AS l ON l.id_lote = c.id_lote_origem
        WHERE c.customer_id LIKE 'SIM-%' AND l.simulado = 0""",
    "lotes simulados sem prefixo de arquivo de simulação": """
        SELECT COUNT(*)
        FROM stg.controle_lote
        WHERE simulado = 1 AND arquivo_origem NOT LIKE 'telco_snapshot_sim_%'""",
}


def verificar_estrutura(engine) -> list[dict]:
    resultados = []
    with engine.connect() as conn:
        for nome, sql in CONSULTAS_ESTRUTURA.items():
            violacoes = conn.execute(text(sql)).scalar()
            resultados.append({"verificacao": nome, "esperado": 0, "obtido": violacoes, "ok": violacoes == 0})
    return resultados


def verificar_reexecucao(engine) -> list[dict]:
    """Recarregar um lote já carregado deve falhar e não alterar nada."""
    sql_ultimo = ("SELECT TOP 1 id_lote FROM dw.controle_carga "
                  "WHERE status = 'SUCESSO' ORDER BY data_referencia DESC, id_lote DESC")
    sql_fato = "SELECT COUNT(*) FROM dw.fato_retencao"
    with engine.connect() as conn:
        id_lote = conn.execute(text(sql_ultimo)).scalar()
        antes = conn.execute(text(sql_fato)).scalar()
    if id_lote is None:
        return []
    recusou = False
    try:
        carregar_lote_dw(id_lote, engine)
    except Exception as erro:
        recusou = "já carregado" in str(erro)
    with engine.connect() as conn:
        depois = conn.execute(text(sql_fato)).scalar()
    return [
        {"verificacao": f"reexecução do lote {id_lote} é recusada", "esperado": True, "obtido": recusou, "ok": recusou},
        {"verificacao": "reexecução não altera a fato", "esperado": antes, "obtido": depois, "ok": antes == depois},
    ]


def validar_historico(engine=None) -> list[dict]:
    engine = engine or criar_engine()
    return verificar_contadores(engine) + verificar_estrutura(engine) + verificar_reexecucao(engine)
