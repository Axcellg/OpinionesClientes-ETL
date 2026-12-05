namespace OpinionesClientes.Domain.Modelos;

/// <summary>Tipos de dato que el ETL valida en cada columna de un CSV.</summary>
public enum TipoDato { Texto, Entero, Fecha, Email, Codigo }

/// <summary>Regla de una columna del CSV y su columna destino en stg.</summary>
public sealed record ColumnaCsv(
    string Nombre,
    string ColumnaStg,
    TipoDato Tipo,
    bool Obligatoria = true,
    int LongitudMaxima = 200,
    int? Minimo = null,
    int? Maximo = null,
    string? Patron = null,
    IReadOnlyList<string>? ValoresPermitidos = null);

/// <summary>Estructura esperada de un archivo CSV del proyecto.</summary>
public sealed record DefinicionArchivo(
    string Nombre,
    string PatronArchivo,
    string TablaStg,
    string ColumnaClave,
    IReadOnlyList<ColumnaCsv> Columnas,
    string? ColumnaClasificacionCalculada = null);

/// <summary>Fila ya limpia: columna stg -> valor normalizado.</summary>
public sealed class RegistroLimpio
{
    public required int NumeroLinea { get; init; }
    public required string Clave { get; init; }
    public Dictionary<string, string?> Valores { get; } = new(StringComparer.OrdinalIgnoreCase);
}

public sealed record Rechazo(string Origen, string CodigoOrigen, string Motivo);

/// <summary>Conteos de un archivo o una tabla en una etapa de la carga.</summary>
public sealed record ResultadoCarga(
    string Etapa, string Objeto, int Procesados, int Insertados, int Duplicados, int Rechazados);

/// <summary>Conteos de la carga de una tabla del DW.</summary>
public sealed record ResultadoDw(
    string Tabla, int Leidos, int Insertados, int Actualizados, int Omitidos, int Rechazados, string Estado);

/// <summary>Una opinión de dbo lista para convertirse en fact (dw.vw_OpinionesOrigen).</summary>
public sealed class OpinionOrigen
{
    public int IdOpinion { get; init; }
    public string TipoOpinion { get; init; } = "";
    public DateTime Fecha { get; init; }
    public DateTime FechaRegistro { get; init; }
    public int IdProducto { get; init; }
    public int? IdCliente { get; init; }
    public string Canal { get; init; } = "";
    public string? Plataforma { get; init; }
    public byte? CalificacionOrigen { get; init; }
    public string? Clasificacion { get; init; }
    public string Comentario { get; init; } = "";
}

/// <summary>Fila de dw.Fact_Opiniones.</summary>
public sealed class FactOpinion
{
    public int FechaKey { get; init; }
    public int ProductoKey { get; init; }
    public int ClienteKey { get; init; }
    public int FuenteKey { get; init; }
    public byte SentimientoKey { get; init; }
    public int EventoKey { get; init; }
    public string IdOpinionOrigen { get; init; } = "";
    public string? TextoComentario { get; init; }
    public byte? Calificacion { get; init; }
    public decimal PuntajeSentimiento { get; init; }
    public bool EsSatisfecho { get; init; }
    public int LongitudComentario { get; init; }
    public byte CantidadComentario { get; init; } = 1;
}

public sealed record RangoSentimiento(byte SentimientoKey, string Clasificacion, decimal Minimo, decimal Maximo);
