using System.Diagnostics;
using System.Text;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using OpinionesClientes.Application.Abstracciones;
using OpinionesClientes.Application.Validacion;
using OpinionesClientes.Domain.Modelos;
using OpinionesClientes.Domain.Servicios;

namespace OpinionesClientes.Application.Procesos;

/// <summary>Práctica 1: CSV -> stg -> dbo.</summary>
public sealed class CargaTransaccional(
    ILectorCsv lector, IRepositorioTransaccional repo, IOptions<OpcionesEtl> opciones, ILogger<CargaTransaccional> log) : IProcesoEtl
{
    public string Nombre => "CargaTransaccional";

    // Orden de las relaciones: catálogos, maestros y después opiniones con sus subtipos.
    private static readonly string[] ProcedimientosDbo =
    [
        "dbo.usp_CargarCategoria", "dbo.usp_CargarProducto", "dbo.usp_CargarCliente", "dbo.usp_CargarFuenteDatos",
        "dbo.usp_CargarEncuestas", "dbo.usp_CargarResenasWeb", "dbo.usp_CargarComentariosSociales"
    ];

    public async Task EjecutarAsync(CancellationToken ct)
    {
        var reloj = Stopwatch.StartNew();
        var carpeta = opciones.Value.CarpetaCsv;
        var idEjecucion = await repo.IniciarEjecucionAsync(Nombre, ct);
        var resultados = new List<ResultadoCarga>();
        log.LogInformation("CargaTransaccional: ejecución {Id}, carpeta de CSV {Carpeta}", idEjecucion, carpeta);

        try
        {
            await repo.LimpiarStagingAsync(ct);

            // Etapa 1: CSV -> stg
            foreach (var def in DefinicionesCsv.Todas)
            {
                var archivos = lector.BuscarArchivos(carpeta, def.PatronArchivo);
                if (archivos.Count == 0)
                {
                    log.LogWarning("No se encontró ningún archivo {Patron}", def.PatronArchivo);
                    continue;
                }

                // Varios archivos (surveys_part1, surveys_part2...) se validan juntos para detectar duplicados entre ellos.
                var validacion = new ResultadoValidacion();
                var claves = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                foreach (var ruta in archivos)
                {
                    try
                    {
                        var archivo = lector.Leer(ruta);
                        var r = ValidadorCsv.Validar(def, archivo);
                        log.LogInformation("  {Archivo} ({Codificacion}): {Filas} filas, estructura válida",
                            Path.GetFileName(ruta), archivo.Codificacion, archivo.Filas.Count);
                        validacion.Procesados += r.Procesados;
                        validacion.Duplicados += r.Duplicados;
                        validacion.Rechazos.AddRange(r.Rechazos);
                        foreach (var reg in r.Validos)
                            if (claves.Add(reg.Clave)) validacion.Validos.Add(reg); else validacion.Duplicados++;
                    }
                    catch (InvalidDataException ex)
                    {
                        // Archivo con estructura incorrecta: se rechaza completo y se sigue con los demás.
                        log.LogError("  {Archivo}: {Error}", Path.GetFileName(ruta), ex.Message);
                        validacion.Rechazos.Add(new(Path.GetFileName(ruta), "(archivo)", ex.Message));
                    }
                }

                var insertados = await repo.InsertarStagingAsync(idEjecucion, def, validacion.Validos, validacion.Rechazos, ct);
                var res = new ResultadoCarga("CSV -> stg", string.Join(", ", archivos.Select(Path.GetFileName)),
                    validacion.Procesados, insertados, validacion.Duplicados, validacion.Rechazos.Count);
                resultados.Add(res);
                await repo.RegistrarResumenAsync(idEjecucion, res, ct);
            }

            // Etapa 2: stg -> dbo, en una sola transacción
            var dbo = await repo.CargarDboAsync(idEjecucion, ProcedimientosDbo, ct);
            foreach (var r in dbo)
            {
                resultados.Add(r);
                await repo.RegistrarResumenAsync(idEjecucion, r, ct);
            }

            await repo.FinalizarEjecucionAsync(idEjecucion, "Exitoso", null, ct);
            log.LogInformation("{Resumen}", Resumen(idEjecucion, resultados, reloj.Elapsed));
        }
        catch (Exception ex)
        {
            await repo.FinalizarEjecucionAsync(idEjecucion, "Fallido", ex.Message, CancellationToken.None);
            log.LogError(ex, "CargaTransaccional falló. Se deshicieron los cambios de la etapa en curso.");
            throw;
        }
    }

    private static string Resumen(int id, List<ResultadoCarga> res, TimeSpan tiempo)
    {
        var sb = new StringBuilder();
        sb.AppendLine().AppendLine($"===== RESUMEN CargaTransaccional (ejecución {id}) =====");
        sb.AppendLine($"{"Etapa",-11} {"Archivo / tabla",-36} {"Proces.",8} {"Insert.",8} {"Duplic.",8} {"Rechaz.",8}");
        sb.AppendLine(new string('-', 84));
        foreach (var r in res)
            sb.AppendLine($"{r.Etapa,-11} {Corto(r.Objeto, 36),-36} {r.Procesados,8} {r.Insertados,8} {r.Duplicados,8} {r.Rechazados,8}");
        sb.AppendLine(new string('-', 84));
        foreach (var g in res.GroupBy(r => r.Etapa))
            sb.AppendLine($"{"Total",-11} {g.Key,-36} {g.Sum(r => r.Procesados),8} {g.Sum(r => r.Insertados),8} {g.Sum(r => r.Duplicados),8} {g.Sum(r => r.Rechazados),8}");
        sb.Append($"Tiempo total: {tiempo.TotalSeconds:N2} s");
        return sb.ToString();
    }

    internal static string Corto(string s, int n) => s.Length <= n ? s : s[..(n - 1)] + "…";
}

