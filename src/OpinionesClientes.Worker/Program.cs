using OpinionesClientes.Application.Abstracciones;
using OpinionesClientes.Infrastructure;
using OpinionesClientes.Worker;

// Uso:
//   dotnet run                                   -> procesos de appsettings.json (Etl:Procesos)
//   dotnet run -- --proceso CargaFacts           -> solo ese proceso
//   dotnet run -- --proceso CargaTransaccional,CargaDimensiones
var builder = Host.CreateApplicationBuilder(new HostApplicationBuilderSettings
{
    Args = args,
    ContentRootPath = AppContext.BaseDirectory   // appsettings.json junto al ejecutable
});

builder.Services.Configure<OpcionesEtl>(builder.Configuration.GetSection(OpcionesEtl.Seccion));
builder.Services.PostConfigure<OpcionesEtl>(o =>
{
    var proceso = builder.Configuration["proceso"];
    if (!string.IsNullOrWhiteSpace(proceso))
        o.Procesos = proceso.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).ToList();
    o.CarpetaCsv = RutaCsv.Resolver(o.CarpetaCsv);
});
builder.Services.AgregarEtl();
builder.Services.AddHostedService<EtlWorker>();

await builder.Build().RunAsync();
