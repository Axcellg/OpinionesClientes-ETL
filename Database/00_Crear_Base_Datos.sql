/* =====================================================================
   Proyecto : Sistema de Análisis de Opiniones de Clientes
   Script   : 01_crear_base_datos.sql
   Motor    : Microsoft SQL Server 2019 o superior (T-SQL)
   Autor    : Axcell Gabriel Hernández (2025-1260)
   Materia  : Electiva 1 - Introducción a Big Data (2026-C-3)
   Contenido: creación de la base de datos, esquemas, tablas de staging,
              tablas del modelo, llaves primarias, llaves foráneas,
              restricciones CHECK/UNIQUE, índices y datos de catálogo.
   ===================================================================== */

USE master;
GO

IF DB_ID(N'OpinionesClientesDB') IS NOT NULL
BEGIN
    ALTER DATABASE OpinionesClientesDB SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE OpinionesClientesDB;
END
GO

CREATE DATABASE OpinionesClientesDB;
GO

USE OpinionesClientesDB;
GO

/* ---------------------------------------------------------------------
   Esquemas
   stg : copia fiel de los CSV, todo como texto y sin llaves foráneas.
   dbo : modelo relacional con integridad referencial.
   --------------------------------------------------------------------- */
CREATE SCHEMA stg;
GO

/* =====================================================================
   1. TABLAS DE STAGING (una por archivo CSV)
   ===================================================================== */

CREATE TABLE stg.Clients (
    IdCliente   NVARCHAR(20)   NULL,
    Nombre      NVARCHAR(150)  NULL,
    Email       NVARCHAR(200)  NULL
);

CREATE TABLE stg.Products (
    IdProducto  NVARCHAR(20)   NULL,
    Nombre      NVARCHAR(150)  NULL,
    Categoria   NVARCHAR(60)   NULL
);

CREATE TABLE stg.FuenteDatos (
    IdFuente    NVARCHAR(20)   NULL,
    TipoFuente  NVARCHAR(40)   NULL,
    FechaCarga  NVARCHAR(20)   NULL
);

CREATE TABLE stg.Surveys (
    IdOpinion           NVARCHAR(20)   NULL,
    IdCliente           NVARCHAR(20)   NULL,
    IdProducto          NVARCHAR(20)   NULL,
    Fecha               NVARCHAR(20)   NULL,
    Comentario          NVARCHAR(1000) NULL,
    Clasificacion       NVARCHAR(30)   NULL,
    PuntajeSatisfaccion NVARCHAR(10)   NULL,
    Fuente              NVARCHAR(50)   NULL
);

CREATE TABLE stg.WebReviews (
    IdReview    NVARCHAR(20)   NULL,
    IdCliente   NVARCHAR(20)   NULL,
    IdProducto  NVARCHAR(20)   NULL,
    Fecha       NVARCHAR(20)   NULL,
    Comentario  NVARCHAR(1000) NULL,
    Rating      NVARCHAR(10)   NULL
);

CREATE TABLE stg.SocialComments (
    IdComment   NVARCHAR(20)   NULL,
    IdCliente   NVARCHAR(20)   NULL,
    IdProducto  NVARCHAR(20)   NULL,
    Fuente      NVARCHAR(50)   NULL,
    Fecha       NVARCHAR(20)   NULL,
    Comentario  NVARCHAR(1000) NULL
);

-- Filas que no pasan las validaciones de integridad durante la transformación
CREATE TABLE stg.RegistroRechazado (
    IdRechazo     INT IDENTITY(1,1) NOT NULL,
    Origen        NVARCHAR(30)  NOT NULL,   -- Surveys, WebReviews, SocialComments
    CodigoOrigen  NVARCHAR(20)  NOT NULL,   -- Id de la fila en el CSV
    Motivo        NVARCHAR(200) NOT NULL,
    FechaRechazo  DATETIME2(0)  NOT NULL CONSTRAINT DF_RegistroRechazado_Fecha DEFAULT (SYSDATETIME()),
    CONSTRAINT PK_RegistroRechazado PRIMARY KEY (IdRechazo)
);
GO

/* =====================================================================
   2. TABLAS DE CATÁLOGO
   ===================================================================== */

CREATE TABLE dbo.Categoria (
    IdCategoria  SMALLINT IDENTITY(1,1) NOT NULL,
    Nombre       NVARCHAR(50) NOT NULL,
    CONSTRAINT PK_Categoria PRIMARY KEY (IdCategoria),
    CONSTRAINT UQ_Categoria_Nombre UNIQUE (Nombre)
);

CREATE TABLE dbo.TipoFuente (
    IdTipoFuente TINYINT IDENTITY(1,1) NOT NULL,
    Nombre       NVARCHAR(30) NOT NULL,
    CONSTRAINT PK_TipoFuente PRIMARY KEY (IdTipoFuente),
    CONSTRAINT UQ_TipoFuente_Nombre UNIQUE (Nombre)
);

