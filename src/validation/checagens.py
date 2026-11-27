import pandas as pd


def validar_preparo(df_original: pd.DataFrame, df_proc: pd.DataFrame) -> None:
    if len(df_proc) != len(df_original):
        raise ValueError("Número de linhas mudou na preparação")
    if df_proc["customerID"].duplicated().sum() != 0:
        raise ValueError("customerID duplicado")
    if df_proc["Churn_flag"].isna().sum() != 0:
        raise ValueError("Churn com valor fora de Yes/No")
    if df_proc["TotalCharges"].isna().sum() != (df_proc["tenure"] == 0).sum():
        raise ValueError("TotalCharges vazio não coincide com tenure == 0")