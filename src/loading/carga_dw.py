"""Carga do Data Warehouse: um lote da Staging por chamada, em ordem cronológica."""
from sqlalchemy import text

from src.loading.conexao import criar_engine

SQL_PENDENTES = """
SELECT l.id_lote
FROM stg.controle_lote AS l
WHERE l.status = 'SUCESSO'
  AND l.data_referencia IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM dw.controle_carga AS c
                  WHERE c.id_lote = l.id_lote AND c.status = 'SUCESSO')
ORDER BY l.data_referencia, l.id_lote
"""

SQL_REGISTRAR_FALHA = """
INSERT INTO dw.controle_carga
    (id_lote, tipo_carga, data_referencia, simulado, data_fim, status, mensagem_erro)
SELECT l.id_lote,
       CASE WHEN EXISTS (SELECT 1 FROM dw.controle_carga WHERE status = 'SUCESSO')
            THEN 'INCREMENTAL' ELSE 'FULL' END,
       l.data_referencia, l.simulado, SYSDATETIME(), 'FALHA', :msg
FROM stg.controle_lote AS l
WHERE l.id_lote = :id_lote AND l.data_referencia IS NOT NULL
"""


def lotes_pendentes(engine=None) -> list[int]:
    engine = engine or criar_engine()
    with engine.connect() as conn:
        return [linha[0] for linha in conn.execute(text(SQL_PENDENTES))]


def carregar_lote_dw(id_lote: int, engine=None) -> dict:
    engine = engine or criar_engine()
    with engine.begin() as conn:
        resultado = conn.execute(text("EXEC dw.sp_carregar_dw @id_lote = :id"), {"id": id_lote})
        return dict(resultado.mappings().one())


def registrar_falha(id_lote: int, erro: Exception, engine=None) -> None:
    """Deixa rastro da falha. A transação da procedure foi desfeita, então o registro é feito aqui."""
    engine = engine or criar_engine()
    try:
        with engine.begin() as conn:
            conn.execute(text(SQL_REGISTRAR_FALHA), {"id_lote": id_lote, "msg": str(erro)[:500]})
    except Exception:
        pass  # se nem o registro funcionar (ex.: banco fora do ar), o erro original segue


def carregar_dw(engine=None) -> list[dict]:
    """Carrega, em ordem cronológica, todos os lotes da Staging ainda não carregados."""
    engine = engine or criar_engine()
    resumos = []
    for id_lote in lotes_pendentes(engine):
        try:
            resumos.append(carregar_lote_dw(id_lote, engine))
        except Exception as erro:
            registrar_falha(id_lote, erro, engine)
            raise
    return resumos