CREATE TABLE dbo.Clasificacion (
    IdClasificacion TINYINT NOT NULL,
    Nombre          NVARCHAR(20) NOT NULL,
    CONSTRAINT PK_Clasificacion PRIMARY KEY (IdClasificacion),
    CONSTRAINT UQ_Clasificacion_Nombre UNIQUE (Nombre)
);

CREATE TABLE dbo.RedSocial (
    IdRedSocial  TINYINT IDENTITY(1,1) NOT NULL,
    Nombre       NVARCHAR(30) NOT NULL,
    CONSTRAINT PK_RedSocial PRIMARY KEY (IdRedSocial),
    CONSTRAINT UQ_RedSocial_Nombre UNIQUE (Nombre)
);
GO

/* =====================================================================
   3. TABLAS MAESTRAS
   ===================================================================== */

CREATE TABLE dbo.Cliente (
    IdCliente    INT NOT NULL,              -- mismo Id del CSV (C007 -> 7)
    Nombre       NVARCHAR(100) NOT NULL,
    Email        NVARCHAR(150) NOT NULL,
    CONSTRAINT PK_Cliente PRIMARY KEY (IdCliente),
    CONSTRAINT UQ_Cliente_Email UNIQUE (Email),
    CONSTRAINT CK_Cliente_Email CHECK (Email LIKE N'%_@_%._%')
);

CREATE TABLE dbo.Producto (
    IdProducto   INT NOT NULL,              -- mismo Id del CSV (P016 -> 16)
    Nombre       NVARCHAR(100) NOT NULL,
    IdCategoria  SMALLINT NOT NULL,
    CONSTRAINT PK_Producto PRIMARY KEY (IdProducto),
    CONSTRAINT FK_Producto_Categoria FOREIGN KEY (IdCategoria)
        REFERENCES dbo.Categoria (IdCategoria)
);

CREATE TABLE dbo.FuenteDatos (
    IdFuente     VARCHAR(10) NOT NULL,      -- F001, F002, ...
    IdTipoFuente TINYINT NOT NULL,
    FechaCarga   DATE NOT NULL,
    CONSTRAINT PK_FuenteDatos PRIMARY KEY (IdFuente),
    CONSTRAINT FK_FuenteDatos_TipoFuente FOREIGN KEY (IdTipoFuente)
        REFERENCES dbo.TipoFuente (IdTipoFuente)
);
GO

/* =====================================================================
   4. OPINIONES (supertipo) Y SUS SUBTIPOS
   Opinion guarda lo común a las tres fuentes. Encuesta, ResenaWeb y
   ComentarioSocial guardan lo propio de cada una y comparten la PK.
   La columna TipoOpinion + la FK compuesta impiden, por ejemplo, que una
   opinión registrada como reseña web aparezca también como encuesta.
   ===================================================================== */

CREATE TABLE dbo.Opinion (
    IdOpinion       INT IDENTITY(1,1) NOT NULL,
    TipoOpinion     CHAR(1)       NOT NULL,  -- E = Encuesta, W = Reseña web, S = Comentario social
    CodigoOrigen    VARCHAR(20)   NOT NULL,  -- Id original del CSV (1, W0001, T0001)
    IdCliente       INT           NULL,      -- NULL solo en comentarios sociales anónimos
    IdProducto      INT           NOT NULL,
    IdFuente        VARCHAR(10)   NOT NULL,
    IdClasificacion TINYINT       NULL,      -- NULL: aún sin clasificar
    Fecha           DATE          NOT NULL,
    Comentario      NVARCHAR(500) NOT NULL,
    FechaRegistro   DATETIME2(0)  NOT NULL CONSTRAINT DF_Opinion_FechaRegistro DEFAULT (SYSDATETIME()),
    CONSTRAINT PK_Opinion PRIMARY KEY (IdOpinion),
    CONSTRAINT UQ_Opinion_Id_Tipo UNIQUE (IdOpinion, TipoOpinion),
    CONSTRAINT UQ_Opinion_Origen UNIQUE (TipoOpinion, CodigoOrigen),
    CONSTRAINT CK_Opinion_Tipo CHECK (TipoOpinion IN ('E', 'W', 'S')),
    CONSTRAINT CK_Opinion_ClienteRequerido CHECK (TipoOpinion = 'S' OR IdCliente IS NOT NULL),
    CONSTRAINT FK_Opinion_Cliente FOREIGN KEY (IdCliente)
        REFERENCES dbo.Cliente (IdCliente),
    CONSTRAINT FK_Opinion_Producto FOREIGN KEY (IdProducto)
        REFERENCES dbo.Producto (IdProducto),
    CONSTRAINT FK_Opinion_FuenteDatos FOREIGN KEY (IdFuente)
        REFERENCES dbo.FuenteDatos (IdFuente),
    CONSTRAINT FK_Opinion_Clasificacion FOREIGN KEY (IdClasificacion)
        REFERENCES dbo.Clasificacion (IdClasificacion)
);

