from src.extraction.leitura import RAIZ, ler_csv_bruto
from src.transformation.preparo import preparar_telco
from src.validation.checagens import validar_preparo


def main() -> None:
    df = ler_csv_bruto()
    df_proc = preparar_telco(df)
    validar_preparo(df, df_proc)

    destino = RAIZ / "data" / "processed" / "telco_preparado.csv"
    df_proc.to_csv(destino, index=False)
    print(f"Salvo: {destino} | linhas: {len(df_proc)} | colunas: {df_proc.shape[1]}")


if __name__ == "__main__":
    main()