import pandas as pd


def preparar_telco(df: pd.DataFrame) -> pd.DataFrame:
    df_proc = df.copy()
    df_proc["TotalCharges"] = pd.to_numeric(df_proc["TotalCharges"], errors="coerce")
    df_proc["Churn_flag"] = df_proc["Churn"].map({"Yes": 1, "No": 0})
    return df_proc