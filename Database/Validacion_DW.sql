/* =====================================================================
   Script   : 04_Validacion_DW.sql
   Uso      : consultas que prueban la carga de dimensiones y facts.
              Ejecutar después de CargaDimensiones y CargaFacts.
   ===================================================================== */
USE OpinionesClientesDB;
GO

-- D1. Conteos del DW contra dbo.
SELECT N'Productos'  AS Entidad, (SELECT COUNT(*) FROM dbo.Producto) AS Dbo,
       (SELECT COUNT(*) FROM dw.Dim_Producto) AS Dw,
       CASE WHEN (SELECT COUNT(*) FROM dbo.Producto) = (SELECT COUNT(*) FROM dw.Dim_Producto) THEN 'Cuadra' ELSE 'NO cuadra' END AS Resultado
UNION ALL
SELECT N'Clientes (sin la fila 0)', (SELECT COUNT(*) FROM dbo.Cliente), (SELECT COUNT(*) FROM dw.Dim_Cliente WHERE ClienteKey <> 0),
       CASE WHEN (SELECT COUNT(*) FROM dbo.Cliente) = (SELECT COUNT(*) FROM dw.Dim_Cliente WHERE ClienteKey <> 0) THEN 'Cuadra' ELSE 'NO cuadra' END
UNION ALL
SELECT N'Opiniones -> Fact_Opiniones', (SELECT COUNT(*) FROM dbo.Opinion), (SELECT COUNT(*) FROM dw.Fact_Opiniones),
       CASE WHEN (SELECT COUNT(*) FROM dbo.Opinion) = (SELECT COUNT(*) FROM dw.Fact_Opiniones) THEN 'Cuadra' ELSE 'NO cuadra' END
UNION ALL
SELECT N'Fechas de opinión cubiertas por Dim_Fecha', (SELECT COUNT(DISTINCT Fecha) FROM dbo.Opinion),
       (SELECT COUNT(DISTINCT o.Fecha) FROM dbo.Opinion o JOIN dw.Dim_Fecha d ON d.Fecha = o.Fecha),
       CASE WHEN (SELECT COUNT(DISTINCT Fecha) FROM dbo.Opinion) = (SELECT COUNT(DISTINCT o.Fecha) FROM dbo.Opinion o JOIN dw.Dim_Fecha d ON d.Fecha = o.Fecha) THEN 'Cuadra' ELSE 'NO cuadra' END;

-- D2. Facts sin dimensión válida (todo debe dar 0).
SELECT
    SUM(CASE WHEN d.FechaKey       IS NULL THEN 1 ELSE 0 END) AS SinFecha,
    SUM(CASE WHEN p.ProductoKey    IS NULL THEN 1 ELSE 0 END) AS SinProducto,
    SUM(CASE WHEN c.ClienteKey     IS NULL THEN 1 ELSE 0 END) AS SinCliente,
    SUM(CASE WHEN fu.FuenteKey     IS NULL THEN 1 ELSE 0 END) AS SinFuente,
    SUM(CASE WHEN s.SentimientoKey IS NULL THEN 1 ELSE 0 END) AS SinSentimiento,
    SUM(CASE WHEN e.EventoKey      IS NULL THEN 1 ELSE 0 END) AS SinEvento,
    SUM(CASE WHEN f.ClienteKey = 0 THEN 1 ELSE 0 END)         AS ConClienteDesconocido
FROM dw.Fact_Opiniones f
LEFT JOIN dw.Dim_Fecha d        ON d.FechaKey = f.FechaKey
LEFT JOIN dw.Dim_Producto p     ON p.ProductoKey = f.ProductoKey
LEFT JOIN dw.Dim_Cliente c      ON c.ClienteKey = f.ClienteKey
LEFT JOIN dw.Dim_Fuente fu      ON fu.FuenteKey = f.FuenteKey
LEFT JOIN dw.Dim_Sentimiento s  ON s.SentimientoKey = f.SentimientoKey
LEFT JOIN dw.Dim_Evento e       ON e.EventoKey = f.EventoKey;