/// <summary>Práctica 2: dbo -> dimensiones del DW.</summary>
public sealed class CargaDimensiones(IRepositorioDw repo, ILogger<CargaDimensiones> log) : IProcesoEtl
{
    public string Nombre => "CargaDimensiones";

    private static readonly (string Tabla, string Procedimiento)[] Pasos =
    [
        ("dw.Dim_Fecha", "dw.usp_ValidarDimFecha"),
        ("dw.Dim_Fuente", "dw.usp_CargarDimFuente"),
        ("dw.Dim_Producto", "dw.usp_CargarDimProducto"),
        ("dw.Dim_Cliente", "dw.usp_CargarDimCliente"),
        ("dw.Dim_Evento", ""),
        ("dw.Dim_PalabraClave", "dw.usp_CargarDimPalabraClave")
    ];

    public async Task EjecutarAsync(CancellationToken ct)
    {
        var reloj = Stopwatch.StartNew();
        var resultados = new List<ResultadoDw>();
        log.LogInformation("CargaDimensiones: inicio");

        foreach (var (tabla, proc) in Pasos)
        {
            var id = await repo.IniciarControlAsync(Nombre, tabla, ct);
            try
            {
                ResultadoDw r;
                if (tabla == "dw.Dim_Evento")
                {
                    // dbo no tiene tabla de eventos: se conserva solo la fila 0 (Sin evento).
                    var hayFuente = await repo.ExisteTablaAsync("dbo.Evento", ct);
                    r = new ResultadoDw(tabla, 0, 0, 0, 0, 0, "Exitoso");
                    log.LogInformation("  {Tabla}: {Mensaje}", tabla,
                        hayFuente ? "dbo.Evento existe pero no se definió su carga" : "dbo no tiene eventos, se mantiene la fila 0 (Sin evento)");
                    await repo.FinalizarControlAsync(id, r, "Sin tabla de eventos en dbo", null, ct);
                }
                else
                {
                    r = await repo.EjecutarCargaDimensionAsync(tabla, proc, ct);
                    await repo.FinalizarControlAsync(id, r, null, null, ct);
                }
                resultados.Add(r);
            }
            catch (Exception ex)
            {
                var fallo = new ResultadoDw(tabla, 0, 0, 0, 0, 0, "Fallido");
                await repo.FinalizarControlAsync(id, fallo, ex.Message, null, CancellationToken.None);
                log.LogError(ex, "Falló la carga de {Tabla}", tabla);
                resultados.Add(fallo);
                throw;
            }
        }

        var sb = new StringBuilder();
        sb.AppendLine().AppendLine("===== RESUMEN CargaDimensiones =====");
        sb.AppendLine($"{"Tabla",-22} {"Leídos",8} {"Insert.",8} {"Actual.",8} {"Omitid.",8}  Estado");
        sb.AppendLine(new string('-', 70));
        foreach (var r in resultados)
            sb.AppendLine($"{r.Tabla,-22} {r.Leidos,8} {r.Insertados,8} {r.Actualizados,8} {r.Omitidos,8}  {r.Estado}");
        sb.Append($"Tiempo total: {reloj.Elapsed.TotalSeconds:N2} s");
        log.LogInformation("{Resumen}", sb.ToString());
    }
}

