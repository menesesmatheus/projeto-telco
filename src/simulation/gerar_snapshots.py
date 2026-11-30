"""Gera snapshots SIMULADOS da base de clientes, para demonstrar histórico (SCD) e cargas incrementais.

ATENÇÃO: os arquivos gerados NÃO são dados reais. Eles partem do dataset Telco e aplicam
mudanças controladas e reprodutíveis (semente fixa). Cada arquivo leva o prefixo
`telco_snapshot_sim_` e os clientes novos levam o prefixo de ID `SIM-`.

Tipos de mudança simulados entre um snapshot e o seguinte:
  - churn: clientes ativos que passam a ter Churn = Yes;
  - permanência: clientes ativos ganham 1 mês de tenure (limite de 72, o teto das faixas)
    e o TotalCharges acumula a mensalidade;
  - SCD Tipo 2: mudança de idoso, parceiro ou dependentes (história que importa);
  - SCD Tipo 1: correção de gênero (sobrescrever, sem guardar histórico);
  - contrato: clientes mensais migram para contrato anual (muda a chave na fato, não na dim_cliente);
  - clientes novos: IDs `SIM-S<n>-<seq>`, com tenure 0 e TotalCharges em branco.
"""
import json
from datetime import date
from pathlib import Path

import numpy as np
import pandas as pd

from src.config import DATAS_SIMULADAS, DIR_SIMULACAO, PREFIXO_SIMULADO, SEMENTE
from src.extraction.leitura import CAMINHO_CSV

LIMITE_TENURE = 72

# Um dicionário por snapshot simulado (na ordem de DATAS_SIMULADAS).
PARAMETROS = [
    dict(churn_novos=120, parceiro=60, dependentes=50, ambos=10, idoso=30,
         genero=25, contrato=100, novos=80, segunda_mudanca=0),
    dict(churn_novos=100, parceiro=40, dependentes=40, ambos=10, idoso=25,
         genero=15, contrato=80, novos=60, segunda_mudanca=20),
]


def _ler_base() -> pd.DataFrame:
    return pd.read_csv(CAMINHO_CSV, dtype=str, keep_default_na=False)


def _sortear(rng, ids: list, n: int) -> list:
    if n == 0:
        return []
    if len(ids) < n:
        raise ValueError(f"Pool com {len(ids)} clientes não comporta {n} sorteios")
    return [str(i) for i in rng.choice(np.array(ids), size=n, replace=False)]


