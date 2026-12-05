/* =====================================================================
   Script   : Reinicio_Datos.sql
   Uso      : deja stg, dbo y dw sin datos de carga para repetir todo el
              proceso desde los CSV. No borra tablas, solo filas.
   Conserva : catálogos de dbo (TipoFuente, Clasificacion, RedSocial),
              dw.Dim_Fecha, dw.Dim_Sentimiento, dw.Dim_Fuente y las filas 0
              de dw.Dim_Cliente y dw.Dim_Evento.
   Haga un BACKUP antes de ejecutarlo.
   ===================================================================== */
USE OpinionesClientesDB;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;

-- dw: facts y dimensiones cargadas
DELETE FROM dw.Fact_OpinionPalabraClave;
DELETE FROM dw.Fact_Opiniones;
DBCC CHECKIDENT ('dw.Fact_Opiniones', RESEED, 0) WITH NO_INFOMSGS;
DELETE FROM dw.Dim_PalabraClave;
DBCC CHECKIDENT ('dw.Dim_PalabraClave', RESEED, 0) WITH NO_INFOMSGS;
DELETE FROM dw.Dim_Producto;
DBCC CHECKIDENT ('dw.Dim_Producto', RESEED, 0) WITH NO_INFOMSGS;
DELETE FROM dw.Dim_Cliente WHERE ClienteKey <> 0;
DBCC CHECKIDENT ('dw.Dim_Cliente', RESEED, 0) WITH NO_INFOMSGS;
IF OBJECT_ID(N'dw.EtlControl', N'U') IS NOT NULL DELETE FROM dw.EtlControl;

-- dbo: opiniones (borra en cascada los subtipos) y maestros
DELETE FROM dbo.Opinion;
DBCC CHECKIDENT ('dbo.Opinion', RESEED, 0) WITH NO_INFOMSGS;
DELETE FROM dbo.Producto;
DELETE FROM dbo.Categoria;
DBCC CHECKIDENT ('dbo.Categoria', RESEED, 0) WITH NO_INFOMSGS;
DELETE FROM dbo.Cliente;
DELETE FROM dbo.FuenteDatos;

-- stg
TRUNCATE TABLE stg.Clients;
TRUNCATE TABLE stg.Products;
TRUNCATE TABLE stg.FuenteDatos;
TRUNCATE TABLE stg.Surveys;
TRUNCATE TABLE stg.WebReviews;
TRUNCATE TABLE stg.SocialComments;
DELETE FROM stg.RegistroRechazado;
DBCC CHECKIDENT ('stg.RegistroRechazado', RESEED, 0) WITH NO_INFOMSGS;
IF OBJECT_ID(N'stg.ResumenCarga', N'U') IS NOT NULL DELETE FROM stg.ResumenCarga;
IF OBJECT_ID(N'stg.EjecucionCarga', N'U') IS NOT NULL DELETE FROM stg.EjecucionCarga;

COMMIT TRANSACTION;
PRINT N'Datos reiniciados.';
GO
