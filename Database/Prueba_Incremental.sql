/* =====================================================================
   Script   : Prueba_Incremental.sql
   Uso      : prueba de la carga incremental de facts. Inserta 3 opiniones
              nuevas en dbo (una encuesta, una reseña web y un comentario
              social). Al correr CargaFacts después de este script deben
              entrar solo estas 3 filas.
   ===================================================================== */
USE OpinionesClientesDB;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF EXISTS (SELECT 1 FROM dbo.Opinion WHERE CodigoOrigen LIKE 'PRUEBA-%')
BEGIN
    PRINT N'Las opiniones de prueba ya existen; no se insertan de nuevo.';
    RETURN;
END

BEGIN TRANSACTION;

DECLARE @map TABLE (IdOpinion INT, CodigoOrigen VARCHAR(20));

INSERT INTO dbo.Opinion (TipoOpinion, CodigoOrigen, IdCliente, IdProducto, IdFuente, IdClasificacion, Fecha, Comentario)
OUTPUT inserted.IdOpinion, inserted.CodigoOrigen INTO @map
VALUES
 ('E', 'PRUEBA-E1', 15,   12, dbo.fn_FuenteVigente(N'CSV'),        1, '2026-12-01', N'Encuesta de prueba: el producto cumplió con lo prometido.'),
 ('W', 'PRUEBA-W1', 7,    16, dbo.fn_FuenteVigente(N'Web'),        3, '2026-12-02', N'Reseña de prueba: llegó con la caja rota.'),
 ('S', 'PRUEBA-S1', NULL, 5,  dbo.fn_FuenteVigente(N'Red Social'), 2, '2026-12-03', N'Comentario de prueba: es lo que esperaba.');

INSERT INTO dbo.Encuesta (IdOpinion, PuntajeSatisfaccion, CanalEncuesta)
SELECT IdOpinion, 5, N'EncuestaInterna' FROM @map WHERE CodigoOrigen = 'PRUEBA-E1';

INSERT INTO dbo.ResenaWeb (IdOpinion, Rating)
SELECT IdOpinion, 2 FROM @map WHERE CodigoOrigen = 'PRUEBA-W1';

INSERT INTO dbo.ComentarioSocial (IdOpinion, IdRedSocial)
SELECT m.IdOpinion, r.IdRedSocial FROM @map m CROSS JOIN dbo.RedSocial r
WHERE m.CodigoOrigen = 'PRUEBA-S1' AND r.Nombre = N'Instagram';

COMMIT TRANSACTION;

SELECT o.IdOpinion, o.TipoOpinion, o.CodigoOrigen, o.IdCliente, o.IdProducto, o.Fecha, o.FechaRegistro
FROM dbo.Opinion o WHERE o.CodigoOrigen LIKE 'PRUEBA-%';
GO