CREATE TABLE dbo.Encuesta (
    IdOpinion           INT NOT NULL,
    TipoOpinion         CHAR(1) NOT NULL CONSTRAINT DF_Encuesta_Tipo DEFAULT ('E'),
    PuntajeSatisfaccion TINYINT NOT NULL,
    CanalEncuesta       NVARCHAR(30) NOT NULL CONSTRAINT DF_Encuesta_Canal DEFAULT (N'EncuestaInterna'),
    CONSTRAINT PK_Encuesta PRIMARY KEY (IdOpinion),
    CONSTRAINT CK_Encuesta_Tipo CHECK (TipoOpinion = 'E'),
    CONSTRAINT CK_Encuesta_Puntaje CHECK (PuntajeSatisfaccion BETWEEN 1 AND 5),
    CONSTRAINT FK_Encuesta_Opinion FOREIGN KEY (IdOpinion, TipoOpinion)
        REFERENCES dbo.Opinion (IdOpinion, TipoOpinion) ON DELETE CASCADE
);

CREATE TABLE dbo.ResenaWeb (
    IdOpinion    INT NOT NULL,
    TipoOpinion  CHAR(1) NOT NULL CONSTRAINT DF_ResenaWeb_Tipo DEFAULT ('W'),
    Rating       TINYINT NOT NULL,
    CONSTRAINT PK_ResenaWeb PRIMARY KEY (IdOpinion),
    CONSTRAINT CK_ResenaWeb_Tipo CHECK (TipoOpinion = 'W'),
    CONSTRAINT CK_ResenaWeb_Rating CHECK (Rating BETWEEN 1 AND 5),
    CONSTRAINT FK_ResenaWeb_Opinion FOREIGN KEY (IdOpinion, TipoOpinion)
        REFERENCES dbo.Opinion (IdOpinion, TipoOpinion) ON DELETE CASCADE
);

CREATE TABLE dbo.ComentarioSocial (
    IdOpinion    INT NOT NULL,
    TipoOpinion  CHAR(1) NOT NULL CONSTRAINT DF_ComentarioSocial_Tipo DEFAULT ('S'),
    IdRedSocial  TINYINT NOT NULL,
    CONSTRAINT PK_ComentarioSocial PRIMARY KEY (IdOpinion),
    CONSTRAINT CK_ComentarioSocial_Tipo CHECK (TipoOpinion = 'S'),
    CONSTRAINT FK_ComentarioSocial_Opinion FOREIGN KEY (IdOpinion, TipoOpinion)
        REFERENCES dbo.Opinion (IdOpinion, TipoOpinion) ON DELETE CASCADE,
    CONSTRAINT FK_ComentarioSocial_RedSocial FOREIGN KEY (IdRedSocial)
        REFERENCES dbo.RedSocial (IdRedSocial)
);
GO

/* =====================================================================
   5. ÍNDICES SOBRE LLAVES FORÁNEAS Y COLUMNAS DE FILTRO
   ===================================================================== */
CREATE INDEX IX_Producto_Categoria         ON dbo.Producto (IdCategoria);
CREATE INDEX IX_FuenteDatos_TipoFuente     ON dbo.FuenteDatos (IdTipoFuente);
CREATE INDEX IX_Opinion_Cliente            ON dbo.Opinion (IdCliente);
CREATE INDEX IX_Opinion_Producto           ON dbo.Opinion (IdProducto);
CREATE INDEX IX_Opinion_Fuente             ON dbo.Opinion (IdFuente);
CREATE INDEX IX_Opinion_Clasificacion      ON dbo.Opinion (IdClasificacion);
CREATE INDEX IX_Opinion_Fecha              ON dbo.Opinion (Fecha);
CREATE INDEX IX_ComentarioSocial_RedSocial ON dbo.ComentarioSocial (IdRedSocial);
GO

/* =====================================================================
   6. DATOS DE CATÁLOGO
   (Categoria se llena desde products.csv en el script 03)
   ===================================================================== */
INSERT INTO dbo.TipoFuente (Nombre) VALUES (N'CSV'), (N'Web'), (N'Red Social');

INSERT INTO dbo.Clasificacion (IdClasificacion, Nombre)
VALUES (1, N'Positiva'), (2, N'Neutra'), (3, N'Negativa');

INSERT INTO dbo.RedSocial (Nombre) VALUES (N'Facebook'), (N'Instagram'), (N'Twitter');
GO

PRINT N'Base de datos OpinionesClientesDB creada correctamente.';
GO
