/* =====================================================================
   Script_BaseDatos_Transaccional.sql
   Proyecto : Sistema de Análisis de Opiniones de Clientes (ITLA, Electiva 1)
   Autor    : Axcell Gabriel Hernández, 2025-1260
   Contenido: parte 1, creación de la base OpinionesClientesDB, esquemas stg y dbo,
              tablas, PK, FK y catálogos (00_Crear_Base_Datos.sql).
              Parte 2, ajustes para la carga, tablas de control, procedimientos
              almacenados y vistas (01_Transaccional.sql).
   AVISO    : la parte 1 borra la base si ya existe. No ejecutar sobre una base con datos.
   ===================================================================== */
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

GO
/* ========== PARTE 2: 01_Transaccional.sql ========== */
/* =====================================================================
   Proyecto : Sistema de Análisis de Opiniones de Clientes
   Script   : 01_Transaccional.sql
   Práctica : Carga de la base de datos transaccional (CSV -> stg -> dbo)
   Autor    : Axcell Gabriel Hernández (2025-1260)
   Materia  : Electiva 1 - Introducción a Big Data (2026-C-3)
   Requisito: la base OpinionesClientesDB con los esquemas stg y dbo ya
              creados por 01_crear_base_datos.sql (actividad 3.1). Si no
              existe, este script crea la base vacía y avisa.
   Contenido:
     1. Ajustes de estructura (ALTER TABLE) para la carga del ETL.
     2. Tablas de control de ejecución de la carga.
     3. Procedimientos almacenados (registro, carga stg -> dbo, resumen).
     4. Vistas de consulta.
   Se puede ejecutar varias veces.
   ===================================================================== */

IF DB_ID(N'OpinionesClientesDB') IS NULL
BEGIN
    CREATE DATABASE OpinionesClientesDB;
    PRINT N'Base creada. Ejecute primero 01_crear_base_datos.sql de la actividad 3.1 para crear stg y dbo.';
END
GO

USE OpinionesClientesDB;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* =====================================================================
   1. AJUSTES DE ESTRUCTURA
   ===================================================================== */

-- Rechazos: se agrega la ejecución a la que pertenecen y la etapa
-- (Validacion = CSV, Integridad = stg -> dbo, DW = carga de facts).
IF COL_LENGTH(N'stg.RegistroRechazado', N'IdEjecucion') IS NULL
    ALTER TABLE stg.RegistroRechazado ADD IdEjecucion INT NULL;
IF COL_LENGTH(N'stg.RegistroRechazado', N'Etapa') IS NULL
    ALTER TABLE stg.RegistroRechazado ADD Etapa NVARCHAR(20) NULL;
ALTER TABLE stg.RegistroRechazado ALTER COLUMN Motivo NVARCHAR(400) NOT NULL;
ALTER TABLE stg.RegistroRechazado ALTER COLUMN CodigoOrigen NVARCHAR(60) NOT NULL;
GO

-- Clasificación calculada por el ETL para reseñas y comentarios
-- (los CSV de web y redes sociales no la traen).
IF COL_LENGTH(N'stg.WebReviews', N'Clasificacion') IS NULL
    ALTER TABLE stg.WebReviews ADD Clasificacion NVARCHAR(30) NULL;
IF COL_LENGTH(N'stg.SocialComments', N'Clasificacion') IS NULL
    ALTER TABLE stg.SocialComments ADD Clasificacion NVARCHAR(30) NULL;
GO

-- Unicidad en staging: el mismo Id no puede entrar dos veces en una carga.
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_stg_Clients_Id')
    CREATE UNIQUE INDEX UX_stg_Clients_Id ON stg.Clients (IdCliente) WHERE IdCliente IS NOT NULL;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_stg_Products_Id')
    CREATE UNIQUE INDEX UX_stg_Products_Id ON stg.Products (IdProducto) WHERE IdProducto IS NOT NULL;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_stg_FuenteDatos_Id')
    CREATE UNIQUE INDEX UX_stg_FuenteDatos_Id ON stg.FuenteDatos (IdFuente) WHERE IdFuente IS NOT NULL;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_stg_Surveys_Id')
    CREATE UNIQUE INDEX UX_stg_Surveys_Id ON stg.Surveys (IdOpinion) WHERE IdOpinion IS NOT NULL;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_stg_WebReviews_Id')
    CREATE UNIQUE INDEX UX_stg_WebReviews_Id ON stg.WebReviews (IdReview) WHERE IdReview IS NOT NULL;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_stg_SocialComments_Id')
    CREATE UNIQUE INDEX UX_stg_SocialComments_Id ON stg.SocialComments (IdComment) WHERE IdComment IS NOT NULL;
GO

-- Índice para la lectura incremental de la carga de facts (marca de agua).
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Opinion_FechaRegistro')
    CREATE INDEX IX_Opinion_FechaRegistro ON dbo.Opinion (FechaRegistro);
