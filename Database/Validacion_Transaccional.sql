/* =====================================================================
   Script   : 02_Validacion_Transaccional.sql
   Uso      : consultas que prueban la carga CSV -> stg -> dbo y la
              integridad referencial. Ejecutar después de CargaTransaccional.
   ===================================================================== */
USE OpinionesClientesDB;
GO

-- V1. Conteos por archivo: filas del CSV, filas en stg, filas en dbo y rechazos.
--     Cuadre: CSV = dbo + duplicados + rechazados (en ambas etapas).
DECLARE @Ej INT = (SELECT MAX(IdEjecucion) FROM stg.EjecucionCarga WHERE Proceso = N'CargaTransaccional' AND Estado = N'Exitoso');
WITH csv AS (
    SELECT Objeto, Procesados AS FilasCsv, Duplicados AS DupCsv, Rechazados AS RechCsv
    FROM stg.ResumenCarga WHERE IdEjecucion = @Ej AND Etapa = N'CSV -> stg'
), dbo_ AS (
    SELECT Objeto, Insertados AS InsDbo, Duplicados AS DupDbo, Rechazados AS RechDbo
    FROM stg.ResumenCarga WHERE IdEjecucion = @Ej AND Etapa = N'stg -> dbo'
)
SELECT  m.Archivo, c.FilasCsv, m.FilasStg, m.FilasDbo, c.DupCsv + d.DupDbo AS Duplicados,
        c.RechCsv + d.RechDbo AS Rechazados,
        CASE WHEN c.FilasCsv = d.InsDbo + c.DupCsv + d.DupDbo + c.RechCsv + d.RechDbo THEN 'Cuadra' ELSE 'NO cuadra' END AS Resultado
FROM (VALUES
    (N'clients.csv',         N'dbo.Cliente',                         (SELECT COUNT(*) FROM stg.Clients),        (SELECT COUNT(*) FROM dbo.Cliente)),
    (N'products.csv',        N'dbo.Producto',                        (SELECT COUNT(*) FROM stg.Products),       (SELECT COUNT(*) FROM dbo.Producto)),
    (N'fuente_datos.csv',    N'dbo.FuenteDatos',                     (SELECT COUNT(*) FROM stg.FuenteDatos),    (SELECT COUNT(*) FROM dbo.FuenteDatos)),
    (N'surveys_part1.csv',   N'dbo.Opinion + dbo.Encuesta',          (SELECT COUNT(*) FROM stg.Surveys),        (SELECT COUNT(*) FROM dbo.Encuesta e JOIN dbo.Opinion o ON o.IdOpinion = e.IdOpinion WHERE o.CodigoOrigen NOT LIKE 'PRUEBA-%')),
    (N'web_reviews.csv',     N'dbo.Opinion + dbo.ResenaWeb',         (SELECT COUNT(*) FROM stg.WebReviews),     (SELECT COUNT(*) FROM dbo.ResenaWeb w JOIN dbo.Opinion o ON o.IdOpinion = w.IdOpinion WHERE o.CodigoOrigen NOT LIKE 'PRUEBA-%')),
    (N'social_comments.csv', N'dbo.Opinion + dbo.ComentarioSocial',  (SELECT COUNT(*) FROM stg.SocialComments), (SELECT COUNT(*) FROM dbo.ComentarioSocial s JOIN dbo.Opinion o ON o.IdOpinion = s.IdOpinion WHERE o.CodigoOrigen NOT LIKE 'PRUEBA-%'))
) m (Archivo, TablaDbo, FilasStg, FilasDbo)
JOIN csv c  ON c.Objeto = m.Archivo
JOIN dbo_ d ON d.Objeto = m.TablaDbo;

