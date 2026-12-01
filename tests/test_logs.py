import logging

from src.orchestration import logs


def _preparar(monkeypatch, tmp_path):
    monkeypatch.setattr(logs, "DIR_LOGS", tmp_path)
    monkeypatch.setattr(logs, "LOG_ARQUIVO", tmp_path / "pipeline.log")


def test_linha_de_log_carrega_o_id_da_execucao(monkeypatch, tmp_path):
    _preparar(monkeypatch, tmp_path)
    logger, caminho = logs.configurar_logging("abc12345")
    logger.info("olá")
    for h in logger.handlers:
        h.flush()
    conteudo = caminho.read_text(encoding="utf-8")
    assert "| abc12345 | olá" in conteudo
    assert "INFO" in conteudo


def test_chamar_duas_vezes_nao_duplica_linhas(monkeypatch, tmp_path):
    _preparar(monkeypatch, tmp_path)
    logs.configurar_logging("run00001")
    logger, caminho = logs.configurar_logging("run00002")
    logger.info("uma vez só")
    for h in logger.handlers:
        h.flush()
    assert caminho.read_text(encoding="utf-8").count("uma vez só") == 1
    assert len(logger.handlers) == 2


def test_traceback_vai_so_para_o_arquivo(monkeypatch, tmp_path, capsys):
    _preparar(monkeypatch, tmp_path)
    logger, caminho = logs.configurar_logging("run00003")
    try:
        raise RuntimeError("falha de teste")
    except RuntimeError:
        logger.exception("algo deu errado")
    for h in logger.handlers:
        h.flush()
    console = capsys.readouterr().out
    arquivo = caminho.read_text(encoding="utf-8")
    assert "ERRO: algo deu errado" in console
    assert "Traceback" not in console
    assert "Traceback" in arquivo and "RuntimeError: falha de teste" in arquivo


def test_console_prefixa_avisos(monkeypatch, tmp_path, capsys):
    _preparar(monkeypatch, tmp_path)
    logger, _ = logs.configurar_logging("run00004")
    logger.warning("atenção")
    logger.info("normal")
    saida = capsys.readouterr().out
    assert "aviso: atenção" in saida
    assert "normal" in saida and "INFO" not in saida