GO

/* =====================================================================
   2. CONTROL DE EJECUCIONES DE LA CARGA TRANSACCIONAL
   ===================================================================== */

IF OBJECT_ID(N'stg.EjecucionCarga', N'U') IS NULL
CREATE TABLE stg.EjecucionCarga (
    IdEjecucion   INT IDENTITY(1,1) NOT NULL,
    Proceso       NVARCHAR(40)  NOT NULL,
    FechaInicio   DATETIME2(0)  NOT NULL CONSTRAINT DF_EjecucionCarga_Inicio DEFAULT (SYSDATETIME()),
    FechaFin      DATETIME2(0)  NULL,
    Estado        NVARCHAR(15)  NOT NULL CONSTRAINT DF_EjecucionCarga_Estado DEFAULT (N'En curso'),
    MensajeError  NVARCHAR(2000) NULL,
    CONSTRAINT PK_EjecucionCarga PRIMARY KEY (IdEjecucion),
    CONSTRAINT CK_EjecucionCarga_Estado CHECK (Estado IN (N'En curso', N'Exitoso', N'Fallido'))
);
GO

IF OBJECT_ID(N'stg.ResumenCarga', N'U') IS NULL
CREATE TABLE stg.ResumenCarga (
    IdResumen     INT IDENTITY(1,1) NOT NULL,
    IdEjecucion   INT           NOT NULL,
    Etapa         NVARCHAR(20)  NOT NULL,   -- CSV -> stg, stg -> dbo
    Objeto        NVARCHAR(60)  NOT NULL,   -- archivo o tabla
    Procesados    INT           NOT NULL,
    Insertados    INT           NOT NULL,
    Duplicados    INT           NOT NULL,
    Rechazados    INT           NOT NULL,
    FechaRegistro DATETIME2(0)  NOT NULL CONSTRAINT DF_ResumenCarga_Fecha DEFAULT (SYSDATETIME()),
    CONSTRAINT PK_ResumenCarga PRIMARY KEY (IdResumen),
    CONSTRAINT FK_ResumenCarga_Ejecucion FOREIGN KEY (IdEjecucion) REFERENCES stg.EjecucionCarga (IdEjecucion)
);
GO

/* =====================================================================
   3. PROCEDIMIENTOS ALMACENADOS
   ===================================================================== */

-- 3.1 Abre una ejecución y devuelve su Id
CREATE OR ALTER PROCEDURE stg.usp_IniciarEjecucion
    @Proceso NVARCHAR(40),
    @IdEjecucion INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO stg.EjecucionCarga (Proceso) VALUES (@Proceso);
    SET @IdEjecucion = SCOPE_IDENTITY();
END
GO

-- 3.2 Cierra una ejecución
CREATE OR ALTER PROCEDURE stg.usp_FinalizarEjecucion
    @IdEjecucion INT,
    @Estado NVARCHAR(15),
    @MensajeError NVARCHAR(2000) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE stg.EjecucionCarga
       SET FechaFin = SYSDATETIME(), Estado = @Estado, MensajeError = @MensajeError
     WHERE IdEjecucion = @IdEjecucion;
END
GO

-- 3.3 Vacía las tablas de staging antes de una nueva carga de CSV
CREATE OR ALTER PROCEDURE stg.usp_LimpiarStaging
AS
BEGIN
    SET NOCOUNT ON;
    TRUNCATE TABLE stg.Clients;
    TRUNCATE TABLE stg.Products;
    TRUNCATE TABLE stg.FuenteDatos;
    TRUNCATE TABLE stg.Surveys;
    TRUNCATE TABLE stg.WebReviews;
    TRUNCATE TABLE stg.SocialComments;
END
GO

-- 3.4 Registra un rechazo con su motivo
CREATE OR ALTER PROCEDURE stg.usp_RegistrarRechazo
    @IdEjecucion INT,
    @Etapa NVARCHAR(20),
    @Origen NVARCHAR(30),
    @CodigoOrigen NVARCHAR(60),
    @Motivo NVARCHAR(400)
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO stg.RegistroRechazado (IdEjecucion, Etapa, Origen, CodigoOrigen, Motivo)
    VALUES (@IdEjecucion, @Etapa, @Origen, LEFT(ISNULL(NULLIF(@CodigoOrigen, N''), N'(sin id)'), 60), LEFT(@Motivo, 400));
END
GO

-- 3.5 Guarda los conteos de un archivo o tabla
CREATE OR ALTER PROCEDURE stg.usp_RegistrarResumen
    @IdEjecucion INT,
    @Etapa NVARCHAR(20),
    @Objeto NVARCHAR(60),
    @Procesados INT,
    @Insertados INT,
    @Duplicados INT,
    @Rechazados INT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO stg.ResumenCarga (IdEjecucion, Etapa, Objeto, Procesados, Insertados, Duplicados, Rechazados)
    VALUES (@IdEjecucion, @Etapa, @Objeto, @Procesados, @Insertados, @Duplicados, @Rechazados);
