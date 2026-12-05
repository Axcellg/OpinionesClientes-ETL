/* ============================================================================
   Electiva 1 - Introducción a Big Data (2026-C-3)
   Actividad 3.1 - Modelado de la base de datos analítica
   Sistema de Análisis de Opiniones de Clientes
   Autor: Axcell Gabriel Hernández (2025-1260)
   Motor: SQL Server 2019 o superior
   Base de datos: OpinionesClientesDB (la misma de la práctica anterior)
   Esquemas de la base:
     stg = tablas de staging donde llegan los datos crudos
     dbo = modelo relacional de origen (Opinion, Producto, Cliente, ...)
     dw  = modelo analítico en estrella (este script)
   Modelo: esquema estrella. Una fila de dw.Fact_Opiniones = un comentario.
   ============================================================================ */

USE OpinionesClientesDB;
GO

IF SCHEMA_ID('dw') IS NULL
    EXEC ('CREATE SCHEMA dw');
GO

IF OBJECT_ID('dw.Fact_OpinionPalabraClave', 'U') IS NOT NULL DROP TABLE dw.Fact_OpinionPalabraClave;
IF OBJECT_ID('dw.Fact_Opiniones', 'U')          IS NOT NULL DROP TABLE dw.Fact_Opiniones;
IF OBJECT_ID('dw.Dim_PalabraClave', 'U')        IS NOT NULL DROP TABLE dw.Dim_PalabraClave;
IF OBJECT_ID('dw.Dim_Evento', 'U')              IS NOT NULL DROP TABLE dw.Dim_Evento;
IF OBJECT_ID('dw.Dim_Sentimiento', 'U')         IS NOT NULL DROP TABLE dw.Dim_Sentimiento;
IF OBJECT_ID('dw.Dim_Fuente', 'U')              IS NOT NULL DROP TABLE dw.Dim_Fuente;
IF OBJECT_ID('dw.Dim_Cliente', 'U')             IS NOT NULL DROP TABLE dw.Dim_Cliente;
IF OBJECT_ID('dw.Dim_Producto', 'U')            IS NOT NULL DROP TABLE dw.Dim_Producto;
IF OBJECT_ID('dw.Dim_Fecha', 'U')               IS NOT NULL DROP TABLE dw.Dim_Fecha;
GO

/* ----------------------------------------------------------------------------
   DIMENSIONES
   ---------------------------------------------------------------------------- */

-- Calendario. La llave es inteligente (AAAAMMDD) para que el ETL la calcule
-- directamente desde la fecha del comentario sin hacer búsquedas.
CREATE TABLE dw.Dim_Fecha (
    FechaKey          INT          NOT NULL,           -- 20261104
    Fecha             DATE         NOT NULL,
    Dia               TINYINT      NOT NULL,
    NombreDia         VARCHAR(15)  NOT NULL,
    DiaSemana         TINYINT      NOT NULL,           -- 1 = lunes
    Semana            TINYINT      NOT NULL,
    Mes               TINYINT      NOT NULL,
    NombreMes         VARCHAR(15)  NOT NULL,
    Trimestre         TINYINT      NOT NULL,
    Anio              SMALLINT     NOT NULL,
    AnioMes           CHAR(7)      NOT NULL,           -- 2026-11
    EsFinDeSemana     BIT          NOT NULL,
    CONSTRAINT PK_Dim_Fecha PRIMARY KEY (FechaKey),
    CONSTRAINT UQ_Dim_Fecha_Fecha UNIQUE (Fecha),
    CONSTRAINT CK_Dim_Fecha_Mes CHECK (Mes BETWEEN 1 AND 12),
    CONSTRAINT CK_Dim_Fecha_Trimestre CHECK (Trimestre BETWEEN 1 AND 4)
);
GO

CREATE TABLE dw.Dim_Producto (
    ProductoKey       INT IDENTITY(1,1) NOT NULL,
    ProductoIdOrigen  VARCHAR(50)  NOT NULL,           -- id en el sistema fuente
    NombreProducto    VARCHAR(150) NOT NULL,
    Categoria         VARCHAR(80)  NOT NULL,
    Subcategoria      VARCHAR(80)  NULL,
    Marca             VARCHAR(80)  NULL,
    PrecioReferencia  DECIMAL(12,2) NULL,
    FechaLanzamiento  DATE         NULL,
    Activo            BIT          NOT NULL CONSTRAINT DF_Dim_Producto_Activo DEFAULT (1),
    CONSTRAINT PK_Dim_Producto PRIMARY KEY (ProductoKey),
    CONSTRAINT UQ_Dim_Producto_Origen UNIQUE (ProductoIdOrigen)
);
GO

