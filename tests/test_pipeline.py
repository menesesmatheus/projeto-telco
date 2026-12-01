"""Fluxo do orquestrador com todas as dependências de banco simuladas."""
from contextlib import contextmanager
from datetime import date, datetime

import pytest

from src.config import COD_DIVERGENCIA, COD_EM_EXECUCAO, COD_ERRO, COD_OK
from src.loading.carga_staging import ArquivoJaCarregado
from src.orchestration import executar_pipeline as ep
from src.orchestration import logs
from src.orchestration.execucao import ExecucaoEmAndamento


class Cenario:
    """Registra as chamadas e permite configurar o comportamento de cada dependência."""

    def __init__(self):
        self.chamadas = []
        self.erro_staging = None
        self.erro_dw = None
        self.erro_abrir = None
        self.erro_fechar = None
        self.interromper_dw = False
        self.trava_ocupada = False
        self.verificacoes = [{"lote": 1, "metrica": "linhas", "pandas": 1, "dw": 1,
                              "ok": True, "simulado": False}]
        self.historico = [{"verificacao": "estrutura", "esperado": 0, "obtido": 0, "ok": True}]
        self.fechamento = None

    def registrar(self, nome, **dados):
        self.chamadas.append((nome, dados))

    def nomes(self):
        return [n for n, _ in self.chamadas]

    def dados(self, nome):
        return [d for n, d in self.chamadas if n == nome]


@pytest.fixture
def cenario(monkeypatch, tmp_path):
    c = Cenario()
    monkeypatch.setattr(logs, "DIR_LOGS", tmp_path)
    monkeypatch.setattr(logs, "LOG_ARQUIVO", tmp_path / "pipeline.log")
    c.log = tmp_path / "pipeline.log"

    monkeypatch.setattr(ep, "criar_engine", lambda: c.registrar("engine") or "engine")

    @contextmanager
    def trava(engine, logger=None):
        if c.trava_ocupada:
            raise ExecucaoEmAndamento("ocupado")
        c.registrar("trava")
        yield

    monkeypatch.setattr(ep, "trava_execucao", trava)

    def abrir(engine, run_id, modo, forcar, arquivo_log):
        if c.erro_abrir:
            raise c.erro_abrir
        c.registrar("abrir", modo=modo, forcar=forcar)
        return 7, datetime(2026, 1, 1)

    def fechar(engine, id_execucao, **campos):
        if c.erro_fechar:
            raise c.erro_fechar
        c.registrar("fechar", id_execucao=id_execucao, **campos)

    monkeypatch.setattr(ep, "abrir_execucao", abrir)
    monkeypatch.setattr(ep, "fechar_execucao", fechar)
    monkeypatch.setattr(ep, "vincular_lotes", lambda e, i, ini: c.registrar("vincular"))

    def staging(caminho, data_ref, simulado, forcar=False):
        c.registrar("staging", arquivo=caminho.name, data=data_ref, simulado=simulado, forcar=forcar)
        if c.erro_staging:
            raise c.erro_staging
        return len(c.dados("staging"))

    def dw():
        c.registrar("dw")
        if c.interromper_dw:
            raise KeyboardInterrupt()
        if c.erro_dw:
            raise c.erro_dw
        return [{"id_lote": 1, "linhas_fato": 7043}]

    monkeypatch.setattr(ep, "carregar_staging", staging)
    monkeypatch.setattr(ep, "carregar_dw", dw)
    monkeypatch.setattr(ep, "reconciliar_todos", lambda: c.registrar("reconciliar") or c.verificacoes)
    monkeypatch.setattr(ep, "validar_historico", lambda: c.registrar("historico") or c.historico)

    monkeypatch.setattr(ep, "DIR_SIMULACAO", tmp_path / "sim")
    monkeypatch.setattr(ep, "gerar_snapshots", lambda: c.registrar("gerar"))
    monkeypatch.setattr(ep, "carregar_manifesto", lambda: [
        {"arquivo": "telco_snapshot_sim_2026-02-28.csv", "data_referencia": "2026-02-28"},
        {"arquivo": "telco_snapshot_sim_2026-03-31.csv", "data_referencia": "2026-03-31"},
    ])
    return c


def test_sucesso_executa_as_etapas_na_ordem_e_registra(cenario):
    assert ep.main([]) == COD_OK
    assert cenario.nomes() == ["engine", "trava", "abrir", "staging", "dw",
                               "reconciliar", "historico", "vincular", "fechar"]
    fechamento = cenario.dados("fechar")[0]
    assert fechamento["status"] == "SUCESSO" and fechamento["codigo_saida"] == COD_OK
    assert fechamento["lotes_staging"] == 1 and fechamento["lotes_dw"] == 1
    assert fechamento["linhas_fato"] == 7043 and fechamento["verificacoes_total"] == 2
    assert cenario.dados("abrir")[0]["modo"] == "REAL"


