import sys

from src.loading.carga_dw import carregar_dw
from src.loading.carga_staging import ArquivoJaCarregado, carregar_staging
from src.validation.reconciliacao import reconciliar

COD_OK = 0
COD_ERRO = 1
COD_DIVERGENCIA = 2


def main() -> int:
    try:
        print("[1/3] Staging")
        try:
            id_lote = carregar_staging()
            print(f"      lote {id_lote} carregado")
        except ArquivoJaCarregado as aviso:
            print(f"      aviso: {aviso}. Staging mantida; seguindo para o DW.")

        print("[2/3] Data Warehouse")
        resumo = carregar_dw()
        print(f"      {resumo}")

        print("[3/3] Reconciliação")
        relatorio = reconciliar()
    except Exception as erro:
        print(f"ERRO: {type(erro).__name__}: {erro}", file=sys.stderr)
        return COD_ERRO

    for item in relatorio:
        situacao = "OK" if item["ok"] else "DIVERGENTE"
        print(f"      {item['metrica']:<20} pandas={item['pandas']}  dw={item['dw']}  {situacao}")

    if not all(item["ok"] for item in relatorio):
        print("ERRO: o DW não bate com o gabarito do Pandas.", file=sys.stderr)
        return COD_DIVERGENCIA

    print("Pipeline concluído com sucesso.")
    return COD_OK


if __name__ == "__main__":
    sys.exit(main())