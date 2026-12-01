"""Controle de execuções do pipeline: trava de execução única, tentativas e histórico em tabela."""
import time
from contextlib import contextmanager

from sqlalchemy import text

from src.config import ESPERA_CONEXAO_S, RECURSO_TRAVA, TENTATIVAS_CONEXAO


class ExecucaoEmAndamento(Exception):
    """Outra execução do pipeline já está rodando."""


def com_tentativas(funcao, tentativas=TENTATIVAS_CONEXAO, espera=ESPERA_CONEXAO_S,
                   logger=None, dormir=time.sleep):
    """Chama `funcao`; se falhar, tenta de novo até `tentativas` vezes. A última falha é propagada."""
    for n in range(1, tentativas + 1):
        try:
            return funcao()
        except Exception as erro:
            if n == tentativas:
                raise
            if logger:
                logger.warning("tentativa %s/%s falhou (%s); nova tentativa em %ss",
                               n, tentativas, type(erro).__name__, espera)
            dormir(espera)


SQL_TRAVAR = """
SET NOCOUNT ON;
DECLARE @r INT;
EXEC @r = sp_getapplock @Resource = :recurso, @LockMode = 'Exclusive',
                        @LockOwner = 'Session', @LockTimeout = 0;
SELECT @r;
"""
SQL_DESTRAVAR = "EXEC sp_releaseapplock @Resource = :recurso, @LockOwner = 'Session'"


@contextmanager
def trava_execucao(engine, recurso=RECURSO_TRAVA, logger=None):
    """Garante uma única execução por vez.

    Usa um bloqueio de sessão do SQL Server: se o processo morrer, a conexão cai e o
    bloqueio some sozinho (não deixa a trava "presa" como um arquivo ou uma linha de status).
    """
    conn = com_tentativas(engine.connect, logger=logger)
    try:
        resultado = conn.execute(text(SQL_TRAVAR), {"recurso": recurso}).scalar()
        if resultado is None or resultado < 0:
            raise ExecucaoEmAndamento(f"bloqueio '{recurso}' não obtido (código {resultado})")
        try:
            yield
        finally:
            conn.execute(text(SQL_DESTRAVAR), {"recurso": recurso})
            conn.commit()
    finally:
        conn.close()


SQL_ABRIR = """
INSERT INTO dw.controle_execucao (run_id, modo, forcar, arquivo_log)
OUTPUT INSERTED.id_execucao, INSERTED.data_inicio
VALUES (:run_id, :modo, :forcar, :arquivo_log)
"""

SQL_FECHAR = """
UPDATE dw.controle_execucao
SET data_fim = SYSDATETIME(), status = :status, codigo_saida = :codigo_saida,
    etapa_falha = :etapa_falha, mensagem_erro = :mensagem_erro,
    lotes_staging = :lotes_staging, lotes_dw = :lotes_dw, linhas_fato = :linhas_fato,
    verificacoes_total = :verificacoes_total, verificacoes_falhas = :verificacoes_falhas
WHERE id_execucao = :id_execucao
"""

SQL_VINCULAR_STG = ("UPDATE stg.controle_lote SET id_execucao = :id "
                    "WHERE id_execucao IS NULL AND data_inicio >= :inicio")
SQL_VINCULAR_DW = ("UPDATE dw.controle_carga SET id_execucao = :id "
                   "WHERE id_execucao IS NULL AND data_inicio >= :inicio")


def abrir_execucao(engine, run_id, modo, forcar, arquivo_log):
    """Registra o início da execução e devolve (id_execucao, data_inicio do banco)."""
    with engine.begin() as conn:
        linha = conn.execute(text(SQL_ABRIR), {
            "run_id": run_id, "modo": modo, "forcar": 1 if forcar else 0,
            "arquivo_log": str(arquivo_log)[:260],
        }).one()
    return linha[0], linha[1]


def fechar_execucao(engine, id_execucao, **campos):
    """Registra o fim da execução (status, código de saída, etapa que falhou e contagens)."""
    campos["mensagem_erro"] = (campos.get("mensagem_erro") or None)
    if campos["mensagem_erro"]:
        campos["mensagem_erro"] = campos["mensagem_erro"][:500]
    with engine.begin() as conn:
        conn.execute(text(SQL_FECHAR), {"id_execucao": id_execucao, **campos})


def vincular_lotes(engine, id_execucao, inicio):
    """Liga à execução os lotes (Staging e DW) criados desde o início dela, inclusive os que falharam."""
    with engine.begin() as conn:
        conn.execute(text(SQL_VINCULAR_STG), {"id": id_execucao, "inicio": inicio})
        conn.execute(text(SQL_VINCULAR_DW), {"id": id_execucao, "inicio": inicio})
