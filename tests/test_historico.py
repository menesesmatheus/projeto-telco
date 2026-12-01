import pandas as pd

from src.validation.historico import deltas_esperados


def _snap(linhas):
    colunas = ["customerID", "gender", "SeniorCitizen", "Partner", "Dependents"]
    return pd.DataFrame(linhas, columns=colunas).set_index("customerID")


def test_primeira_carga_conta_tudo_como_novo():
    atual = _snap([("a", "Male", "0", "No", "No"), ("b", "Female", "0", "Yes", "No")])
    assert deltas_esperados(None, atual) == {
        "clientes_novos": 2, "clientes_scd1": 0, "versoes_scd2": 0, "linhas_fato": 2}


def test_distingue_novo_scd1_scd2_e_sem_mudanca():
    anterior = _snap([
        ("a", "Male", "0", "No", "No"),     # vai mudar o gênero (SCD1)
        ("b", "Female", "0", "No", "No"),   # vai mudar o parceiro (SCD2)
        ("c", "Male", "0", "No", "No"),     # não muda
        ("d", "Male", "0", "No", "No"),     # muda gênero E dependentes
    ])
    atual = _snap([
        ("a", "Female", "0", "No", "No"),
        ("b", "Female", "0", "Yes", "No"),
        ("c", "Male", "0", "No", "No"),
        ("d", "Female", "0", "No", "Yes"),
        ("e", "Male", "0", "No", "No"),     # novo
    ])
    esperado = deltas_esperados(anterior, atual)
    assert esperado == {"clientes_novos": 1, "clientes_scd1": 2, "versoes_scd2": 2, "linhas_fato": 5}


def test_cliente_com_varias_mudancas_scd2_conta_uma_versao():
    anterior = _snap([("a", "Male", "0", "No", "No")])
    atual = _snap([("a", "Male", "1", "Yes", "Yes")])
    assert deltas_esperados(anterior, atual)["versoes_scd2"] == 1