-- El cliente puede no existir en la fuente (comentarios anónimos de redes
-- sociales). Para esos casos se usa el miembro "Desconocido" (ClienteKey = 0)
-- y la llave foránea en la tabla de hechos nunca queda nula.
CREATE TABLE dw.Dim_Cliente (
    ClienteKey        INT IDENTITY(0,1) NOT NULL,
    ClienteIdOrigen   VARCHAR(50)  NOT NULL,
    NombreCliente     VARCHAR(150) NOT NULL,
    Genero            VARCHAR(20)  NULL,
    Edad              TINYINT      NULL,
    RangoEdad         VARCHAR(20)  NOT NULL,           -- 18-25, 26-35, ...
    TipoCliente       VARCHAR(30)  NOT NULL,           -- Nuevo, Recurrente, VIP
    Pais              VARCHAR(60)  NOT NULL,
    Region            VARCHAR(60)  NULL,
    Ciudad            VARCHAR(80)  NULL,
    CONSTRAINT PK_Dim_Cliente PRIMARY KEY (ClienteKey),
    CONSTRAINT UQ_Dim_Cliente_Origen UNIQUE (ClienteIdOrigen),
    CONSTRAINT CK_Dim_Cliente_Edad CHECK (Edad IS NULL OR Edad BETWEEN 0 AND 120)
);
GO

-- Canal de donde salió el comentario. Canal es el nivel de análisis
-- (Encuesta, Web, Red social) y Plataforma el detalle (Facebook, X, etc.).
CREATE TABLE dw.Dim_Fuente (
    FuenteKey         INT IDENTITY(1,1) NOT NULL,
    Canal             VARCHAR(30)  NOT NULL,
    Plataforma        VARCHAR(50)  NOT NULL,
    TipoOrigen        VARCHAR(30)  NOT NULL,           -- CSV, Base de datos, API REST
    CONSTRAINT PK_Dim_Fuente PRIMARY KEY (FuenteKey),
    CONSTRAINT UQ_Dim_Fuente UNIQUE (Canal, Plataforma),
    CONSTRAINT CK_Dim_Fuente_Canal CHECK (Canal IN ('Encuesta', 'Web', 'Red social'))
);
GO

CREATE TABLE dw.Dim_Sentimiento (
    SentimientoKey    TINYINT      NOT NULL,
    Clasificacion     VARCHAR(10)  NOT NULL,
    PuntajeMinimo     DECIMAL(4,3) NOT NULL,
    PuntajeMaximo     DECIMAL(4,3) NOT NULL,
    CONSTRAINT PK_Dim_Sentimiento PRIMARY KEY (SentimientoKey),
    CONSTRAINT UQ_Dim_Sentimiento UNIQUE (Clasificacion),
    CONSTRAINT CK_Dim_Sentimiento_Clas CHECK (Clasificacion IN ('Positivo', 'Neutro', 'Negativo'))
);
GO

-- Lanzamientos y campañas. Permite responder qué eventos generaron más
-- comentarios. EventoKey = 0 significa "sin evento asociado".
CREATE TABLE dw.Dim_Evento (
    EventoKey         INT IDENTITY(0,1) NOT NULL,
    NombreEvento      VARCHAR(120) NOT NULL,
    TipoEvento        VARCHAR(40)  NOT NULL,           -- Lanzamiento, Campaña, Promoción
    FechaInicio       DATE         NULL,
    FechaFin          DATE         NULL,
    CONSTRAINT PK_Dim_Evento PRIMARY KEY (EventoKey),
    CONSTRAINT CK_Dim_Evento_Fechas CHECK (FechaFin IS NULL OR FechaInicio IS NULL OR FechaFin >= FechaInicio)
);
GO

CREATE TABLE dw.Dim_PalabraClave (
    PalabraKey        INT IDENTITY(1,1) NOT NULL,
    Palabra           VARCHAR(60)  NOT NULL,
    CONSTRAINT PK_Dim_PalabraClave PRIMARY KEY (PalabraKey),
    CONSTRAINT UQ_Dim_PalabraClave UNIQUE (Palabra)
);
GO

/* ----------------------------------------------------------------------------
   HECHOS
   ---------------------------------------------------------------------------- */

