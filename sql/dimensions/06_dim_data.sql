-- Dimensão de data: uma linha por dia, de 2026-01-01 a 2027-12-31 (730 linhas).
-- sk_data usa o formato yyyymmdd (ex.: 20260228). É a exceção habitual à chave
-- substituta sem significado: é legível, ordenável e estável.
USE Projeto_Telco;
GO

CREATE TABLE dw.dim_data (
    sk_data         INT          NOT NULL PRIMARY KEY,
    data            DATE         NOT NULL,
    ano             SMALLINT     NOT NULL,
    mes             TINYINT      NOT NULL,
    nome_mes        VARCHAR(12)  NOT NULL,
    trimestre       TINYINT      NOT NULL,
    ano_mes         CHAR(7)      NOT NULL,
    ultimo_dia_mes  BIT          NOT NULL,
    CONSTRAINT uq_dim_data_data UNIQUE (data)
);
GO

WITH calendario AS (
    SELECT CAST('2026-01-01' AS DATE) AS d
    UNION ALL
    SELECT DATEADD(DAY, 1, d) FROM calendario WHERE d < '2027-12-31'
)
INSERT INTO dw.dim_data (sk_data, data, ano, mes, nome_mes, trimestre, ano_mes, ultimo_dia_mes)
SELECT
    CAST(CONVERT(CHAR(8), c.d, 112) AS INT),
    c.d,
    YEAR(c.d),
    MONTH(c.d),
    CHOOSE(MONTH(c.d), 'janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho',
                       'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro'),
    DATEPART(QUARTER, c.d),
    CONVERT(CHAR(7), c.d, 120),
    CASE WHEN c.d = EOMONTH(c.d) THEN 1 ELSE 0 END
FROM calendario AS c
WHERE NOT EXISTS (SELECT 1 FROM dw.dim_data AS x WHERE x.data = c.d)
OPTION (MAXRECURSION 1000);
GO

SELECT COUNT(*) AS linhas, MIN(data) AS primeira, MAX(data) AS ultima FROM dw.dim_data;
GO
