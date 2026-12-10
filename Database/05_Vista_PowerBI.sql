USE OpinionesClientesDB;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER VIEW dw.vw_PowerBI_Opiniones
AS
SELECT
    COALESCE(TRY_CAST(f.IdOpinionOrigen AS INT), CAST(f.OpinionKey AS INT)) AS IdOpinion,
    d.Fecha,
    d.Anio,
    d.Mes,
    d.NombreMes,
    CONCAT(d.Anio, '-', RIGHT('0' + CAST(d.Mes AS VARCHAR(2)), 2))          AS AnioMes,
    p.NombreProducto                                                       AS Producto,
    p.Categoria,
    CASE WHEN f.ClienteKey = 0 THEN N'Anónimo' ELSE c.NombreCliente END    AS Cliente,
    c.Pais,
    c.RangoEdad,
    c.TipoCliente,
    fu.Canal,
    fu.Plataforma,
    s.Clasificacion                                                        AS Sentimiento,
    f.Calificacion,
    f.PuntajeSentimiento,
    CAST(f.EsSatisfecho AS INT)                                            AS EsSatisfecho,
    1                                                                      AS Cantidad
FROM dw.Fact_Opiniones f
JOIN dw.Dim_Fecha       d  ON d.FechaKey       = f.FechaKey
JOIN dw.Dim_Producto    p  ON p.ProductoKey    = f.ProductoKey
JOIN dw.Dim_Cliente     c  ON c.ClienteKey     = f.ClienteKey
JOIN dw.Dim_Fuente      fu ON fu.FuenteKey     = f.FuenteKey
JOIN dw.Dim_Sentimiento s  ON s.SentimientoKey = f.SentimientoKey;
GO