CREATE TABLE dw.Fact_Opiniones (
    OpinionKey          BIGINT IDENTITY(1,1) NOT NULL,
    FechaKey            INT          NOT NULL,
    ProductoKey         INT          NOT NULL,
    ClienteKey          INT          NOT NULL,
    FuenteKey           INT          NOT NULL,
    SentimientoKey      TINYINT      NOT NULL,
    EventoKey           INT          NOT NULL CONSTRAINT DF_Fact_Opiniones_Evento DEFAULT (0),
    IdOpinionOrigen     VARCHAR(60)  NOT NULL,         -- trazabilidad hacia la fuente
    TextoComentario     NVARCHAR(2000) NULL,
    -- Medidas
    Calificacion        TINYINT      NULL,             -- 1 a 5; nula si la red social no la trae
    PuntajeSentimiento  DECIMAL(4,3) NOT NULL,         -- -1.000 a 1.000
    EsSatisfecho        BIT          NOT NULL,         -- calificación >= 4 o sentimiento positivo
    LongitudComentario  INT          NOT NULL CONSTRAINT DF_Fact_Opiniones_Long DEFAULT (0),
    CantidadComentario  TINYINT      NOT NULL CONSTRAINT DF_Fact_Opiniones_Cant DEFAULT (1),
    FechaCarga          DATETIME2(0) NOT NULL CONSTRAINT DF_Fact_Opiniones_Carga DEFAULT (SYSDATETIME()),
    CONSTRAINT PK_Fact_Opiniones PRIMARY KEY (OpinionKey),
    CONSTRAINT UQ_Fact_Opiniones_Origen UNIQUE (FuenteKey, IdOpinionOrigen),
    CONSTRAINT FK_Fact_Opiniones_Fecha       FOREIGN KEY (FechaKey)       REFERENCES dw.Dim_Fecha (FechaKey),
    CONSTRAINT FK_Fact_Opiniones_Producto    FOREIGN KEY (ProductoKey)    REFERENCES dw.Dim_Producto (ProductoKey),
    CONSTRAINT FK_Fact_Opiniones_Cliente     FOREIGN KEY (ClienteKey)     REFERENCES dw.Dim_Cliente (ClienteKey),
    CONSTRAINT FK_Fact_Opiniones_Fuente      FOREIGN KEY (FuenteKey)      REFERENCES dw.Dim_Fuente (FuenteKey),
    CONSTRAINT FK_Fact_Opiniones_Sentimiento FOREIGN KEY (SentimientoKey) REFERENCES dw.Dim_Sentimiento (SentimientoKey),
    CONSTRAINT FK_Fact_Opiniones_Evento      FOREIGN KEY (EventoKey)      REFERENCES dw.Dim_Evento (EventoKey),
    CONSTRAINT CK_Fact_Opiniones_Calif CHECK (Calificacion IS NULL OR Calificacion BETWEEN 1 AND 5),
    CONSTRAINT CK_Fact_Opiniones_Puntaje CHECK (PuntajeSentimiento BETWEEN -1 AND 1)
);
GO

-- Tabla puente: un comentario puede tener varias palabras clave (NLP básico).
CREATE TABLE dw.Fact_OpinionPalabraClave (
    OpinionKey        BIGINT       NOT NULL,
    PalabraKey        INT          NOT NULL,
    Frecuencia        SMALLINT     NOT NULL CONSTRAINT DF_Fact_OPC_Frec DEFAULT (1),
    CONSTRAINT PK_Fact_OpinionPalabraClave PRIMARY KEY (OpinionKey, PalabraKey),
    CONSTRAINT FK_Fact_OPC_Opinion FOREIGN KEY (OpinionKey) REFERENCES dw.Fact_Opiniones (OpinionKey) ON DELETE CASCADE,
    CONSTRAINT FK_Fact_OPC_Palabra FOREIGN KEY (PalabraKey) REFERENCES dw.Dim_PalabraClave (PalabraKey)
);
GO

/* Índices sobre las llaves foráneas de la tabla de hechos */
CREATE INDEX IX_Fact_Opiniones_Fecha       ON dw.Fact_Opiniones (FechaKey);
CREATE INDEX IX_Fact_Opiniones_Producto    ON dw.Fact_Opiniones (ProductoKey);
CREATE INDEX IX_Fact_Opiniones_Cliente     ON dw.Fact_Opiniones (ClienteKey);
CREATE INDEX IX_Fact_Opiniones_Fuente      ON dw.Fact_Opiniones (FuenteKey);
CREATE INDEX IX_Fact_Opiniones_Sentimiento ON dw.Fact_Opiniones (SentimientoKey);
CREATE INDEX IX_Fact_Opiniones_Evento      ON dw.Fact_Opiniones (EventoKey);
CREATE INDEX IX_Fact_OPC_Palabra           ON dw.Fact_OpinionPalabraClave (PalabraKey);
GO

/* ----------------------------------------------------------------------------
   DATOS FIJOS DE LAS DIMENSIONES
   ---------------------------------------------------------------------------- */

