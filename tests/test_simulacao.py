import pytest

from src.extraction.leitura import CAMINHO_CSV
from src.simulation.gerar_snapshots import gerar_snapshots
from src.validation.historico import _ler, deltas_esperados

pytestmark = pytest.mark.skipif(not CAMINHO_CSV.exists(), reason="CSV bruto ausente em data/raw")


@pytest.fixture(scope="module")
def simulacao(tmp_path_factory):
    pasta = tmp_path_factory.mktemp("sim")
    manifesto = gerar_snapshots(destino=pasta)
    arquivos = [CAMINHO_CSV] + [pasta / m["arquivo"] for m in manifesto]
    return pasta, manifesto, [_ler(a) for a in arquivos]


def test_contadores_do_manifesto_batem_com_a_diferenca_entre_arquivos(simulacao):
    _, manifesto, snaps = simulacao
    for anterior, atual, info in zip(snaps, snaps[1:], manifesto):
        esperado = deltas_esperados(anterior, atual)
        assert esperado["clientes_novos"] == info["novos"]
        assert esperado["clientes_scd1"] == info["clientes_scd1"]
        assert esperado["versoes_scd2"] == info["clientes_scd2"]
        assert esperado["linhas_fato"] == info["linhas"]


def test_regra_r02_vale_em_todos_os_snapshots(simulacao):
    for snap in simulacao[2]:
        tenure_zero = snap["tenure"].astype(int) == 0
        total_vazio = snap["TotalCharges"].str.strip() == ""
        assert (tenure_zero == total_vazio).all()


def test_tenure_respeita_o_teto_das_faixas(simulacao):
    for snap in simulacao[2]:
        assert snap["tenure"].astype(int).max() <= 72


def test_ids_unicos_e_simulados_identificaveis(simulacao):
    _, _, snaps = simulacao
    reais = set(snaps[0].index)
    for snap in snaps[1:]:
        assert snap.index.is_unique
        novos = set(snap.index) - reais
        assert novos and all(i.startswith("SIM-") for i in novos)


def test_churn_nunca_e_revertido(simulacao):
    _, _, snaps = simulacao
    for anterior, atual in zip(snaps, snaps[1:]):
        comuns = atual.index.intersection(anterior.index)
        revertidos = (anterior.loc[comuns, "Churn"] == "Yes") & (atual.loc[comuns, "Churn"] == "No")
        assert not revertidos.any()


def test_mesma_semente_gera_os_mesmos_arquivos(simulacao, tmp_path):
    pasta, manifesto, _ = simulacao
    gerar_snapshots(destino=tmp_path)
    for item in manifesto:
        assert (pasta / item["arquivo"]).read_bytes() == (tmp_path / item["arquivo"]).read_bytes()
