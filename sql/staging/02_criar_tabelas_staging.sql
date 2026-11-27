USE Projeto_Telco;

CREATE TABLE stg.telco_clientes(
	customerID VARCHAR(50),
	gender VARCHAR(50),
	SeniorCitizen VARCHAR(50),
	[Partner] VARCHAR(50),
	Dependents VARCHAR(50),
	tenure VARCHAR(50),
	PhoneService VARCHAR(50),
	MultipleLines VARCHAR(50),
	InternetService VARCHAR(50),
	OnlineSecurity VARCHAR(50),
	OnlineBackup VARCHAR(50),
	DeviceProtection VARCHAR(50),
	TechSupport VARCHAR(50),
	StreamingTV VARCHAR(50),
	StreamingMovies VARCHAR(50),
	[Contract] VARCHAR(50),
	PaperlessBilling VARCHAR(50),
	PaymentMethod VARCHAR(50),
	MonthlyCharges VARCHAR(50),
	TotalCharges VARCHAR(50),
	Churn VARCHAR(50),

	--controle
	id_lote INT NOT NULL ,
    data_carga DATETIME2  NOT NULL DEFAULT SYSDATETIME(),
    arquivo_origem VARCHAR(50)

);
GO

USE Projeto_Telco;
GO

CREATE TABLE stg.controle_lote (
    id_lote          INT IDENTITY(1,1) PRIMARY KEY,
    arquivo_origem   VARCHAR(100) NOT NULL,
    data_inicio      DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
    data_fim         DATETIME2 NULL,
    linhas_lidas     INT NULL,
    linhas_carregadas INT NULL,
    status           VARCHAR(20) NOT NULL DEFAULT 'EM_ANDAMENTO'
);
GO