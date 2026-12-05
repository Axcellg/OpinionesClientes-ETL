using System.Diagnostics;
using Microsoft.Extensions.Options;
using OpinionesClientes.Application.Abstracciones;

namespace OpinionesClientes.Worker;

/// <summary>Ejecuta una vez los procesos pedidos, en orden, y detiene la aplicación.</summary>
public sealed class EtlWorker(
    IEnumerable<IProcesoEtl> procesos,
    IOptions<OpcionesEtl> opciones,
    IHostApplicationLifetime vida,
    ILogger<EtlWorker> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken ct)
    {
        var reloj = Stopwatch.StartNew();
        var pedidos = opciones.Value.Procesos;
        log.LogInformation("Procesos a ejecutar: {Procesos}", string.Join(", ", pedidos));
        try
        {
            foreach (var nombre in pedidos)
            {
                var proceso = procesos.FirstOrDefault(p => p.Nombre.Equals(nombre, StringComparison.OrdinalIgnoreCase))
                    ?? throw new ArgumentException(
                        $"Proceso desconocido: {nombre}. Válidos: {string.Join(", ", procesos.Select(p => p.Nombre))}");
                await proceso.EjecutarAsync(ct);
            }
            log.LogInformation("Fin. Tiempo total de la ejecución: {Segundos:N2} s", reloj.Elapsed.TotalSeconds);
        }
        catch (Exception ex)
        {
            log.LogCritical("La ejecución terminó con error: {Mensaje}", ex.Message);
            Environment.ExitCode = 1;
        }
        finally
        {
            vida.StopApplication();
        }
    }
}

public static class RutaCsv
{
    /// <summary>Si la ruta es relativa, la busca subiendo desde el directorio actual y desde el ejecutable.</summary>
    public static string Resolver(string ruta)
    {
        if (Path.IsPathRooted(ruta)) return ruta;
        foreach (var inicio in new[] { Directory.GetCurrentDirectory(), AppContext.BaseDirectory })
        {
            for (var dir = new DirectoryInfo(inicio); dir is not null; dir = dir.Parent)
            {
                var candidato = Path.Combine(dir.FullName, ruta);
                if (Directory.Exists(candidato)) return candidato;
            }
        }
        return Path.GetFullPath(ruta);
    }
}