END
GO

/* ---------------------------------------------------------------------
   3.6 Paso de stg a dbo. Un procedimiento por tabla destino, en el orden
   de las relaciones: Categoria, Producto, Cliente, FuenteDatos y luego
   Opinion con sus subtipos. Cada uno:
     - limpia y convierte los tipos de stg,
     - rechaza lo que rompe una regla (y lo registra con el motivo),
     - cuenta como duplicado lo que ya existe en dbo,
     - inserta el resto,
     - devuelve una fila con Procesados, Insertados, Duplicados, Rechazados.
   Si el llamador ya abrió una transacción, el procedimiento trabaja dentro
   de ella; si no, abre la suya. Cualquier error deshace y se relanza.
   --------------------------------------------------------------------- */

CREATE OR ALTER PROCEDURE dbo.usp_CargarCategoria
    @IdEjecucion INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION;

        DECLARE @c TABLE (Nombre NVARCHAR(60) PRIMARY KEY, Existe BIT);
        INSERT INTO @c (Nombre, Existe)
        SELECT x.Nombre, CASE WHEN EXISTS (SELECT 1 FROM dbo.Categoria k WHERE k.Nombre = x.Nombre) THEN 1 ELSE 0 END
        FROM (SELECT DISTINCT LTRIM(RTRIM(Categoria)) AS Nombre FROM stg.Products
              WHERE NULLIF(LTRIM(RTRIM(Categoria)), N'') IS NOT NULL) x;

        INSERT INTO dbo.Categoria (Nombre) SELECT Nombre FROM @c WHERE Existe = 0;
        DECLARE @ins INT = @@ROWCOUNT;

        SELECT N'dbo.Categoria' AS Tabla, COUNT(*) AS Procesados, @ins AS Insertados,
               SUM(CAST(Existe AS INT)) AS Duplicados, 0 AS Rechazados
        FROM @c;

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @tc = 0 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_CargarProducto
    @IdEjecucion INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION;

        SELECT  LTRIM(RTRIM(p.IdProducto))         AS Codigo,
                TRY_CAST(p.IdProducto AS INT)      AS IdProducto,
                LTRIM(RTRIM(p.Nombre))             AS Nombre,
                c.IdCategoria,
                CAST(NULL AS NVARCHAR(400))        AS Motivo,
                CAST(0 AS BIT)                     AS Duplicado
        INTO #p
        FROM stg.Products p
        LEFT JOIN dbo.Categoria c ON c.Nombre = LTRIM(RTRIM(p.Categoria));

        UPDATE #p SET Motivo = NULLIF(CONCAT_WS(N'; ',
            CASE WHEN IdProducto IS NULL THEN N'IdProducto no numérico' END,
            CASE WHEN ISNULL(Nombre, N'') = N'' THEN N'Nombre vacío' END,
            CASE WHEN IdCategoria IS NULL THEN N'Categoría inexistente' END), N'');

        UPDATE t SET Duplicado = 1 FROM #p t
        WHERE t.Motivo IS NULL AND EXISTS (SELECT 1 FROM dbo.Producto x WHERE x.IdProducto = t.IdProducto);

        INSERT INTO stg.RegistroRechazado (IdEjecucion, Etapa, Origen, CodigoOrigen, Motivo)
        SELECT @IdEjecucion, N'Integridad', N'Products', ISNULL(Codigo, N'(sin id)'), Motivo FROM #p WHERE Motivo IS NOT NULL;

        INSERT INTO dbo.Producto (IdProducto, Nombre, IdCategoria)
        SELECT IdProducto, Nombre, IdCategoria FROM #p WHERE Motivo IS NULL AND Duplicado = 0;
        DECLARE @ins INT = @@ROWCOUNT;

        SELECT N'dbo.Producto' AS Tabla, COUNT(*) AS Procesados, @ins AS Insertados,
               SUM(CASE WHEN Duplicado = 1 THEN 1 ELSE 0 END) AS Duplicados,
               SUM(CASE WHEN Motivo IS NOT NULL THEN 1 ELSE 0 END) AS Rechazados
        FROM #p;

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @tc = 0 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_CargarCliente
    @IdEjecucion INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION;

        SELECT  LTRIM(RTRIM(c.IdCliente))          AS Codigo,
                TRY_CAST(c.IdCliente AS INT)       AS IdCliente,
                LTRIM(RTRIM(c.Nombre))             AS Nombre,
                LOWER(LTRIM(RTRIM(c.Email)))       AS Email,
                CAST(NULL AS NVARCHAR(400))        AS Motivo,
                CAST(0 AS BIT)                     AS Duplicado
        INTO #c
        FROM stg.Clients c;

        UPDATE #c SET Motivo = NULLIF(CONCAT_WS(N'; ',
            CASE WHEN IdCliente IS NULL THEN N'IdCliente no numérico' END,
            CASE WHEN ISNULL(Nombre, N'') = N'' THEN N'Nombre vacío' END,
            CASE WHEN Email IS NULL OR Email NOT LIKE N'%_@_%._%' THEN N'Email inválido' END), N'');

        UPDATE t SET Duplicado = 1 FROM #c t
        WHERE t.Motivo IS NULL
          AND EXISTS (SELECT 1 FROM dbo.Cliente x WHERE x.IdCliente = t.IdCliente OR x.Email = t.Email);

        INSERT INTO stg.RegistroRechazado (IdEjecucion, Etapa, Origen, CodigoOrigen, Motivo)
        SELECT @IdEjecucion, N'Integridad', N'Clients', ISNULL(Codigo, N'(sin id)'), Motivo FROM #c WHERE Motivo IS NOT NULL;

        INSERT INTO dbo.Cliente (IdCliente, Nombre, Email)
        SELECT IdCliente, Nombre, Email FROM #c WHERE Motivo IS NULL AND Duplicado = 0;
        DECLARE @ins INT = @@ROWCOUNT;

        SELECT N'dbo.Cliente' AS Tabla, COUNT(*) AS Procesados, @ins AS Insertados,
               SUM(CASE WHEN Duplicado = 1 THEN 1 ELSE 0 END) AS Duplicados,
               SUM(CASE WHEN Motivo IS NOT NULL THEN 1 ELSE 0 END) AS Rechazados
        FROM #c;

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @tc = 0 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_CargarFuenteDatos
    @IdEjecucion INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION;

        SELECT  LTRIM(RTRIM(f.IdFuente))                AS IdFuente,
                t.IdTipoFuente,
                TRY_CONVERT(DATE, f.FechaCarga, 23)     AS FechaCarga,
                CAST(NULL AS NVARCHAR(400))             AS Motivo,
                CAST(0 AS BIT)                          AS Duplicado
        INTO #f
        FROM stg.FuenteDatos f
        LEFT JOIN dbo.TipoFuente t ON t.Nombre = LTRIM(RTRIM(f.TipoFuente));

        UPDATE #f SET Motivo = NULLIF(CONCAT_WS(N'; ',
            CASE WHEN ISNULL(IdFuente, N'') = N'' OR LEN(IdFuente) > 10 THEN N'IdFuente inválido' END,
            CASE WHEN IdTipoFuente IS NULL THEN N'Tipo de fuente inexistente' END,
            CASE WHEN FechaCarga IS NULL THEN N'Fecha de carga inválida' END), N'');

        UPDATE t SET Duplicado = 1 FROM #f t
        WHERE t.Motivo IS NULL AND EXISTS (SELECT 1 FROM dbo.FuenteDatos x WHERE x.IdFuente = t.IdFuente);

        INSERT INTO stg.RegistroRechazado (IdEjecucion, Etapa, Origen, CodigoOrigen, Motivo)
        SELECT @IdEjecucion, N'Integridad', N'FuenteDatos', ISNULL(IdFuente, N'(sin id)'), Motivo FROM #f WHERE Motivo IS NOT NULL;

        INSERT INTO dbo.FuenteDatos (IdFuente, IdTipoFuente, FechaCarga)
        SELECT IdFuente, IdTipoFuente, FechaCarga FROM #f WHERE Motivo IS NULL AND Duplicado = 0;
        DECLARE @ins INT = @@ROWCOUNT;

        SELECT N'dbo.FuenteDatos' AS Tabla, COUNT(*) AS Procesados, @ins AS Insertados,
               SUM(CASE WHEN Duplicado = 1 THEN 1 ELSE 0 END) AS Duplicados,
               SUM(CASE WHEN Motivo IS NOT NULL THEN 1 ELSE 0 END) AS Rechazados
        FROM #f;

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @tc = 0 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