/// <summary>
/// Práctica 3: dbo -> dw.Fact_Opiniones cargando solo lo necesario:
/// 1) marca de agua (FechaRegistro > UltimaMarca de dw.EtlControl);
/// 2) descarte de lo que ya existe por (FuenteKey, IdOpinionOrigen).
/// </summary>
public sealed class CargaFacts(IRepositorioDw repo, IOptions<OpcionesEtl> opciones, ILogger<CargaFacts> log) : IProcesoEtl
{
    public string Nombre => "CargaFacts";
    private const string Tabla = "dw.Fact_Opiniones";

    public async Task EjecutarAsync(CancellationToken ct)
    {
        var reloj = Stopwatch.StartNew();
        var id = await repo.IniciarControlAsync(Nombre, Tabla, ct);
        var marcaAnterior = opciones.Value.IgnorarMarca ? null : await repo.UltimaMarcaAsync(Nombre, Tabla, ct);
        if (opciones.Value.IgnorarMarca) log.LogWarning("IgnorarMarca activo: se lee todo dbo.Opinion para probar el descarte por clave única");
        int leidos = 0, insertados = 0, omitidos = 0, lotes = 0;
        var rechazos = new List<Rechazo>();
        DateTime? nuevaMarca = marcaAnterior;

        try
        {
            log.LogInformation("CargaFacts: control {Id}, última marca {Marca}", id,
                marcaAnterior?.ToString("yyyy-MM-dd HH:mm:ss") ?? "(ninguna, primera carga: entra todo)");

            // 1. Solo las opiniones registradas después de la última marca
            var origen = await repo.LeerOpinionesNuevasAsync(marcaAnterior, ct);
            leidos = origen.Count;
            log.LogInformation("  Leídas de dbo con FechaRegistro > marca: {Leidos}", leidos);

            if (leidos > 0)
            {
                // 2. Llaves de las dimensiones en memoria
                var productos = await repo.LlavesProductoAsync(ct);
                var clientes = await repo.LlavesClienteAsync(ct);
                var fuentes = await repo.LlavesFuenteAsync(ct);
                var fechas = await repo.LlavesFechaAsync(ct);
                var rangos = await repo.RangosSentimientoAsync(ct);

                // 3. Descartar las que ya están en la tabla de hechos
                var existentes = await repo.FactsExistentesAsync(origen.Select(o => o.IdOpinion.ToString()).ToList(), ct);

                var nuevas = new List<FactOpinion>();
                foreach (var o in origen)
                {
                    var codigo = o.IdOpinion.ToString();
                    var motivos = new List<string>();

                    if (!fuentes.TryGetValue($"{o.Canal}|{o.Plataforma}", out var fuenteKey))
                        motivos.Add($"Fuente {o.Canal}/{o.Plataforma} no existe en Dim_Fuente");
                    if (existentes.Contains($"{fuenteKey}|{codigo}") && motivos.Count == 0)
                    {
                        omitidos++;
                        continue;
                    }

                    if (!productos.TryGetValue(o.IdProducto.ToString(), out var productoKey))
                        motivos.Add($"Producto {o.IdProducto} no existe en Dim_Producto");
                    var fechaKey = CalculadoraMedidas.FechaKey(o.Fecha);
                    if (!fechas.Contains(fechaKey))
                        motivos.Add($"Fecha {o.Fecha:yyyy-MM-dd} no existe en Dim_Fecha");

                    // Cliente anónimo o no encontrado -> miembro Desconocido (0)
                    var clienteKey = o.IdCliente is int ic && clientes.TryGetValue(ic.ToString(), out var ck) ? ck : 0;

                    var calificacion = o.CalificacionOrigen is >= 1 and <= 5 ? o.CalificacionOrigen : null;
                    var puntaje = CalculadoraMedidas.PuntajeSentimiento(calificacion, o.Clasificacion);
                    var sentimiento = CalculadoraMedidas.Sentimiento(puntaje, rangos);
                    if (sentimiento is null) motivos.Add($"Puntaje {puntaje} sin rango en Dim_Sentimiento");

                    if (motivos.Count > 0)
                    {
                        rechazos.Add(new("Fact_Opiniones", codigo, string.Join("; ", motivos)));
                        continue;
                    }

                    nuevas.Add(new FactOpinion
                    {
                        FechaKey = fechaKey,
                        ProductoKey = productoKey,
                        ClienteKey = clienteKey,
                        FuenteKey = fuenteKey,
                        SentimientoKey = sentimiento!.SentimientoKey,
                        EventoKey = 0,
                        IdOpinionOrigen = codigo,
                        TextoComentario = o.Comentario,
                        Calificacion = calificacion,
                        PuntajeSentimiento = puntaje,
                        EsSatisfecho = CalculadoraMedidas.EsSatisfecho(calificacion, sentimiento.Clasificacion),
                        LongitudComentario = o.Comentario.Length,
                        CantidadComentario = 1
                    });
                }

                // 4. Inserción por lotes, una transacción por lote
                var tamano = Math.Max(1, opciones.Value.TamanoLote);
                foreach (var lote in nuevas.Chunk(tamano))
                {
                    lotes++;
                    var n = await repo.InsertarLoteFactsAsync(lote, ct);
                    insertados += n;
                    log.LogInformation("  Lote {Lote}: {N} filas insertadas", lotes, n);
                }

                if (rechazos.Count > 0) await repo.RegistrarRechazosAsync(id, "DW", rechazos, ct);
                var puente = await repo.CargarPuentePalabraClaveAsync(ct);
                log.LogInformation("  Fact_OpinionPalabraClave: {N} filas nuevas", puente);

                nuevaMarca = origen.Max(o => o.FechaRegistro);
                if (marcaAnterior is { } m && m > nuevaMarca) nuevaMarca = m;
            }

            var r = new ResultadoDw(Tabla, leidos, insertados, 0, omitidos, rechazos.Count, "Exitoso");
            await repo.FinalizarControlAsync(id, r, null, nuevaMarca, ct);

            var sb = new StringBuilder();
            sb.AppendLine().AppendLine($"===== RESUMEN CargaFacts (control {id}) =====");
            sb.AppendLine($"Marca anterior     : {marcaAnterior?.ToString("yyyy-MM-dd HH:mm:ss") ?? "(ninguna)"}");
            sb.AppendLine($"Leídos de dbo      : {leidos}");
            sb.AppendLine($"Ya existían (omit.): {omitidos}");
            sb.AppendLine($"Rechazados         : {rechazos.Count}");
            sb.AppendLine($"Insertados         : {insertados} en {lotes} lote(s) de hasta {opciones.Value.TamanoLote}");
            sb.AppendLine($"Nueva marca        : {nuevaMarca?.ToString("yyyy-MM-dd HH:mm:ss") ?? "(ninguna)"}");
            sb.Append($"Tiempo total       : {reloj.Elapsed.TotalSeconds:N2} s");
            foreach (var g in rechazos.GroupBy(x => x.Motivo)) sb.Append($"\n  Rechazo: {g.Key} ({g.Count()})");
            log.LogInformation("{Resumen}", sb.ToString());
        }
        catch (Exception ex)
        {
            // La marca no avanza: la próxima ejecución vuelve a leer desde la marca anterior
            // y la clave única evita duplicar los lotes que sí se confirmaron.
            var r = new ResultadoDw(Tabla, leidos, insertados, 0, omitidos, rechazos.Count, "Fallido");
            await repo.FinalizarControlAsync(id, r, ex.Message, marcaAnterior, CancellationToken.None);
            log.LogError(ex, "CargaFacts falló después de {Lotes} lote(s) confirmados", lotes);
            throw;
        }
    }
}
