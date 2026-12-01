"""Configuração de logs: arquivo rotativo (com tudo) e console (resumido)."""
import logging
import sys
from logging.handlers import RotatingFileHandler

from src.config import DIR_LOGS, LOG_ARQUIVO, LOG_BACKUPS, LOG_MAX_BYTES

NOME_LOGGER = "pipeline"


class _FiltroExecucao(logging.Filter):
    """Carimba toda linha de log com o identificador da execução."""

    def __init__(self, run_id: str):
        super().__init__()
        self.run_id = run_id

    def filter(self, record: logging.LogRecord) -> bool:
        record.run_id = self.run_id
        return True


class _FormatadorConsole(logging.Formatter):
    """Console: mensagem curta, com prefixo para avisos e erros, sem traceback."""

    PREFIXOS = {logging.WARNING: "aviso: ", logging.ERROR: "ERRO: ", logging.CRITICAL: "ERRO: "}

    def format(self, record: logging.LogRecord) -> str:
        exc_info, exc_text = record.exc_info, record.exc_text
        record.exc_info = record.exc_text = None  # o traceback fica só no arquivo
        try:
            texto = super().format(record)
        finally:
            record.exc_info, record.exc_text = exc_info, exc_text
        return self.PREFIXOS.get(record.levelno, "") + texto


def configurar_logging(run_id: str, nivel: int = logging.INFO):
    """Prepara o logger do pipeline e devolve (logger, caminho do arquivo de log)."""
    DIR_LOGS.mkdir(parents=True, exist_ok=True)
    logger = logging.getLogger(NOME_LOGGER)
    logger.setLevel(nivel)
    logger.propagate = False
    for handler in list(logger.handlers):  # evita linhas duplicadas se for chamado de novo
        logger.removeHandler(handler)
        handler.close()

    filtro = _FiltroExecucao(run_id)

    arquivo = RotatingFileHandler(
        LOG_ARQUIVO, maxBytes=LOG_MAX_BYTES, backupCount=LOG_BACKUPS, encoding="utf-8"
    )
    arquivo.setFormatter(
        logging.Formatter("%(asctime)s | %(levelname)-8s | %(run_id)s | %(message)s")
    )
    arquivo.addFilter(filtro)

    console = logging.StreamHandler(sys.stdout)
    console.setFormatter(_FormatadorConsole("%(message)s"))
    console.addFilter(filtro)

    logger.addHandler(arquivo)
    logger.addHandler(console)
    return logger, LOG_ARQUIVO
