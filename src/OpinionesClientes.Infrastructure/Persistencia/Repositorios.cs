using System.Data;
using Dapper;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using OpinionesClientes.Application.Abstracciones;
using OpinionesClientes.Domain.Modelos;

namespace OpinionesClientes.Infrastructure.Persistencia;

public sealed class FabricaConexion(IConfiguration configuracion)
{
    private readonly string _cadena = configuracion.GetConnectionString("OpinionesClientesDB")
        ?? throw new InvalidOperationException("Falta ConnectionStrings:OpinionesClientesDB en appsettings.json");

    public async Task<SqlConnection> AbrirAsync(CancellationToken ct)
    {
        var cn = new SqlConnection(_cadena);
        await cn.OpenAsync(ct);
        return cn;
    }
}

public sealed class RepositorioTransaccional(FabricaConexion fabrica) : IRepositorioTransaccional
{
    public async Task<int> IniciarEjecucionAsync(string proceso, CancellationToken ct)
    {
        await using var cn = await fabrica.AbrirAsync(ct);
        var p = new DynamicParameters(new { Proceso = proceso });
        p.Add("IdEjecucion", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await cn.ExecuteAsync("stg.usp_IniciarEjecucion", p, commandType: CommandType.StoredProcedure);
        return p.Get<int>("IdEjecucion");
    }

    public async Task FinalizarEjecucionAsync(int idEjecucion, string estado, string? mensaje, CancellationToken ct)
    {
        await using var cn = await fabrica.AbrirAsync(ct);
        await cn.ExecuteAsync("stg.usp_FinalizarEjecucion",
            new { IdEjecucion = idEjecucion, Estado = estado, MensajeError = mensaje?[..Math.Min(mensaje.Length, 2000)] },
            commandType: CommandType.StoredProcedure);
    }

    public async Task LimpiarStagingAsync(CancellationToken ct)
    {
        await using var cn = await fabrica.AbrirAsync(ct);
        await cn.ExecuteAsync("stg.usp_LimpiarStaging", commandType: CommandType.StoredProcedure);
    }

    /// <summary>Inserta los válidos en stg y los rechazos en stg.RegistroRechazado, en una transacción por archivo.</summary>
    public async Task<int> InsertarStagingAsync(int idEjecucion, DefinicionArchivo def, IReadOnlyList<RegistroLimpio> registros,
                                                IReadOnlyList<Rechazo> rechazos, CancellationToken ct)
    {
        await using var cn = await fabrica.AbrirAsync(ct);
        await using var tx = (SqlTransaction)await cn.BeginTransactionAsync(ct);
        try
        {
            var columnas = def.Columnas.Select(c => c.ColumnaStg).ToList();
            if (def.ColumnaClasificacionCalculada is { } extra) columnas.Add(extra);

            var tabla = new DataTable();
            foreach (var c in columnas) tabla.Columns.Add(c, typeof(string));
            foreach (var r in registros)
                tabla.Rows.Add(columnas.Select(c => (object?)r.Valores.GetValueOrDefault(c) ?? DBNull.Value).ToArray());

            using (var bulk = new SqlBulkCopy(cn, SqlBulkCopyOptions.CheckConstraints, tx) { DestinationTableName = def.TablaStg })
            {
                foreach (var c in columnas) bulk.ColumnMappings.Add(c, c);
                await bulk.WriteToServerAsync(tabla, ct);
            }

            foreach (var r in rechazos)
                await cn.ExecuteAsync("stg.usp_RegistrarRechazo",
                    new { IdEjecucion = idEjecucion, Etapa = "Validacion", r.Origen, r.CodigoOrigen, r.Motivo },
                    tx, commandType: CommandType.StoredProcedure);

            await tx.CommitAsync(ct);
            return tabla.Rows.Count;
        }
        catch
        {
            await tx.RollbackAsync(CancellationToken.None);
            throw;
        }
    }

    /// <summary>Ejecuta los procedimientos stg -> dbo en orden dentro de una sola transacción.</summary>
    public async Task<IReadOnlyList<ResultadoCarga>> CargarDboAsync(int idEjecucion, IReadOnlyList<string> procedimientos, CancellationToken ct)
    {
        await using var cn = await fabrica.AbrirAsync(ct);
        await using var tx = (SqlTransaction)await cn.BeginTransactionAsync(ct);
        var resultados = new List<ResultadoCarga>();
        try
        {
            foreach (var proc in procedimientos)
            {
                var r = await cn.QuerySingleAsync<(string Tabla, int Procesados, int Insertados, int Duplicados, int Rechazados)>(
                    proc, new { IdEjecucion = idEjecucion }, tx, commandType: CommandType.StoredProcedure);
                resultados.Add(new ResultadoCarga("stg -> dbo", r.Tabla, r.Procesados, r.Insertados, r.Duplicados, r.Rechazados));
            }
            await tx.CommitAsync(ct);
            return resultados;
        }
        catch
        {
            await tx.RollbackAsync(CancellationToken.None);
            throw;
        }
    }

    public async Task RegistrarResumenAsync(int idEjecucion, ResultadoCarga r, CancellationToken ct)
    {
        await using var cn = await fabrica.AbrirAsync(ct);
        await cn.ExecuteAsync("stg.usp_RegistrarResumen",
            new { IdEjecucion = idEjecucion, r.Etapa, Objeto = r.Objeto.Length > 60 ? r.Objeto[..60] : r.Objeto,
                  r.Procesados, r.Insertados, r.Duplicados, r.Rechazados },
            commandType: CommandType.StoredProcedure);
    }
}

public sealed class RepositorioDw(FabricaConexion fabrica) : IRepositorioDw
{
    public async Task<int> IniciarControlAsync(string proceso, string tabla, CancellationToken ct)
    {
        await using var cn = await fabrica.AbrirAsync(ct);
        var p = new DynamicParameters(new { Proceso = proceso, Tabla = tabla });
        p.Add("Id", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await cn.ExecuteAsync("dw.usp_EtlControl_Iniciar", p, commandType: CommandType.StoredProcedure);
        return p.Get<int>("Id");
    }

    public async Task FinalizarControlAsync(int id, ResultadoDw r, string? mensaje, DateTime? ultimaMarca, CancellationToken ct)
    {
        await using var cn = await fabrica.AbrirAsync(ct);
        await cn.ExecuteAsync("dw.usp_EtlControl_Finalizar",
            new { Id = id, r.Estado, r.Leidos, r.Insertados, r.Actualizados, r.Omitidos, r.Rechazados,
                  MensajeError = mensaje?[..Math.Min(mensaje.Length, 2000)], UltimaMarca = ultimaMarca },
            commandType: CommandType.StoredProcedure);
    }

    public async Task<DateTime?> UltimaMarcaAsync(string proceso, string tabla, CancellationToken ct)
    {
        await using var cn = await fabrica.AbrirAsync(ct);
        var p = new DynamicParameters(new { Proceso = proceso, Tabla = tabla });
        p.Add("UltimaMarca", dbType: DbType.DateTime2, direction: ParameterDirection.Output);
        await cn.ExecuteAsync("dw.usp_EtlControl_UltimaMarca", p, commandType: CommandType.StoredProcedure);
        return p.Get<DateTime?>("UltimaMarca");
    }

    public async Task<ResultadoDw> EjecutarCargaDimensionAsync(string tabla, string procedimiento, CancellationToken ct)
    {
        await using var cn = await fabrica.AbrirAsync(ct);
        var r = await cn.QuerySingleAsync<(int Leidos, int Insertados, int Actualizados, int Omitidos)>(
            procedimiento, commandType: CommandType.StoredProcedure);
        return new ResultadoDw(tabla, r.Leidos, r.Insertados, r.Actualizados, r.Omitidos, 0, "Exitoso");
    }

    public async Task<bool> ExisteTablaAsync(string tabla, CancellationToken ct)
    {
        await using var cn = await fabrica.AbrirAsync(ct);
        return await cn.ExecuteScalarAsync<int>("SELECT CASE WHEN OBJECT_ID(@t, 'U') IS NULL THEN 0 ELSE 1 END", new { t = tabla }) == 1;
    }

    public async Task<IReadOnlyList<OpinionOrigen>> LeerOpinionesNuevasAsync(DateTime? desde, CancellationToken ct)
    {
        await using var cn = await fabrica.AbrirAsync(ct);
        const string sql = """
            SELECT IdOpinion, TipoOpinion, Fecha, FechaRegistro, IdProducto, IdCliente, Canal, Plataforma,
                   CalificacionOrigen, Clasificacion, Comentario
            FROM dw.vw_OpinionesOrigen
            WHERE @Desde IS NULL OR FechaRegistro > @Desde
            ORDER BY FechaRegistro, IdOpinion;
            """;
        return (await cn.QueryAsync<OpinionOrigen>(sql, new { Desde = desde })).ToList();
    }

    public async Task<IReadOnlyDictionary<string, int>> LlavesProductoAsync(CancellationToken ct) =>
        await Diccionario("SELECT ProductoIdOrigen AS Clave, ProductoKey AS Valor FROM dw.Dim_Producto", ct);

    public async Task<IReadOnlyDictionary<string, int>> LlavesClienteAsync(CancellationToken ct) =>
        await Diccionario("SELECT ClienteIdOrigen AS Clave, ClienteKey AS Valor FROM dw.Dim_Cliente WHERE ClienteKey <> 0", ct);

    public async Task<IReadOnlyDictionary<string, int>> LlavesFuenteAsync(CancellationToken ct) =>
        await Diccionario("SELECT Canal + '|' + Plataforma AS Clave, FuenteKey AS Valor FROM dw.Dim_Fuente", ct);

    private async Task<IReadOnlyDictionary<string, int>> Diccionario(string sql, CancellationToken ct)
    {
        await using var cn = await fabrica.AbrirAsync(ct);
        return (await cn.QueryAsync<(string Clave, int Valor)>(sql))
            .ToDictionary(x => x.Clave, x => x.Valor, StringComparer.OrdinalIgnoreCase);
    }

    public async Task<IReadOnlySet<int>> LlavesFechaAsync(CancellationToken ct)
    {
        await using var cn = await fabrica.AbrirAsync(ct);
        return (await cn.QueryAsync<int>("SELECT FechaKey FROM dw.Dim_Fecha")).ToHashSet();
    }

    public async Task<IReadOnlyList<RangoSentimiento>> RangosSentimientoAsync(CancellationToken ct)
    {
        await using var cn = await fabrica.AbrirAsync(ct);
        return (await cn.QueryAsync<RangoSentimiento>(
            "SELECT SentimientoKey, Clasificacion, PuntajeMinimo AS Minimo, PuntajeMaximo AS Maximo FROM dw.Dim_Sentimiento")).ToList();
    }

    /// <summary>Solo consulta las facts de los ids candidatos, no toda la tabla.</summary>
    public async Task<IReadOnlySet<string>> FactsExistentesAsync(IReadOnlyCollection<string> idsOrigen, CancellationToken ct)
    {
        var resultado = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        await using var cn = await fabrica.AbrirAsync(ct);
        foreach (var grupo in idsOrigen.Chunk(1000))
        {
            var filas = await cn.QueryAsync<(int FuenteKey, string IdOpinionOrigen)>(
                "SELECT FuenteKey, IdOpinionOrigen FROM dw.Fact_Opiniones WHERE IdOpinionOrigen IN @Ids", new { Ids = grupo });
            foreach (var f in filas) resultado.Add($"{f.FuenteKey}|{f.IdOpinionOrigen}");
        }
        return resultado;
    }

    public async Task<int> InsertarLoteFactsAsync(IReadOnlyList<FactOpinion> lote, CancellationToken ct)
    {
        var tabla = new DataTable();
        tabla.Columns.Add("FechaKey", typeof(int));
        tabla.Columns.Add("ProductoKey", typeof(int));
        tabla.Columns.Add("ClienteKey", typeof(int));
        tabla.Columns.Add("FuenteKey", typeof(int));
        tabla.Columns.Add("SentimientoKey", typeof(byte));
        tabla.Columns.Add("EventoKey", typeof(int));
        tabla.Columns.Add("IdOpinionOrigen", typeof(string));
        tabla.Columns.Add("TextoComentario", typeof(string));
        tabla.Columns.Add("Calificacion", typeof(byte));
        tabla.Columns.Add("PuntajeSentimiento", typeof(decimal));
        tabla.Columns.Add("EsSatisfecho", typeof(bool));
        tabla.Columns.Add("LongitudComentario", typeof(int));
        tabla.Columns.Add("CantidadComentario", typeof(byte));
        foreach (var f in lote)
            tabla.Rows.Add(f.FechaKey, f.ProductoKey, f.ClienteKey, f.FuenteKey, f.SentimientoKey, f.EventoKey,
                f.IdOpinionOrigen, (object?)f.TextoComentario ?? DBNull.Value, (object?)f.Calificacion ?? DBNull.Value,
                f.PuntajeSentimiento, f.EsSatisfecho, f.LongitudComentario, f.CantidadComentario);

        await using var cn = await fabrica.AbrirAsync(ct);
        await using var tx = (SqlTransaction)await cn.BeginTransactionAsync(ct);
        try
        {
            // CheckConstraints: el bulk copy valida las FK y los CHECK de la tabla de hechos.
            using var bulk = new SqlBulkCopy(cn, SqlBulkCopyOptions.CheckConstraints, tx)
            {
                DestinationTableName = "dw.Fact_Opiniones",
                BatchSize = lote.Count
            };
            foreach (DataColumn c in tabla.Columns) bulk.ColumnMappings.Add(c.ColumnName, c.ColumnName);
            await bulk.WriteToServerAsync(tabla, ct);
            await tx.CommitAsync(ct);
            return tabla.Rows.Count;
        }
        catch
        {
            await tx.RollbackAsync(CancellationToken.None);
            throw;
        }
    }

    public async Task RegistrarRechazosAsync(int idEjecucion, string etapa, IReadOnlyList<Rechazo> rechazos, CancellationToken ct)
    {
        await using var cn = await fabrica.AbrirAsync(ct);
        await using var tx = (SqlTransaction)await cn.BeginTransactionAsync(ct);
        foreach (var r in rechazos)
            await cn.ExecuteAsync("stg.usp_RegistrarRechazo",
                new { IdEjecucion = idEjecucion, Etapa = etapa, r.Origen, r.CodigoOrigen, r.Motivo },
                tx, commandType: CommandType.StoredProcedure);
        await tx.CommitAsync(ct);
    }

    public async Task<int> CargarPuentePalabraClaveAsync(CancellationToken ct)
    {
        await using var cn = await fabrica.AbrirAsync(ct);
        return await cn.QuerySingleAsync<int>("dw.usp_CargarFactOpinionPalabraClave", commandType: CommandType.StoredProcedure);
    }
}