-- D3. Duplicados en la tabla de hechos (las tres columnas deben dar 0).
SELECT
    (SELECT COUNT(*) FROM (SELECT FuenteKey, IdOpinionOrigen FROM dw.Fact_Opiniones
                           GROUP BY FuenteKey, IdOpinionOrigen HAVING COUNT(*) > 1) x) AS DuplicadosPorFuenteYOrigen,
    (SELECT COUNT(*) FROM (SELECT IdOpinionOrigen FROM dw.Fact_Opiniones
                           GROUP BY IdOpinionOrigen HAVING COUNT(*) > 1) x)            AS DuplicadosPorOrigen,
    (SELECT COUNT(*) FROM dbo.Opinion o
      WHERE NOT EXISTS (SELECT 1 FROM dw.Fact_Opiniones f WHERE f.IdOpinionOrigen = CAST(o.IdOpinion AS VARCHAR(60)))) AS OpinionesSinFact;

-- D4. Distribución por sentimiento.
SELECT s.Clasificacion, COUNT(*) AS Total,
       CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER () AS DECIMAL(5,2)) AS Porcentaje,
       CAST(AVG(f.PuntajeSentimiento) AS DECIMAL(4,3)) AS PuntajePromedio
FROM dw.Fact_Opiniones f
JOIN dw.Dim_Sentimiento s ON s.SentimientoKey = f.SentimientoKey
GROUP BY s.SentimientoKey, s.Clasificacion
ORDER BY s.SentimientoKey;

-- D5. Satisfacción por producto (los 10 con más opiniones).
SELECT TOP (10) p.ProductoIdOrigen, p.NombreProducto, p.Categoria, COUNT(*) AS Opiniones,
       CAST(AVG(CAST(f.Calificacion AS DECIMAL(4,2))) AS DECIMAL(4,2)) AS CalifPromedio,
       CAST(100.0 * SUM(CAST(f.EsSatisfecho AS INT)) / COUNT(*) AS DECIMAL(5,2)) AS PctSatisfaccion
FROM dw.Fact_Opiniones f
JOIN dw.Dim_Producto p ON p.ProductoKey = f.ProductoKey
GROUP BY p.ProductoIdOrigen, p.NombreProducto, p.Categoria
ORDER BY Opiniones DESC, PctSatisfaccion DESC;

-- D6. Proporción de comentarios negativos por canal.
SELECT fu.Canal, COUNT(*) AS Total,
       SUM(CASE WHEN s.Clasificacion = 'Negativo' THEN 1 ELSE 0 END) AS Negativos,
       CAST(100.0 * SUM(CASE WHEN s.Clasificacion = 'Negativo' THEN 1 ELSE 0 END) / COUNT(*) AS DECIMAL(5,2)) AS PctNegativos
FROM dw.Fact_Opiniones f
JOIN dw.Dim_Fuente fu     ON fu.FuenteKey = f.FuenteKey
JOIN dw.Dim_Sentimiento s ON s.SentimientoKey = f.SentimientoKey
GROUP BY fu.Canal
ORDER BY PctNegativos DESC;

-- D7. Tendencia mensual del sentimiento y la satisfacción.
SELECT d.AnioMes, COUNT(*) AS Comentarios,
       CAST(AVG(f.PuntajeSentimiento) AS DECIMAL(4,3)) AS SentimientoPromedio,
       CAST(100.0 * SUM(CAST(f.EsSatisfecho AS INT)) / COUNT(*) AS DECIMAL(5,2)) AS PctSatisfechos
FROM dw.Fact_Opiniones f
JOIN dw.Dim_Fecha d ON d.FechaKey = f.FechaKey
GROUP BY d.AnioMes
ORDER BY d.AnioMes;

-- D8. Bitácora de cargas (dw.EtlControl).
SELECT Id, Proceso, Tabla, FechaInicio, FechaFin, Leidos, Insertados, Actualizados, Omitidos, Rechazados, Estado, UltimaMarca
FROM dw.EtlControl
ORDER BY Id;
GO