-- Carga (FuenteDatos) más reciente de un tipo: se asigna a las opiniones,
-- porque los CSV de opiniones no traen IdFuente.
CREATE OR ALTER FUNCTION dbo.fn_FuenteVigente (@TipoFuente NVARCHAR(30))
RETURNS VARCHAR(10)
AS
BEGIN
    RETURN (SELECT TOP (1) fd.IdFuente
            FROM dbo.FuenteDatos fd
            JOIN dbo.TipoFuente t ON t.IdTipoFuente = fd.IdTipoFuente
            WHERE t.Nombre = @TipoFuente
            ORDER BY fd.FechaCarga DESC, fd.IdFuente DESC);
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_CargarEncuestas
    @IdEjecucion INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION;

        DECLARE @Fuente VARCHAR(10) = dbo.fn_FuenteVigente(N'CSV');
        IF @Fuente IS NULL THROW 50010, N'No hay una carga de tipo CSV en dbo.FuenteDatos.', 1;

        SELECT  LTRIM(RTRIM(s.IdOpinion))                  AS Codigo,
                TRY_CAST(s.IdCliente AS INT)               AS IdCliente,
                TRY_CAST(s.IdProducto AS INT)              AS IdProducto,
                TRY_CONVERT(DATE, s.Fecha, 23)             AS Fecha,
                LTRIM(RTRIM(s.Comentario))                 AS Comentario,
                cl.IdClasificacion,
                TRY_CAST(s.PuntajeSatisfaccion AS TINYINT) AS Puntaje,
                NULLIF(LTRIM(RTRIM(s.Fuente)), N'')        AS Canal,
                CAST(NULL AS NVARCHAR(400))                AS Motivo,
                CAST(0 AS BIT)                             AS Duplicado
        INTO #s
        FROM stg.Surveys s
        LEFT JOIN dbo.Clasificacion cl ON cl.Nombre = LTRIM(RTRIM(s.Clasificacion));

        UPDATE t SET Motivo = NULLIF(CONCAT_WS(N'; ',
            CASE WHEN NOT EXISTS (SELECT 1 FROM dbo.Cliente  c WHERE c.IdCliente  = t.IdCliente)  THEN N'Cliente inexistente' END,
            CASE WHEN NOT EXISTS (SELECT 1 FROM dbo.Producto p WHERE p.IdProducto = t.IdProducto) THEN N'Producto inexistente' END,
            CASE WHEN t.Fecha IS NULL THEN N'Fecha inválida' END,
            CASE WHEN t.Puntaje IS NULL OR t.Puntaje NOT BETWEEN 1 AND 5 THEN N'Puntaje fuera de rango' END,
            CASE WHEN ISNULL(t.Comentario, N'') = N'' OR LEN(t.Comentario) > 500 THEN N'Comentario vacío o muy largo' END), N'')
        FROM #s t;

        UPDATE t SET Duplicado = 1 FROM #s t
        WHERE t.Motivo IS NULL AND EXISTS (SELECT 1 FROM dbo.Opinion o WHERE o.TipoOpinion = 'E' AND o.CodigoOrigen = t.Codigo);

        INSERT INTO stg.RegistroRechazado (IdEjecucion, Etapa, Origen, CodigoOrigen, Motivo)
        SELECT @IdEjecucion, N'Integridad', N'Surveys', ISNULL(Codigo, N'(sin id)'), Motivo FROM #s WHERE Motivo IS NOT NULL;

        DECLARE @map TABLE (IdOpinion INT, Codigo VARCHAR(20));
        INSERT INTO dbo.Opinion (TipoOpinion, CodigoOrigen, IdCliente, IdProducto, IdFuente, IdClasificacion, Fecha, Comentario)
        OUTPUT inserted.IdOpinion, inserted.CodigoOrigen INTO @map (IdOpinion, Codigo)
        SELECT 'E', Codigo, IdCliente, IdProducto, @Fuente, IdClasificacion, Fecha, Comentario
        FROM #s WHERE Motivo IS NULL AND Duplicado = 0;
        DECLARE @ins INT = @@ROWCOUNT;

        INSERT INTO dbo.Encuesta (IdOpinion, PuntajeSatisfaccion, CanalEncuesta)
        SELECT m.IdOpinion, s.Puntaje, ISNULL(s.Canal, N'EncuestaInterna')
        FROM @map m JOIN #s s ON s.Codigo = m.Codigo;

        SELECT N'dbo.Opinion + dbo.Encuesta' AS Tabla, COUNT(*) AS Procesados, @ins AS Insertados,
               SUM(CASE WHEN Duplicado = 1 THEN 1 ELSE 0 END) AS Duplicados,
               SUM(CASE WHEN Motivo IS NOT NULL THEN 1 ELSE 0 END) AS Rechazados
        FROM #s;

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @tc = 0 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_CargarResenasWeb
    @IdEjecucion INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION;

        DECLARE @Fuente VARCHAR(10) = dbo.fn_FuenteVigente(N'Web');
        IF @Fuente IS NULL THROW 50011, N'No hay una carga de tipo Web en dbo.FuenteDatos.', 1;

        SELECT  LTRIM(RTRIM(w.IdReview))                                                    AS Codigo,
                TRY_CAST(CASE WHEN w.IdCliente  LIKE N'C%' THEN SUBSTRING(w.IdCliente, 2, 20)  ELSE w.IdCliente  END AS INT) AS IdCliente,
                TRY_CAST(CASE WHEN w.IdProducto LIKE N'P%' THEN SUBSTRING(w.IdProducto, 2, 20) ELSE w.IdProducto END AS INT) AS IdProducto,
                TRY_CONVERT(DATE, w.Fecha, 23)                                              AS Fecha,
                LTRIM(RTRIM(w.Comentario))                                                  AS Comentario,
                TRY_CAST(w.Rating AS TINYINT)                                               AS Rating,
                cl.IdClasificacion,
                CAST(NULL AS NVARCHAR(400))                                                 AS Motivo,
                CAST(0 AS BIT)                                                              AS Duplicado
        INTO #w
        FROM stg.WebReviews w
        LEFT JOIN dbo.Clasificacion cl ON cl.Nombre = LTRIM(RTRIM(w.Clasificacion));

        UPDATE t SET Motivo = NULLIF(CONCAT_WS(N'; ',
            CASE WHEN NOT EXISTS (SELECT 1 FROM dbo.Cliente  c WHERE c.IdCliente  = t.IdCliente)  THEN N'Cliente inexistente' END,
            CASE WHEN NOT EXISTS (SELECT 1 FROM dbo.Producto p WHERE p.IdProducto = t.IdProducto) THEN N'Producto inexistente' END,
            CASE WHEN t.Fecha IS NULL THEN N'Fecha inválida' END,
            CASE WHEN t.Rating IS NULL OR t.Rating NOT BETWEEN 1 AND 5 THEN N'Rating fuera de rango' END,
            CASE WHEN ISNULL(t.Comentario, N'') = N'' OR LEN(t.Comentario) > 500 THEN N'Comentario vacío o muy largo' END), N'')
        FROM #w t;

        UPDATE t SET Duplicado = 1 FROM #w t
        WHERE t.Motivo IS NULL AND EXISTS (SELECT 1 FROM dbo.Opinion o WHERE o.TipoOpinion = 'W' AND o.CodigoOrigen = t.Codigo);

        INSERT INTO stg.RegistroRechazado (IdEjecucion, Etapa, Origen, CodigoOrigen, Motivo)
        SELECT @IdEjecucion, N'Integridad', N'WebReviews', ISNULL(Codigo, N'(sin id)'), Motivo FROM #w WHERE Motivo IS NOT NULL;

        DECLARE @map TABLE (IdOpinion INT, Codigo VARCHAR(20));
        INSERT INTO dbo.Opinion (TipoOpinion, CodigoOrigen, IdCliente, IdProducto, IdFuente, IdClasificacion, Fecha, Comentario)
        OUTPUT inserted.IdOpinion, inserted.CodigoOrigen INTO @map (IdOpinion, Codigo)
        SELECT 'W', Codigo, IdCliente, IdProducto, @Fuente, IdClasificacion, Fecha, Comentario
        FROM #w WHERE Motivo IS NULL AND Duplicado = 0;
        DECLARE @ins INT = @@ROWCOUNT;

        INSERT INTO dbo.ResenaWeb (IdOpinion, Rating)
        SELECT m.IdOpinion, w.Rating FROM @map m JOIN #w w ON w.Codigo = m.Codigo;

        SELECT N'dbo.Opinion + dbo.ResenaWeb' AS Tabla, COUNT(*) AS Procesados, @ins AS Insertados,
               SUM(CASE WHEN Duplicado = 1 THEN 1 ELSE 0 END) AS Duplicados,
               SUM(CASE WHEN Motivo IS NOT NULL THEN 1 ELSE 0 END) AS Rechazados
        FROM #w;

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @tc = 0 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_CargarComentariosSociales
    @IdEjecucion INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION;

        DECLARE @Fuente VARCHAR(10) = dbo.fn_FuenteVigente(N'Red Social');
        IF @Fuente IS NULL THROW 50012, N'No hay una carga de tipo Red Social en dbo.FuenteDatos.', 1;

        SELECT  LTRIM(RTRIM(sc.IdComment))                                                   AS Codigo,
                NULLIF(LTRIM(RTRIM(sc.IdCliente)), N'')                                      AS CodCliente,
                TRY_CAST(CASE WHEN sc.IdCliente  LIKE N'C%' THEN SUBSTRING(sc.IdCliente, 2, 20)  ELSE sc.IdCliente  END AS INT) AS IdCliente,
                TRY_CAST(CASE WHEN sc.IdProducto LIKE N'P%' THEN SUBSTRING(sc.IdProducto, 2, 20) ELSE sc.IdProducto END AS INT) AS IdProducto,
                rs.IdRedSocial,
                TRY_CONVERT(DATE, sc.Fecha, 23)                                              AS Fecha,
                LTRIM(RTRIM(sc.Comentario))                                                  AS Comentario,
                cl.IdClasificacion,
                CAST(NULL AS NVARCHAR(400))                                                  AS Motivo,
                CAST(0 AS BIT)                                                               AS Duplicado
        INTO #sc
        FROM stg.SocialComments sc
        LEFT JOIN dbo.RedSocial rs     ON rs.Nombre = LTRIM(RTRIM(sc.Fuente))
        LEFT JOIN dbo.Clasificacion cl ON cl.Nombre = LTRIM(RTRIM(sc.Clasificacion));

        UPDATE t SET Motivo = NULLIF(CONCAT_WS(N'; ',
            CASE WHEN t.CodCliente IS NOT NULL
                  AND NOT EXISTS (SELECT 1 FROM dbo.Cliente c WHERE c.IdCliente = t.IdCliente)   THEN N'Cliente inexistente' END,
            CASE WHEN NOT EXISTS (SELECT 1 FROM dbo.Producto p WHERE p.IdProducto = t.IdProducto) THEN N'Producto inexistente' END,
            CASE WHEN t.IdRedSocial IS NULL THEN N'Red social no reconocida' END,
            CASE WHEN t.Fecha IS NULL THEN N'Fecha inválida' END,
            CASE WHEN ISNULL(t.Comentario, N'') = N'' OR LEN(t.Comentario) > 500 THEN N'Comentario vacío o muy largo' END), N'')
        FROM #sc t;

        UPDATE t SET Duplicado = 1 FROM #sc t
        WHERE t.Motivo IS NULL AND EXISTS (SELECT 1 FROM dbo.Opinion o WHERE o.TipoOpinion = 'S' AND o.CodigoOrigen = t.Codigo);

        INSERT INTO stg.RegistroRechazado (IdEjecucion, Etapa, Origen, CodigoOrigen, Motivo)
        SELECT @IdEjecucion, N'Integridad', N'SocialComments', ISNULL(Codigo, N'(sin id)'), Motivo FROM #sc WHERE Motivo IS NOT NULL;

        DECLARE @map TABLE (IdOpinion INT, Codigo VARCHAR(20));
        INSERT INTO dbo.Opinion (TipoOpinion, CodigoOrigen, IdCliente, IdProducto, IdFuente, IdClasificacion, Fecha, Comentario)
        OUTPUT inserted.IdOpinion, inserted.CodigoOrigen INTO @map (IdOpinion, Codigo)
        SELECT 'S', Codigo, IdCliente, IdProducto, @Fuente, IdClasificacion, Fecha, Comentario
        FROM #sc WHERE Motivo IS NULL AND Duplicado = 0;
        DECLARE @ins INT = @@ROWCOUNT;

        INSERT INTO dbo.ComentarioSocial (IdOpinion, IdRedSocial)
        SELECT m.IdOpinion, s.IdRedSocial FROM @map m JOIN #sc s ON s.Codigo = m.Codigo;

        SELECT N'dbo.Opinion + dbo.ComentarioSocial' AS Tabla, COUNT(*) AS Procesados, @ins AS Insertados,
               SUM(CASE WHEN Duplicado = 1 THEN 1 ELSE 0 END) AS Duplicados,
               SUM(CASE WHEN Motivo IS NOT NULL THEN 1 ELSE 0 END) AS Rechazados
        FROM #sc;

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @tc = 0 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