def _proximo_snapshot(anterior, modelo, rng, par, n_snap, mudaram_antes):
    df = anterior.copy().set_index("customerID")

    # 1. churn: clientes ativos que cancelam
    ativos = list(df.index[df["Churn"] == "No"])
    churn_ids = _sortear(rng, ativos, par["churn_novos"])
    df.loc[churn_ids, "Churn"] = "Yes"

    # 2. permanência: quem segue ativo ganha 1 mês (até o teto de 72)
    avanca = (df["Churn"] == "No") & (df["tenure"].astype(int) < LIMITE_TENURE)
    mensal = df.loc[avanca, "MonthlyCharges"].astype(float)
    total_ant = pd.to_numeric(df.loc[avanca, "TotalCharges"].str.strip(), errors="coerce")
    df.loc[avanca, "TotalCharges"] = (total_ant.fillna(0) + mensal).map(lambda v: f"{v:.2f}")
    df.loc[avanca, "tenure"] = (df.loc[avanca, "tenure"].astype(int) + 1).astype(str)

    # 3. mudanças de atributo (conjuntos disjuntos, só entre clientes ativos)
    ativos_set = set(df.index[df["Churn"] == "No"])
    usados = set()

    def livres(mascara):
        return [i for i in df.index[mascara] if i in ativos_set and i not in usados]

    def aplicar(ids, coluna, valor):
        df.loc[ids, coluna] = valor
        usados.update(ids)

    ambos = _sortear(rng, livres((df["Partner"] == "No") & (df["Dependents"] == "No")), par["ambos"])
    aplicar(ambos, "Partner", "Yes")
    aplicar(ambos, "Dependents", "Yes")

    candidatos_2a = [i for i in mudaram_antes if i in ativos_set and i not in usados
                     and df.at[i, "Dependents"] == "No"]
    segunda = _sortear(rng, candidatos_2a, par["segunda_mudanca"])
    aplicar(segunda, "Dependents", "Yes")

    so_parceiro = _sortear(rng, livres(df["Partner"] == "No"), par["parceiro"])
    aplicar(so_parceiro, "Partner", "Yes")

    so_dep = _sortear(rng, livres(df["Dependents"] == "No"), par["dependentes"])
    aplicar(so_dep, "Dependents", "Yes")

    idosos = _sortear(rng, livres(df["SeniorCitizen"] == "0"), par["idoso"])
    aplicar(idosos, "SeniorCitizen", "1")

    # 4. SCD Tipo 1: correção de gênero
    corrigidos = _sortear(rng, livres(df["gender"].notna()), par["genero"])
    df.loc[corrigidos, "gender"] = df.loc[corrigidos, "gender"].map({"Male": "Female", "Female": "Male"})
    usados.update(corrigidos)

    # 5. contrato: mensal -> anual (pode coincidir com os grupos acima)
    mensais = [i for i in df.index[df["Contract"] == "Month-to-month"] if i in ativos_set]
    migraram = _sortear(rng, mensais, par["contrato"])
    df.loc[migraram, "Contract"] = "One year"

    # 6. clientes novos (tenure 0, sem total acumulado)
    posicoes = rng.choice(len(modelo), size=par["novos"], replace=False)
    novos = modelo.iloc[sorted(int(p) for p in posicoes)].copy()
    novos["customerID"] = [f"SIM-S{n_snap}-{k + 1:03d}" for k in range(len(novos))]
    novos["tenure"] = "0"
    novos["TotalCharges"] = " "
    novos["Churn"] = "No"
    resultado = pd.concat([df.reset_index(), novos.reset_index(drop=True)], ignore_index=True)
    resultado = resultado[list(anterior.columns)]

    info = {
        "novos": par["novos"],
        "churn_novos": par["churn_novos"],
        "clientes_scd2": len(ambos) + len(segunda) + len(so_parceiro) + len(so_dep) + len(idosos),
        "clientes_scd1": len(corrigidos),
        "migraram_contrato": len(migraram),
    }
    return resultado, info, ambos + so_parceiro


def gerar_snapshots(destino: Path = DIR_SIMULACAO, semente: int = SEMENTE) -> list[dict]:
    """Gera os snapshots simulados e o manifesto. Reprodutível: mesma semente, mesmos arquivos."""
    destino.mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(semente)
    base_real = _ler_base()
    atual = base_real
    mudaram: list = []
    manifesto = []
    for n_snap, (ref, par) in enumerate(zip(DATAS_SIMULADAS, PARAMETROS), start=2):
        atual, info, mudaram = _proximo_snapshot(atual, base_real, rng, par, n_snap, mudaram)
        arquivo = destino / f"{PREFIXO_SIMULADO}{ref.isoformat()}.csv"
        atual.to_csv(arquivo, index=False, encoding="utf-8")
        manifesto.append({
            "aviso": "DADOS SIMULADOS - não representam clientes reais",
            "arquivo": arquivo.name,
            "data_referencia": ref.isoformat(),
            "linhas": len(atual),
            **info,
        })
    (destino / "manifesto.json").write_text(
        json.dumps(manifesto, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    return manifesto


def carregar_manifesto(destino: Path = DIR_SIMULACAO) -> list[dict]:
    return json.loads((destino / "manifesto.json").read_text(encoding="utf-8"))


if __name__ == "__main__":
    for item in gerar_snapshots():
        print(item)
