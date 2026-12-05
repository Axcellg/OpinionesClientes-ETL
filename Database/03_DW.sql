/* =====================================================================
   Proyecto : Sistema de Análisis de Opiniones de Clientes
   Script   : 03_DW.sql
   Prácticas: Carga de dimensiones y carga de facts (dbo -> dw)
   Autor    : Axcell Gabriel Hernández (2025-1260)
   Requisito: el esquema dw creado con Modelo_DW_OpinionesClientesDB.sql
   Contenido:
     1. dw.EtlControl: bitácora de cada carga y marca de agua de facts.
     2. Vista de origen dw.vw_OpinionesOrigen (dbo aplanado para el DW).
     3. Procedimientos de control y de carga de dimensiones (SCD tipo 1).
   Se puede ejecutar varias veces.
   ===================================================================== */

USE OpinionesClientesDB;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF SCHEMA_ID(N'dw') IS NULL OR OBJECT_ID(N'dw.Fact_Opiniones', N'U') IS NULL
    THROW 50100, N'Falta el modelo dw. Ejecute antes Modelo_DW_OpinionesClientesDB.sql.', 1;
GO

/* =====================================================================
   1. CONTROL DE CARGAS
   ===================================================================== */
IF OBJECT_ID(N'dw.EtlControl', N'U') IS NULL
CREATE TABLE dw.EtlControl (
    Id            INT IDENTITY(1,1) NOT NULL,
    Proceso       VARCHAR(40)    NOT NULL,      -- CargaDimensiones, CargaFacts
    Tabla         VARCHAR(60)    NOT NULL,
    FechaInicio   DATETIME2(0)   NOT NULL CONSTRAINT DF_EtlControl_Inicio DEFAULT (SYSDATETIME()),
    FechaFin      DATETIME2(0)   NULL,
    Leidos        INT            NOT NULL CONSTRAINT DF_EtlControl_Leidos DEFAULT (0),
    Insertados    INT            NOT NULL CONSTRAINT DF_EtlControl_Ins DEFAULT (0),
    Actualizados  INT            NOT NULL CONSTRAINT DF_EtlControl_Act DEFAULT (0),
    Omitidos      INT            NOT NULL CONSTRAINT DF_EtlControl_Omi DEFAULT (0),
    Rechazados    INT            NOT NULL CONSTRAINT DF_EtlControl_Rec DEFAULT (0),
    Estado        VARCHAR(15)    NOT NULL CONSTRAINT DF_EtlControl_Estado DEFAULT ('En curso'),
    MensajeError  NVARCHAR(2000) NULL,
    UltimaMarca   DATETIME2(0)   NULL,          -- mayor dbo.Opinion.FechaRegistro cargada
    CONSTRAINT PK_EtlControl PRIMARY KEY (Id),
    CONSTRAINT CK_EtlControl_Estado CHECK (Estado IN ('En curso', 'Exitoso', 'Fallido'))
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_EtlControl_Proceso')
    CREATE INDEX IX_EtlControl_Proceso ON dw.EtlControl (Proceso, Tabla, Estado) INCLUDE (UltimaMarca);
GO

CREATE OR ALTER PROCEDURE dw.usp_EtlControl_Iniciar
    @Proceso VARCHAR(40), @Tabla VARCHAR(60), @Id INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO dw.EtlControl (Proceso, Tabla) VALUES (@Proceso, @Tabla);
    SET @Id = SCOPE_IDENTITY();
END
GO

CREATE OR ALTER PROCEDURE dw.usp_EtlControl_Finalizar
    @Id INT, @Estado VARCHAR(15),
    @Leidos INT = 0, @Insertados INT = 0, @Actualizados INT = 0, @Omitidos INT = 0, @Rechazados INT = 0,
    @MensajeError NVARCHAR(2000) = NULL, @UltimaMarca DATETIME2(0) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE dw.EtlControl
       SET FechaFin = SYSDATETIME(), Estado = @Estado, Leidos = @Leidos, Insertados = @Insertados,
           Actualizados = @Actualizados, Omitidos = @Omitidos, Rechazados = @Rechazados,
           MensajeError = @MensajeError, UltimaMarca = @UltimaMarca
     WHERE Id = @Id;
END
GO

-- Marca de agua: la mayor UltimaMarca de las cargas exitosas de esa tabla.
-- NULL la primera vez (entra todo).
CREATE OR ALTER PROCEDURE dw.usp_EtlControl_UltimaMarca
    @Proceso VARCHAR(40), @Tabla VARCHAR(60), @UltimaMarca DATETIME2(0) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @UltimaMarca = MAX(UltimaMarca)
    FROM dw.EtlControl
    WHERE Proceso = @Proceso AND Tabla = @Tabla AND Estado = 'Exitoso';
END
GO

/* =====================================================================
   2. VISTA DE ORIGEN PARA EL DW
   Aplana dbo.Opinion con su subtipo y traduce el origen al canal y la
   plataforma que usa dw.Dim_Fuente.
   ===================================================================== */
CREATE OR ALTER VIEW dw.vw_OpinionesOrigen
AS
SELECT  o.IdOpinion,
        o.TipoOpinion,
        o.CodigoOrigen,
        o.Fecha,
        o.FechaRegistro,
        o.IdProducto,
        o.IdCliente,
        CAST(CASE o.TipoOpinion WHEN 'E' THEN 'Encuesta' WHEN 'W' THEN 'Web' ELSE 'Red social' END AS VARCHAR(30)) AS Canal,
        CAST(CASE o.TipoOpinion
                WHEN 'E' THEN CASE WHEN e.CanalEncuesta = N'EncuestaInterna' THEN N'Encuesta interna' ELSE e.CanalEncuesta END
                WHEN 'W' THEN N'Sitio web'
                ELSE CASE WHEN rs.Nombre = N'Twitter' THEN N'X' ELSE rs.Nombre END
             END AS VARCHAR(50)) AS Plataforma,
        CAST(CASE o.TipoOpinion WHEN 'E' THEN 'CSV' WHEN 'W' THEN 'Base de datos' ELSE 'API REST' END AS VARCHAR(30)) AS TipoOrigen,
        COALESCE(e.PuntajeSatisfaccion, w.Rating) AS CalificacionOrigen,   -- NULL en comentarios sociales
        cl.Nombre AS Clasificacion,
        o.Comentario
FROM dbo.Opinion o
LEFT JOIN dbo.Encuesta e         ON e.IdOpinion = o.IdOpinion
LEFT JOIN dbo.ResenaWeb w        ON w.IdOpinion = o.IdOpinion
LEFT JOIN dbo.ComentarioSocial s ON s.IdOpinion = o.IdOpinion
LEFT JOIN dbo.RedSocial rs       ON rs.IdRedSocial = s.IdRedSocial
LEFT JOIN dbo.Clasificacion cl   ON cl.IdClasificacion = o.IdClasificacion;
GO

/* =====================================================================
   3. CARGA DE DIMENSIONES
   Cada procedimiento devuelve una fila: Leidos, Insertados, Actualizados,
   Omitidos. Upsert por el id de origen (SCD tipo 1: se sobrescribe).
   ===================================================================== */

CREATE OR ALTER PROCEDURE dw.usp_CargarDimProducto
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @acc TABLE (Accion NVARCHAR(10));
    DECLARE @leidos INT, @inactivos INT = 0;
    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT  CAST(p.IdProducto AS VARCHAR(50)) AS ProductoIdOrigen,
                CAST(p.Nombre AS VARCHAR(150))    AS NombreProducto,
                CAST(c.Nombre AS VARCHAR(80))     AS Categoria
        INTO #src
        FROM dbo.Producto p
        JOIN dbo.Categoria c ON c.IdCategoria = p.IdCategoria;
        SET @leidos = @@ROWCOUNT;

        MERGE dw.Dim_Producto AS t
        USING #src AS s ON t.ProductoIdOrigen = s.ProductoIdOrigen
        WHEN MATCHED AND (t.NombreProducto <> s.NombreProducto OR t.Categoria <> s.Categoria OR t.Activo = 0) THEN
            UPDATE SET NombreProducto = s.NombreProducto, Categoria = s.Categoria, Activo = 1
        WHEN NOT MATCHED BY TARGET THEN
            INSERT (ProductoIdOrigen, NombreProducto, Categoria, Activo)
            VALUES (s.ProductoIdOrigen, s.NombreProducto, s.Categoria, 1)
        OUTPUT $action INTO @acc;

        -- Un producto que ya no está en dbo no se borra (puede tener facts): queda inactivo.
        UPDATE d SET Activo = 0
        FROM dw.Dim_Producto d
        WHERE d.Activo = 1 AND NOT EXISTS (SELECT 1 FROM #src s WHERE s.ProductoIdOrigen = d.ProductoIdOrigen);
        SET @inactivos = @@ROWCOUNT;

        COMMIT TRANSACTION;

        SELECT @leidos AS Leidos,
               (SELECT COUNT(*) FROM @acc WHERE Accion = N'INSERT') AS Insertados,
               (SELECT COUNT(*) FROM @acc WHERE Accion = N'UPDATE') + @inactivos AS Actualizados,
               @leidos - (SELECT COUNT(*) FROM @acc) AS Omitidos;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

CREATE OR ALTER PROCEDURE dw.usp_CargarDimCliente
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @acc TABLE (Accion NVARCHAR(10));
    DECLARE @leidos INT;
    BEGIN TRY
        BEGIN TRANSACTION;

        -- Miembro desconocido (llave 0) por si la tabla se vació
        IF NOT EXISTS (SELECT 1 FROM dw.Dim_Cliente WHERE ClienteKey = 0)
        BEGIN
            SET IDENTITY_INSERT dw.Dim_Cliente ON;
            INSERT INTO dw.Dim_Cliente (ClienteKey, ClienteIdOrigen, NombreCliente, RangoEdad, TipoCliente, Pais)
            VALUES (0, 'N/A', 'Desconocido', 'Desconocido', 'Desconocido', 'Desconocido');
            SET IDENTITY_INSERT dw.Dim_Cliente OFF;
        END

        -- dbo.Cliente solo trae nombre y email. TipoCliente se deriva de la
        -- cantidad de opiniones; los datos demográficos quedan como Desconocido.
        SELECT  CAST(c.IdCliente AS VARCHAR(50))  AS ClienteIdOrigen,
                CAST(c.Nombre AS VARCHAR(150))    AS NombreCliente,
                CAST(CASE WHEN x.Opiniones >= 2 THEN 'Recurrente'
                          WHEN x.Opiniones = 1  THEN 'Nuevo'
                          ELSE 'Sin opiniones' END AS VARCHAR(30)) AS TipoCliente
        INTO #src
        FROM dbo.Cliente c
        OUTER APPLY (SELECT COUNT(*) AS Opiniones FROM dbo.Opinion o WHERE o.IdCliente = c.IdCliente) x;
        SET @leidos = @@ROWCOUNT;

        MERGE dw.Dim_Cliente AS t
        USING #src AS s ON t.ClienteIdOrigen = s.ClienteIdOrigen
        WHEN MATCHED AND (t.NombreCliente <> s.NombreCliente OR t.TipoCliente <> s.TipoCliente) THEN
            UPDATE SET NombreCliente = s.NombreCliente, TipoCliente = s.TipoCliente
        WHEN NOT MATCHED BY TARGET THEN
            INSERT (ClienteIdOrigen, NombreCliente, Genero, Edad, RangoEdad, TipoCliente, Pais, Region, Ciudad)
            VALUES (s.ClienteIdOrigen, s.NombreCliente, NULL, NULL, 'Desconocido', s.TipoCliente, 'Desconocido', NULL, NULL)
        OUTPUT $action INTO @acc;

        COMMIT TRANSACTION;

        SELECT @leidos AS Leidos,
               (SELECT COUNT(*) FROM @acc WHERE Accion = N'INSERT') AS Insertados,
               (SELECT COUNT(*) FROM @acc WHERE Accion = N'UPDATE') AS Actualizados,
               @leidos - (SELECT COUNT(*) FROM @acc) AS Omitidos;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

CREATE OR ALTER PROCEDURE dw.usp_CargarDimFuente
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @leidos INT, @ins INT;
    BEGIN TRY
        BEGIN TRANSACTION;

        -- Combinaciones canal/plataforma que existen en dbo: las de las
        -- opiniones cargadas y todas las redes sociales del catálogo.
        SELECT DISTINCT Canal, Plataforma, TipoOrigen
        INTO #src
        FROM (
            SELECT Canal, Plataforma, TipoOrigen FROM dw.vw_OpinionesOrigen WHERE Plataforma IS NOT NULL
            UNION
            SELECT 'Red social', CAST(CASE WHEN Nombre = N'Twitter' THEN N'X' ELSE Nombre END AS VARCHAR(50)), 'API REST'
            FROM dbo.RedSocial
            UNION
            SELECT 'Web', 'Sitio web', 'Base de datos'
            UNION
            SELECT 'Encuesta', 'Encuesta interna', 'CSV'
        ) x;
        SET @leidos = @@ROWCOUNT;

        INSERT INTO dw.Dim_Fuente (Canal, Plataforma, TipoOrigen)
        SELECT s.Canal, s.Plataforma, s.TipoOrigen
        FROM #src s
        WHERE NOT EXISTS (SELECT 1 FROM dw.Dim_Fuente d WHERE d.Canal = s.Canal AND d.Plataforma = s.Plataforma);
        SET @ins = @@ROWCOUNT;

        COMMIT TRANSACTION;
        SELECT @leidos AS Leidos, @ins AS Insertados, 0 AS Actualizados, @leidos - @ins AS Omitidos;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

-- Comprueba que Dim_Fecha cubra todas las fechas de dbo.Opinion.
-- Si falta alguna (fuera de 2023-2027), la agrega.
CREATE OR ALTER PROCEDURE dw.usp_ValidarDimFecha
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET DATEFIRST 1;
    DECLARE @leidos INT, @ins INT;
    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT DISTINCT o.Fecha INTO #f FROM dbo.Opinion o;
        SET @leidos = @@ROWCOUNT;

        INSERT INTO dw.Dim_Fecha (FechaKey, Fecha, Dia, NombreDia, DiaSemana, Semana, Mes, NombreMes,
                                  Trimestre, Anio, AnioMes, EsFinDeSemana)
        SELECT YEAR(f.Fecha) * 10000 + MONTH(f.Fecha) * 100 + DAY(f.Fecha), f.Fecha, DAY(f.Fecha),
               FORMAT(f.Fecha, 'dddd', 'es-ES'), DATEPART(WEEKDAY, f.Fecha), DATEPART(ISO_WEEK, f.Fecha),
               MONTH(f.Fecha), FORMAT(f.Fecha, 'MMMM', 'es-ES'), DATEPART(QUARTER, f.Fecha), YEAR(f.Fecha),
               FORMAT(f.Fecha, 'yyyy-MM'), CASE WHEN DATEPART(WEEKDAY, f.Fecha) IN (6, 7) THEN 1 ELSE 0 END
        FROM #f f
        WHERE NOT EXISTS (SELECT 1 FROM dw.Dim_Fecha d WHERE d.Fecha = f.Fecha);
        SET @ins = @@ROWCOUNT;

        COMMIT TRANSACTION;
        SELECT @leidos AS Leidos, @ins AS Insertados, 0 AS Actualizados, @leidos - @ins AS Omitidos;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

-- Palabras clave: se extraen de un diccionario fijo de términos de opinión
-- y se cargan solo las que aparecen en los comentarios de dbo.
CREATE OR ALTER PROCEDURE dw.usp_CargarDimPalabraClave
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @leidos INT, @ins INT;
    DECLARE @dic TABLE (Palabra VARCHAR(60) PRIMARY KEY);
    INSERT INTO @dic VALUES ('calidad'), ('precio'), ('entrega'), ('envío'), ('atención'), ('recomiendo'),
        ('recomendable'), ('satisfecho'), ('excelente'), ('rápido'), ('dañado'), ('decepcionado'),
        ('funciona'), ('servicio'), ('expectativas'), ('mala'), ('pésima'), ('insatisfecho');
    BEGIN TRY
        BEGIN TRANSACTION;
        SELECT d.Palabra INTO #src FROM @dic d
        WHERE EXISTS (SELECT 1 FROM dbo.Opinion o WHERE o.Comentario LIKE N'%' + d.Palabra + N'%');
        SET @leidos = @@ROWCOUNT;

        INSERT INTO dw.Dim_PalabraClave (Palabra)
        SELECT s.Palabra FROM #src s
        WHERE NOT EXISTS (SELECT 1 FROM dw.Dim_PalabraClave k WHERE k.Palabra = s.Palabra);
        SET @ins = @@ROWCOUNT;

        COMMIT TRANSACTION;
        SELECT @leidos AS Leidos, @ins AS Insertados, 0 AS Actualizados, @leidos - @ins AS Omitidos;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

-- Tabla puente: relaciona las facts nuevas con sus palabras clave.
-- Solo procesa facts que todavía no tienen filas en el puente.
CREATE OR ALTER PROCEDURE dw.usp_CargarFactOpinionPalabraClave
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @ins INT;
    BEGIN TRY
        BEGIN TRANSACTION;
        INSERT INTO dw.Fact_OpinionPalabraClave (OpinionKey, PalabraKey, Frecuencia)
        SELECT f.OpinionKey, k.PalabraKey, 1
        FROM dw.Fact_Opiniones f
        JOIN dw.Dim_PalabraClave k ON f.TextoComentario LIKE N'%' + k.Palabra + N'%'
        WHERE NOT EXISTS (SELECT 1 FROM dw.Fact_OpinionPalabraClave x WHERE x.OpinionKey = f.OpinionKey);
        SET @ins = @@ROWCOUNT;
        COMMIT TRANSACTION;
        SELECT @ins AS Insertados;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

PRINT N'03_DW.sql aplicado.';
GO
