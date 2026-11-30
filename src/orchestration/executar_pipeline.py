"""Pipeline completo: Staging -> (simulação opcional) -> DW -> verificações.

Uso:
    python -m src.orchestration.executar_pipeline                # só o arquivo real
    python -m src.orchestration.executar_pipeline --simulacao    # inclui snapshots SIMULADOS

Códigos de saída: 0 sucesso | 1 erro de execução | 2 divergência nas verificações.
"""
import argparse
import sys
from datetime import date

from src.config import DATA_REFERENCIA_REAL, DIR_SIMULACAO
from src.extraction.leitura import CAMINHO_CSV
from src.loading.carga_dw import carregar_dw
from src.loading.carga_staging import ArquivoJaCarregado, carregar_staging
from src.simulation.gerar_snapshots import carregar_manifesto, gerar_snapshots
from src.validation.historico import validar_historico
from src.validation.reconciliacao import reconciliar_todos

COD_OK, COD_ERRO, COD_DIVERGENCIA = 0, 1, 2


def _staging(caminho, data_referencia, simulado) -> None:
    rotulo = "SIMULADO" if simulado else "real"
    try:
        id_lote = carregar_staging(caminho, data_referencia, simulado)
        print(f"      {caminho.name} ({rotulo}, ref. {data_referencia}): lote {id_lote}")
    except ArquivoJaCarregado as aviso:
        print(f"      aviso: {aviso}. Staging mantida.")


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description="Pipeline do Data Warehouse Telco")
    parser.add_argument("--simulacao", action="store_true",
                        help="inclui os snapshots SIMULADOS (histórico e carga incremental)")
    args = parser.parse_args(argv)

    try:
        print("[1/4] Staging (arquivo real)")
        _staging(CAMINHO_CSV, DATA_REFERENCIA_REAL, False)

        if args.simulacao:
            print("[2/4] Simulação (DADOS SIMULADOS, não representam clientes reais)")
            if not (DIR_SIMULACAO / "manifesto.json").exists():
                gerar_snapshots()
            for item in carregar_manifesto():
                _staging(DIR_SIMULACAO / item["arquivo"], date.fromisoformat(item["data_referencia"]), True)
        else:
            print("[2/4] Simulação: ignorada (use --simulacao)")

        print("[3/4] Data Warehouse")
        resumos = carregar_dw()
        if not resumos:
            print("      DW em dia: nenhum lote pendente")
        for r in resumos:
            print(f"      {r}")

        print("[4/4] Verificações")
        reconciliacao = reconciliar_todos()
        historico = validar_historico()
    except Exception as erro:
        print(f"ERRO: {type(erro).__name__}: {erro}", file=sys.stderr)
        return COD_ERRO

    for item in reconciliacao:
        marca = "SIM" if item["simulado"] else "real"
        situacao = "OK" if item["ok"] else "DIVERGENTE"
        print(f"      lote {item['lote']} ({marca}) {item['metrica']:<19} "
              f"pandas={item['pandas']}  dw={item['dw']}  {situacao}")
    for item in historico:
        situacao = "OK" if item["ok"] else "FALHOU"
        print(f"      {item['verificacao']:<62} esperado={item['esperado']}  obtido={item['obtido']}  {situacao}")

    if not all(i["ok"] for i in reconciliacao + historico):
        print("ERRO: há divergência entre o DW e o gabarito.", file=sys.stderr)
        return COD_DIVERGENCIA

    print("Pipeline concluído com sucesso.")
    return COD_OK


if __name__ == "__main__":
    sys.exit(main())
