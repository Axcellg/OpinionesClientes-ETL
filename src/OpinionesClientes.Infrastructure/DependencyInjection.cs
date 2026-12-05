using Microsoft.Extensions.DependencyInjection;
using OpinionesClientes.Application.Abstracciones;
using OpinionesClientes.Application.Procesos;
using OpinionesClientes.Infrastructure.Csv;
using OpinionesClientes.Infrastructure.Persistencia;

namespace OpinionesClientes.Infrastructure;

public static class DependencyInjection
{
    public static IServiceCollection AgregarEtl(this IServiceCollection services)
    {
        services.AddSingleton<FabricaConexion>();
        services.AddSingleton<ILectorCsv, LectorCsv>();
        services.AddSingleton<IRepositorioTransaccional, RepositorioTransaccional>();
        services.AddSingleton<IRepositorioDw, RepositorioDw>();
        services.AddSingleton<IProcesoEtl, CargaTransaccional>();
        services.AddSingleton<IProcesoEtl, CargaDimensiones>();
        services.AddSingleton<IProcesoEtl, CargaFacts>();
        return services;
    }
}
