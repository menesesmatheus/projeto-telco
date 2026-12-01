import pytest

from src.orchestration.execucao import ExecucaoEmAndamento, com_tentativas, trava_execucao


def test_com_tentativas_recupera_depois_de_falhas():
    chamadas, esperas = [], []

    def instavel():
        chamadas.append(1)
        if len(chamadas) < 3:
            raise ConnectionError("fora do ar")
        return "ok"

    assert com_tentativas(instavel, tentativas=3, espera=7, dormir=esperas.append) == "ok"
    assert len(chamadas) == 3
    assert esperas == [7, 7]


def test_com_tentativas_propaga_a_ultima_falha_sem_dormir_depois():
    esperas = []

    def sempre_falha():
        raise ConnectionError("fora do ar")

    with pytest.raises(ConnectionError):
        com_tentativas(sempre_falha, tentativas=3, espera=1, dormir=esperas.append)
    assert len(esperas) == 2


class _Resultado:
    def __init__(self, valor):
        self.valor = valor

    def scalar(self):
        return self.valor


class _Conexao:
    def __init__(self, codigo_trava):
        self.codigo_trava = codigo_trava
        self.eventos = []

    def execute(self, sql, params=None):
        texto = str(sql)
        if "sp_getapplock" in texto:
            self.eventos.append("travou")
            return _Resultado(self.codigo_trava)
        self.eventos.append("destravou")
        return _Resultado(None)

    def commit(self):
        self.eventos.append("commit")

    def close(self):
        self.eventos.append("fechou")


class _Engine:
    def __init__(self, conexao):
        self.conexao = conexao

    def connect(self):
        return self.conexao


def test_trava_obtida_executa_e_libera():
    conn = _Conexao(codigo_trava=0)
    with trava_execucao(_Engine(conn)):
        conn.eventos.append("trabalhando")
    assert conn.eventos == ["travou", "trabalhando", "destravou", "commit", "fechou"]


def test_trava_libera_mesmo_se_o_trabalho_falhar():
    conn = _Conexao(codigo_trava=0)
    with pytest.raises(RuntimeError):
        with trava_execucao(_Engine(conn)):
            raise RuntimeError("quebrou")
    assert "destravou" in conn.eventos and conn.eventos[-1] == "fechou"


def test_trava_ocupada_levanta_excecao_e_nao_libera_o_que_nao_e_seu():
    conn = _Conexao(codigo_trava=-1)
    with pytest.raises(ExecucaoEmAndamento):
        with trava_execucao(_Engine(conn)):
            pytest.fail("não deveria executar")
    assert conn.eventos == ["travou", "fechou"]