INSERT INTO dw.Dim_Sentimiento (SentimientoKey, Clasificacion, PuntajeMinimo, PuntajeMaximo) VALUES
    (1, 'Negativo', -1.000, -0.051),
    (2, 'Neutro',   -0.050,  0.050),
    (3, 'Positivo',  0.051,  1.000);

INSERT INTO dw.Dim_Fuente (Canal, Plataforma, TipoOrigen) VALUES
    ('Encuesta',   'Encuesta interna', 'CSV'),
    ('Web',        'Sitio web',        'Base de datos'),
    ('Red social', 'Facebook',         'API REST'),
    ('Red social', 'Instagram',        'API REST'),
    ('Red social', 'X',                'API REST');

-- Miembros "desconocido" (llave 0)
INSERT INTO dw.Dim_Cliente (ClienteIdOrigen, NombreCliente, RangoEdad, TipoCliente, Pais)
VALUES ('N/A', 'Desconocido', 'Desconocido', 'Desconocido', 'Desconocido');

INSERT INTO dw.Dim_Evento (NombreEvento, TipoEvento)
VALUES ('Sin evento', 'Ninguno');
GO

/* Carga de Dim_Fecha de 2023-01-01 a 2027-12-31 */
SET DATEFIRST 1;
DECLARE @f DATE = '2023-01-01', @fin DATE = '2027-12-31';
WHILE @f <= @fin
BEGIN
    INSERT INTO dw.Dim_Fecha (FechaKey, Fecha, Dia, NombreDia, DiaSemana, Semana, Mes, NombreMes,
                               Trimestre, Anio, AnioMes, EsFinDeSemana)
    VALUES (
        CONVERT(INT, FORMAT(@f, 'yyyyMMdd')),
        @f,
        DAY(@f),
        FORMAT(@f, 'dddd', 'es-ES'),
        DATEPART(WEEKDAY, @f),
        DATEPART(ISO_WEEK, @f),
        MONTH(@f),
        FORMAT(@f, 'MMMM', 'es-ES'),
        DATEPART(QUARTER, @f),
        YEAR(@f),
        FORMAT(@f, 'yyyy-MM'),
        CASE WHEN DATEPART(WEEKDAY, @f) IN (6, 7) THEN 1 ELSE 0 END
    );
    SET @f = DATEADD(DAY, 1, @f);
END;
GO

/* ----------------------------------------------------------------------------
   CONSULTAS DE VERIFICACIÓN (ejemplos de preguntas del enunciado)
   ---------------------------------------------------------------------------- */

-- Porcentaje de comentarios positivos, negativos y neutros
-- SELECT s.Clasificacion, COUNT(*) AS Total,
--        CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER () AS DECIMAL(5,2)) AS Porcentaje
-- FROM dw.Fact_Opiniones f
-- JOIN dw.Dim_Sentimiento s ON s.SentimientoKey = f.SentimientoKey
-- GROUP BY s.Clasificacion;

-- Porcentaje de satisfacción por producto
-- SELECT p.NombreProducto, COUNT(*) AS Comentarios, AVG(CAST(f.Calificacion AS DECIMAL(4,2))) AS CalifPromedio,
--        CAST(100.0 * SUM(CAST(f.EsSatisfecho AS INT)) / COUNT(*) AS DECIMAL(5,2)) AS PctSatisfaccion
-- FROM dw.Fact_Opiniones f
-- JOIN dw.Dim_Producto p ON p.ProductoKey = f.ProductoKey
-- GROUP BY p.NombreProducto
-- ORDER BY PctSatisfaccion DESC;

-- Tendencia mensual de la satisfacción
-- SELECT d.AnioMes, AVG(f.PuntajeSentimiento) AS SentimientoPromedio, COUNT(*) AS Comentarios
-- FROM dw.Fact_Opiniones f
-- JOIN dw.Dim_Fecha d ON d.FechaKey = f.FechaKey
-- GROUP BY d.AnioMes
-- ORDER BY d.AnioMes;

-- Proporción de comentarios negativos por canal
-- SELECT fu.Canal, COUNT(*) AS Total,
--        CAST(100.0 * SUM(CASE WHEN s.Clasificacion = 'Negativo' THEN 1 ELSE 0 END) / COUNT(*) AS DECIMAL(5,2)) AS PctNegativos
-- FROM dw.Fact_Opiniones f
-- JOIN dw.Dim_Fuente fu ON fu.FuenteKey = f.FuenteKey
-- JOIN dw.Dim_Sentimiento s ON s.SentimientoKey = f.SentimientoKey
-- GROUP BY fu.Canal;