-- 3.7 Resumen de una ejecución (la última si no se indica)
CREATE OR ALTER PROCEDURE stg.usp_ResumenCarga
    @IdEjecucion INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @IdEjecucion IS NULL
        SELECT @IdEjecucion = MAX(IdEjecucion) FROM stg.EjecucionCarga WHERE Proceso = N'CargaTransaccional';

    SELECT e.IdEjecucion, e.Proceso, e.FechaInicio, e.FechaFin, e.Estado,
           DATEDIFF(SECOND, e.FechaInicio, e.FechaFin) AS Segundos
    FROM stg.EjecucionCarga e WHERE e.IdEjecucion = @IdEjecucion;

    SELECT Etapa, Objeto, Procesados, Insertados, Duplicados, Rechazados
    FROM stg.ResumenCarga WHERE IdEjecucion = @IdEjecucion
    ORDER BY IdResumen;

    SELECT Etapa, Origen, Motivo, COUNT(*) AS Filas
    FROM stg.RegistroRechazado WHERE IdEjecucion = @IdEjecucion
    GROUP BY Etapa, Origen, Motivo
    ORDER BY Etapa, Origen, Filas DESC;
END
GO

/* =====================================================================
   4. VISTAS
   ===================================================================== */

-- 4.1 Cada opinión con su cliente, producto, categoría, fuente y canal
CREATE OR ALTER VIEW dbo.vw_OpinionesCompletas
AS
SELECT  o.IdOpinion,
        o.TipoOpinion,
        CASE o.TipoOpinion WHEN 'E' THEN N'Encuesta' WHEN 'W' THEN N'Web' ELSE N'Red social' END AS Canal,
        COALESCE(rs.Nombre, e.CanalEncuesta, N'Sitio web')       AS Plataforma,
        o.CodigoOrigen,
        o.Fecha,
        o.IdCliente,
        ISNULL(c.Nombre, N'Anónimo')                             AS Cliente,
        c.Email,
        o.IdProducto,
        p.Nombre                                                 AS Producto,
        cat.Nombre                                               AS Categoria,
        o.IdFuente,
        tf.Nombre                                                AS TipoFuente,
        cl.Nombre                                                AS Clasificacion,
        COALESCE(e.PuntajeSatisfaccion, w.Rating)                AS Calificacion,
        o.Comentario,
        o.FechaRegistro
