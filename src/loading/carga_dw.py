from sqlalchemy import text

from src.loading.conexao import criar_engine


def carregar_dw(engine=None) -> dict:
    engine = engine or criar_engine()
    with engine.begin() as conn:
        resultado = conn.execute(text("EXEC dw.sp_carregar_dw"))
        resumo = resultado.mappings().one()
    return dict(resumo)