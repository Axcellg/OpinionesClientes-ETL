# OpinionesClientes.ETL

Proceso ETL del Sistema de Análisis de Opiniones de Clientes.
Electiva 1: Introducción a Big Data, ITLA, sección 2026-C-3. Docente: Francis Ramirez.
Estudiante: Axcell Gabriel Hernández (2025-1260).

El proyecto cubre tres prácticas sobre la misma base de datos, `OpinionesClientesDB` (SQL Server):

| Proceso | Práctica | Flujo |
|---|---|---|
| `CargaTransaccional` | Carga de la base de datos transaccional | CSV -> `stg` -> `dbo` |
| `CargaDimensiones` | Carga de dimensiones | `dbo` -> `dw.Dim_*` |
| `CargaFacts` | Carga de facts | `dbo` -> `dw.Fact_Opiniones` (incremental) |

## Arquitectura

Solución .NET 8 con un Worker Service que corre una vez y termina. Está organizada por capas:

```
src/
  OpinionesClientes.Domain          modelos y reglas de negocio (clasificador de sentimiento, medidas de la fact)
  OpinionesClientes.Application     interfaces, definición y validación de los CSV, los tres procesos
  OpinionesClientes.Infrastructure  lector de CSV, repositorios SQL Server (Dapper, SqlBulkCopy)
  OpinionesClientes.Worker          host, configuración (appsettings.json) y ejecución
Database/                           scripts SQL
Data/                               CSV de origen
```

```
CSV --(validar, limpiar, deduplicar)--> stg --(integridad referencial, procedimientos)--> dbo
dbo --(upsert SCD 1)--> dw.Dim_*        dbo --(marca de agua + clave única, lotes)--> dw.Fact_Opiniones
```

### Validaciones de la carga transaccional

- Estructura: el encabezado de cada CSV debe tener las columnas esperadas (sin importar acentos ni mayúsculas).
- Cantidad de columnas por fila, campos obligatorios, tipos (entero, fecha, correo, código) y rangos (calificación 1 a 5).
- Limpieza: espacios, mayúsculas en códigos, minúsculas en correos, fechas en varios formatos llevadas a `yyyy-MM-dd`,
  valores de catálogo llevados a su forma canónica. Detección de codificación UTF-8 o Windows-1252.
- Duplicados dentro del archivo (por Id) y contra la base (lo que ya existe en `dbo`).
- Integridad referencial en `dbo`: cliente, producto, fuente y red social deben existir.
- Rechazos en `stg.RegistroRechazado` con el motivo. Transacción por archivo en `stg` y una transacción para todo `stg -> dbo`.

### Cómo la carga de facts carga solo lo necesario

1. Marca de agua: lee de `dbo.Opinion` solo las filas con `FechaRegistro` mayor que la `UltimaMarca` de la última carga exitosa en `dw.EtlControl`.
2. Clave única: antes de insertar descarta las que ya existen en `dw.Fact_Opiniones` por `(FuenteKey, IdOpinionOrigen)`.
3. Producto o fecha sin dimensión: se rechaza y se registra el motivo. Cliente no encontrado o anónimo: llave 0 (Desconocido).
4. Inserción por lotes (`Etl:TamanoLote`) con una transacción por lote. Si falla, la marca no avanza.

## Configuración

`src/OpinionesClientes.Worker/appsettings.json`:

```json
"ConnectionStrings": {
  "OpinionesClientesDB": "Server=localhost;Database=OpinionesClientesDB;Integrated Security=True;TrustServerCertificate=True;"
},
"Etl": {
  "Procesos": [ "CargaTransaccional", "CargaDimensiones", "CargaFacts" ],
  "CarpetaCsv": "Data",
  "TamanoLote": 100
}
```

Usa autenticación de Windows. Cambie `Server` si su instancia tiene otro nombre (por ejemplo `.\SQLEXPRESS`).
`CarpetaCsv` puede ser una ruta absoluta o relativa; si es relativa se busca hacia arriba desde la carpeta actual.

## Scripts de base de datos (carpeta Database), en orden

| Orden | Script | Contenido |
|---|---|---|
| 1 | `00_Crear_Base_Datos.sql` | Crea la base, esquemas `stg` y `dbo`, tablas, PK, FK y catálogos (actividad 3.1). **Borra la base si existe.** |
| 2 | `01_Transaccional.sql` | Ajustes de estructura, tablas de control, procedimientos `stg -> dbo` y vistas. |
| 3 | `02b_Modelo_DW_OpinionesClientesDB.sql` | Modelo estrella `dw` (dimensiones, facts, Dim_Fecha 2023-2027). |
| 4 | `03_DW.sql` | `dw.EtlControl`, vista de origen y procedimientos de dimensiones. |
| 5 | `02_Validacion_Transaccional.sql` | Consultas de validación de la carga transaccional. |
| 6 | `04_Validacion_DW.sql` | Consultas de validación del DW. |
| 7 | `05_Vista_PowerBI.sql` | Vista `dw.vw_PowerBI_Opiniones` para el tablero de Power BI. |
| - | `Prueba_Incremental.sql` | Inserta 3 opiniones en `dbo` para probar la carga incremental de facts. |
| - | `Reinicio_Datos.sql` | Vacía las filas cargadas de `stg`, `dbo` y `dw` sin borrar tablas. |

## Cómo ejecutar

```powershell
dotnet build -c Release
# los tres procesos, en el orden de appsettings.json
dotnet run --project src/OpinionesClientes.Worker -c Release
# un proceso o varios
dotnet run --project src/OpinionesClientes.Worker -c Release -- --proceso CargaTransaccional
dotnet run --project src/OpinionesClientes.Worker -c Release -- --proceso CargaDimensiones
dotnet run --project src/OpinionesClientes.Worker -c Release -- --proceso CargaFacts
dotnet run --project src/OpinionesClientes.Worker -c Release -- --proceso CargaDimensiones,CargaFacts
```

En Visual Studio, el proyecto Worker tiene un perfil de inicio por proceso (`Properties/launchSettings.json`).

Prueba de la carga incremental:

1. `CargaFacts` (primera vez: entra todo).
2. `CargaFacts` otra vez: 0 insertados.
3. Ejecutar `Database/Prueba_Incremental.sql` y luego `CargaFacts`: entran solo las 3 opiniones nuevas.
4. Opcional: `-- --proceso CargaFacts --Etl:IgnorarMarca true` lee todo sin la marca y la clave única descarta las 409 filas.

## Evidencias

La carpeta `Evidencias` tiene las capturas de pantalla de las ejecuciones y consultas, y en `Evidencias/logs` la salida de consola de cada ejecución.
