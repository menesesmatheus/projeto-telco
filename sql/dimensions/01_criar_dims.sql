USE Projeto_Telco;
create table dw.dim_contrato (
	sk_contrato INT IDENTITY(1,1) PRIMARY KEY,
	contrato VARCHAR(28) NOT NULL,
	CONSTRAINT uq_dim_contrato_contrato UNIQUE (contrato)
)
GO

create table dw.dim_pagamento (
	sk_pagamento INT IDENTITY(1,1) PRIMARY KEY,
	fatura_digital VARCHAR(6) NOT NULL,
	forma_pagamento VARCHAR(35) NOT NULL,
	CONSTRAINT uq_pagamento_fatura_forma UNIQUE (fatura_digital, forma_pagamento)
)
GO

CREATE TABLE dw.dim_faixa_permanencia (
    sk_faixa_permanencia INT IDENTITY(1,1) PRIMARY KEY,
    rotulo               VARCHAR(20) NOT NULL,
    meses_min            INT         NOT NULL,
    meses_max            INT         NOT NULL,
    ordem                TINYINT     NOT NULL,
    CONSTRAINT uq_dim_faixa_permanencia_rotulo UNIQUE (rotulo),
    CONSTRAINT uq_dim_faixa_permanencia_ordem  UNIQUE (ordem),
    CONSTRAINT ck_dim_faixa_permanencia_limites CHECK (meses_min <= meses_max)
);
GO

CREATE TABLE dw.dim_servico (
    sk_servico           INT IDENTITY(1,1) PRIMARY KEY,
    servico_telefone     VARCHAR(30) NOT NULL,
    multiplas_linhas     VARCHAR(30) NOT NULL,
    servico_internet     VARCHAR(30) NOT NULL,
    seguranca_online     VARCHAR(30) NOT NULL,
    backup_online        VARCHAR(30) NOT NULL,
    protecao_dispositivo VARCHAR(30) NOT NULL,
    suporte_tecnico      VARCHAR(30) NOT NULL,
    streaming_tv         VARCHAR(30) NOT NULL,
    streaming_filmes     VARCHAR(30) NOT NULL,
    CONSTRAINT uq_dim_servico_combinacao UNIQUE (
        servico_telefone, multiplas_linhas, servico_internet,
        seguranca_online, backup_online, protecao_dispositivo,
        suporte_tecnico, streaming_tv, streaming_filmes
    )
);
GO

CREATE TABLE dw.dim_cliente (
    sk_cliente    INT IDENTITY(1,1) PRIMARY KEY,
    customer_id   VARCHAR(20) NOT NULL,
    genero        VARCHAR(10) NOT NULL,
    idoso         TINYINT     NOT NULL,
    parceiro      VARCHAR(3)  NOT NULL,
    dependentes   VARCHAR(3)  NOT NULL,
    CONSTRAINT uq_dim_cliente_customer_id UNIQUE (customer_id),
    CONSTRAINT ck_dim_cliente_idoso CHECK (idoso IN (0, 1))
);
GO