-- V2. Integridad referencial: opiniones con cliente, producto, fuente o
--     clasificación que no existen, y opiniones sin subtipo. Todo debe dar 0.
SELECT N'Opinión con cliente inexistente' AS Regla, COUNT(*) AS Filas
FROM dbo.Opinion o WHERE o.IdCliente IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Cliente c WHERE c.IdCliente = o.IdCliente)
UNION ALL
SELECT N'Opinión sin cliente que no es comentario social', COUNT(*)
FROM dbo.Opinion o WHERE o.IdCliente IS NULL AND o.TipoOpinion <> 'S'
UNION ALL
SELECT N'Opinión con producto inexistente', COUNT(*)
FROM dbo.Opinion o WHERE NOT EXISTS (SELECT 1 FROM dbo.Producto p WHERE p.IdProducto = o.IdProducto)
UNION ALL
SELECT N'Opinión con fuente inexistente', COUNT(*)
FROM dbo.Opinion o WHERE NOT EXISTS (SELECT 1 FROM dbo.FuenteDatos f WHERE f.IdFuente = o.IdFuente)
UNION ALL
SELECT N'Producto con categoría inexistente', COUNT(*)
FROM dbo.Producto p WHERE NOT EXISTS (SELECT 1 FROM dbo.Categoria c WHERE c.IdCategoria = p.IdCategoria)
UNION ALL
SELECT N'Opinión sin su subtipo', COUNT(*)
FROM dbo.Opinion o
WHERE NOT EXISTS (SELECT 1 FROM dbo.Encuesta e WHERE e.IdOpinion = o.IdOpinion)
  AND NOT EXISTS (SELECT 1 FROM dbo.ResenaWeb w WHERE w.IdOpinion = o.IdOpinion)
  AND NOT EXISTS (SELECT 1 FROM dbo.ComentarioSocial s WHERE s.IdOpinion = o.IdOpinion);

-- V3. Duplicados en dbo (todo debe dar 0 filas).
SELECT N'Opinion (TipoOpinion, CodigoOrigen)' AS Regla, COUNT(*) AS GruposDuplicados
FROM (SELECT TipoOpinion, CodigoOrigen FROM dbo.Opinion GROUP BY TipoOpinion, CodigoOrigen HAVING COUNT(*) > 1) x
UNION ALL
SELECT N'Cliente (Email)', COUNT(*)
FROM (SELECT Email FROM dbo.Cliente GROUP BY Email HAVING COUNT(*) > 1) x
UNION ALL
SELECT N'Producto (Nombre, Categoría)', COUNT(*)
FROM (SELECT Nombre, IdCategoria FROM dbo.Producto GROUP BY Nombre, IdCategoria HAVING COUNT(*) > 1) x
UNION ALL
SELECT N'Opinión en más de un subtipo', COUNT(*)
FROM (SELECT IdOpinion FROM (SELECT IdOpinion FROM dbo.Encuesta UNION ALL SELECT IdOpinion FROM dbo.ResenaWeb
                             UNION ALL SELECT IdOpinion FROM dbo.ComentarioSocial) s
      GROUP BY IdOpinion HAVING COUNT(*) > 1) x;

-- V4. Rechazos de la última carga por etapa, origen y motivo.
SELECT r.Etapa, r.Origen, r.Motivo, COUNT(*) AS Filas
FROM stg.RegistroRechazado r
WHERE r.IdEjecucion = (SELECT MAX(IdEjecucion) FROM stg.EjecucionCarga WHERE Proceso = N'CargaTransaccional' AND Estado = N'Exitoso')
  AND r.Etapa IN (N'Validacion', N'Integridad')
GROUP BY r.Etapa, r.Origen, r.Motivo
ORDER BY Filas DESC;

-- V5. Opiniones por canal y plataforma (vista dbo.vw_ResumenPorCanal).
SELECT Canal, Plataforma, TotalOpiniones, CalificacionPromedio, Positivas, Neutras, Negativas, PctNegativas
FROM dbo.vw_ResumenPorCanal
ORDER BY Canal, Plataforma;

-- V6. Los 5 productos con más opiniones (vista dbo.vw_ResumenPorProducto).
SELECT TOP (5) IdProducto, Producto, Categoria, TotalOpiniones, CalificacionPromedio, Positivas, Neutras, Negativas
FROM dbo.vw_ResumenPorProducto
ORDER BY TotalOpiniones DESC, IdProducto;
GO