FROM dbo.Opinion o
JOIN dbo.Producto p             ON p.IdProducto = o.IdProducto
JOIN dbo.Categoria cat          ON cat.IdCategoria = p.IdCategoria
JOIN dbo.FuenteDatos fd         ON fd.IdFuente = o.IdFuente
JOIN dbo.TipoFuente tf          ON tf.IdTipoFuente = fd.IdTipoFuente
LEFT JOIN dbo.Cliente c         ON c.IdCliente = o.IdCliente
LEFT JOIN dbo.Clasificacion cl  ON cl.IdClasificacion = o.IdClasificacion
LEFT JOIN dbo.Encuesta e        ON e.IdOpinion = o.IdOpinion
LEFT JOIN dbo.ResenaWeb w       ON w.IdOpinion = o.IdOpinion
LEFT JOIN dbo.ComentarioSocial s ON s.IdOpinion = o.IdOpinion
LEFT JOIN dbo.RedSocial rs      ON rs.IdRedSocial = s.IdRedSocial;
GO

-- 4.2 Resumen por producto
CREATE OR ALTER VIEW dbo.vw_ResumenPorProducto
AS
SELECT  p.IdProducto,
        p.Nombre                                                       AS Producto,
        cat.Nombre                                                     AS Categoria,
        COUNT(o.IdOpinion)                                             AS TotalOpiniones,
        CAST(AVG(CAST(COALESCE(e.PuntajeSatisfaccion, w.Rating) AS DECIMAL(4,2))) AS DECIMAL(4,2)) AS CalificacionPromedio,
        SUM(CASE WHEN cl.Nombre = N'Positiva' THEN 1 ELSE 0 END)       AS Positivas,
        SUM(CASE WHEN cl.Nombre = N'Neutra'   THEN 1 ELSE 0 END)       AS Neutras,
        SUM(CASE WHEN cl.Nombre = N'Negativa' THEN 1 ELSE 0 END)       AS Negativas
