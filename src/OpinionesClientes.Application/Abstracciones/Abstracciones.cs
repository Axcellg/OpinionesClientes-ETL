using OpinionesClientes.Domain.Modelos;

namespace OpinionesClientes.Application.Abstracciones;

/// <summary>Un proceso del ETL que se puede ejecutar solo o junto a los demás.</summary>
public interface IProcesoEtl
{
    string Nombre { get; }
    Task EjecutarAsync(CancellationToken ct);
}

public sealed class OpcionesEtl
{
    public const string Seccion = "Etl";
    public List<string> Procesos { get; set; } = ["CargaTransaccional", "CargaDimensiones", "CargaFacts"];
    public string CarpetaCsv { get; set; } = "Data";
    public int TamanoLote { get; set; } = 100;
    /// <summary>Solo para pruebas: lee todo dbo.Opinion sin la marca de agua (la clave única evita duplicar).</summary>
    public bool IgnorarMarca { get; set; }
}

/// <summary>Archivo CSV leído: encabezado y filas como texto.</summary>
public sealed record ArchivoCsv(string Ruta, string Codificacion, IReadOnlyList<string> Encabezado, IReadOnlyList<(int Linea, string[] Campos)> Filas);

public interface ILectorCsv
{
    IReadOnlyList<string> BuscarArchivos(string carpeta, string patron);
    ArchivoCsv Leer(string ruta);
}

public interface IRepositorioTransaccional
{
    Task<int> IniciarEjecucionAsync(string proceso, CancellationToken ct);
    Task FinalizarEjecucionAsync(int idEjecucion, string estado, string? mensaje, CancellationToken ct);
    Task LimpiarStagingAsync(CancellationToken ct);
    Task<int> InsertarStagingAsync(int idEjecucion, DefinicionArchivo definicion, IReadOnlyList<RegistroLimpio> registros,
                                   IReadOnlyList<Rechazo> rechazos, CancellationToken ct);
    Task<IReadOnlyList<ResultadoCarga>> CargarDboAsync(int idEjecucion, IReadOnlyList<string> procedimientos, CancellationToken ct);
    Task RegistrarResumenAsync(int idEjecucion, ResultadoCarga resultado, CancellationToken ct);
}

public interface IRepositorioDw
{
    Task<int> IniciarControlAsync(string proceso, string tabla, CancellationToken ct);
    Task FinalizarControlAsync(int id, ResultadoDw resultado, string? mensaje, DateTime? ultimaMarca, CancellationToken ct);
    Task<DateTime?> UltimaMarcaAsync(string proceso, string tabla, CancellationToken ct);
    Task<ResultadoDw> EjecutarCargaDimensionAsync(string tabla, string procedimiento, CancellationToken ct);
    Task<bool> ExisteTablaAsync(string tabla, CancellationToken ct);

    Task<IReadOnlyList<OpinionOrigen>> LeerOpinionesNuevasAsync(DateTime? desde, CancellationToken ct);
    Task<IReadOnlyDictionary<string, int>> LlavesProductoAsync(CancellationToken ct);
    Task<IReadOnlyDictionary<string, int>> LlavesClienteAsync(CancellationToken ct);
    Task<IReadOnlyDictionary<string, int>> LlavesFuenteAsync(CancellationToken ct);
    Task<IReadOnlySet<int>> LlavesFechaAsync(CancellationToken ct);
    Task<IReadOnlyList<RangoSentimiento>> RangosSentimientoAsync(CancellationToken ct);
    Task<IReadOnlySet<string>> FactsExistentesAsync(IReadOnlyCollection<string> idsOrigen, CancellationToken ct);
    Task<int> InsertarLoteFactsAsync(IReadOnlyList<FactOpinion> lote, CancellationToken ct);
    Task RegistrarRechazosAsync(int idEjecucion, string etapa, IReadOnlyList<Rechazo> rechazos, CancellationToken ct);
    Task<int> CargarPuentePalabraClaveAsync(CancellationToken ct);
}