def test_arquivo_ja_carregado_e_aviso_e_o_fluxo_segue(cenario):
    cenario.erro_staging = ArquivoJaCarregado("Arquivo x.csv já carregado")
    assert ep.main([]) == COD_OK
    assert "dw" in cenario.nomes()
    assert cenario.dados("fechar")[0]["lotes_staging"] == 0
    log = cenario.log.read_text(encoding="utf-8")
    assert "WARNING" in log and "Arquivo x.csv já carregado. Staging mantida." in log


def test_falha_na_staging_interrompe_o_fluxo(cenario):
    cenario.erro_staging = RuntimeError("disco cheio")
    assert ep.main([]) == COD_ERRO
    assert "dw" not in cenario.nomes() and "reconciliar" not in cenario.nomes()
    fechamento = cenario.dados("fechar")[0]
    assert fechamento["status"] == "FALHA" and fechamento["etapa_falha"] == "STAGING"
    assert "disco cheio" in fechamento["mensagem_erro"]


def test_falha_no_dw_interrompe_antes_das_verificacoes(cenario):
    cenario.erro_dw = RuntimeError("violação de chave")
    assert ep.main([]) == COD_ERRO
    assert "reconciliar" not in cenario.nomes()
    assert cenario.dados("fechar")[0]["etapa_falha"] == "DW"


def test_divergencia_vira_codigo_2_e_status_proprio(cenario):
    cenario.verificacoes = [{"lote": 1, "metrica": "linhas", "pandas": 10, "dw": 9,
                             "ok": False, "simulado": False}]
    assert ep.main([]) == COD_DIVERGENCIA
    fechamento = cenario.dados("fechar")[0]
    assert fechamento["status"] == "DIVERGENCIA"
    assert fechamento["etapa_falha"] == "VERIFICACAO" and fechamento["verificacoes_falhas"] == 1


def test_execucao_em_andamento_e_ignorada_sem_registro(cenario):
    cenario.trava_ocupada = True
    assert ep.main([]) == COD_EM_EXECUCAO
    assert "abrir" not in cenario.nomes() and "staging" not in cenario.nomes()


def test_falha_ao_registrar_o_fim_nao_esconde_o_resultado(cenario):
    cenario.erro_fechar = RuntimeError("banco caiu")
    assert ep.main([]) == COD_OK


def test_falha_ao_abrir_a_execucao_e_erro(cenario):
    cenario.erro_abrir = RuntimeError("tabela ausente")
    assert ep.main([]) == COD_ERRO
    assert "staging" not in cenario.nomes()


def test_simulacao_carrega_os_snapshots_marcados_como_simulados(cenario):
    assert ep.main(["--simulacao"]) == COD_OK
    cargas = cenario.dados("staging")
    assert [c["simulado"] for c in cargas] == [False, True, True]
    assert cargas[1]["data"] == date(2026, 2, 28) and cargas[2]["data"] == date(2026, 3, 31)
    assert cenario.dados("abrir")[0]["modo"] == "SIMULACAO"
    assert cenario.dados("fechar")[0]["lotes_staging"] == 3


def test_forcar_passa_a_data_e_o_flag_para_a_staging(cenario):
    assert ep.main(["--forcar", "--data-referencia", "2026-04-30"]) == COD_OK
    carga = cenario.dados("staging")[0]
    assert carga["forcar"] is True and carga["data"] == date(2026, 4, 30)


@pytest.mark.parametrize("argv", [
    ["--forcar"],
    ["--data-referencia", "2026-04-30"],
    ["--forcar", "--data-referencia", "30/04/2026"],
    ["--opcao-inexistente"],
])
def test_argumentos_invalidos_sao_erro_e_nao_tocam_o_banco(cenario, argv, capsys):
    assert ep.main(argv) == COD_ERRO
    assert cenario.chamadas == []
    assert "argumentos inválidos" in capsys.readouterr().err


def test_ctrl_c_registra_a_interrupcao_e_propaga(cenario):
    cenario.interromper_dw = True
    with pytest.raises(KeyboardInterrupt):
        ep.main([])
    fechamento = cenario.dados("fechar")[0]
    assert fechamento["etapa_falha"] == "INTERRUPCAO" and fechamento["status"] == "FALHA"


def test_log_registra_a_falha_com_traceback_so_no_arquivo(cenario, capsys):
    cenario.erro_dw = RuntimeError("violação de chave")
    ep.main([])
    console = capsys.readouterr().out
    arquivo = cenario.log.read_text(encoding="utf-8")
    assert "falha na etapa DW" in console and "Traceback" not in console
    assert "Traceback" in arquivo and "violação de chave" in arquivo