FROM dbo.Producto p
JOIN dbo.Categoria cat         ON cat.IdCategoria = p.IdCategoria
LEFT JOIN dbo.Opinion o        ON o.IdProducto = p.IdProducto
LEFT JOIN dbo.Clasificacion cl ON cl.IdClasificacion = o.IdClasificacion
LEFT JOIN dbo.Encuesta e       ON e.IdOpinion = o.IdOpinion
LEFT JOIN dbo.ResenaWeb w      ON w.IdOpinion = o.IdOpinion
GROUP BY p.IdProducto, p.Nombre, cat.Nombre;
GO

-- 4.3 Resumen por canal y plataforma
CREATE OR ALTER VIEW dbo.vw_ResumenPorCanal
AS
SELECT  Canal,
        Plataforma,
        COUNT(*)                                                          AS TotalOpiniones,
        CAST(AVG(CAST(Calificacion AS DECIMAL(4,2))) AS DECIMAL(4,2))     AS CalificacionPromedio,
        SUM(CASE WHEN Clasificacion = N'Positiva' THEN 1 ELSE 0 END)      AS Positivas,
        SUM(CASE WHEN Clasificacion = N'Neutra'   THEN 1 ELSE 0 END)      AS Neutras,
        SUM(CASE WHEN Clasificacion = N'Negativa' THEN 1 ELSE 0 END)      AS Negativas,
        CAST(100.0 * SUM(CASE WHEN Clasificacion = N'Negativa' THEN 1 ELSE 0 END) / COUNT(*) AS DECIMAL(5,2)) AS PctNegativas
FROM dbo.vw_OpinionesCompletas
GROUP BY Canal, Plataforma;
GO

-- 4.4 Rechazos agrupados por origen y motivo
CREATE OR ALTER VIEW stg.vw_RechazosPorMotivo
AS
SELECT  IdEjecucion, Etapa, Origen, Motivo, COUNT(*) AS Filas
FROM stg.RegistroRechazado
GROUP BY IdEjecucion, Etapa, Origen, Motivo;
GO

PRINT N'01_Transaccional.sql aplicado.';
GO
