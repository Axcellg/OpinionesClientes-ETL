using System.Globalization;
using System.Text.RegularExpressions;
using OpinionesClientes.Application.Abstracciones;
using OpinionesClientes.Domain.Modelos;
using OpinionesClientes.Domain.Servicios;

namespace OpinionesClientes.Application.Validacion;

public sealed class ResultadoValidacion
{
    public List<RegistroLimpio> Validos { get; } = [];
    public List<Rechazo> Rechazos { get; } = [];
    public int Duplicados { get; set; }
    public int Procesados { get; set; }
}

/// <summary>
/// Valida y limpia un CSV: estructura de columnas, campos obligatorios,
/// tipos, formatos, rangos y duplicados dentro del archivo.
/// </summary>
public static partial class ValidadorCsv
{
    private static readonly string[] FormatosFecha =
        ["yyyy-MM-dd", "yyyy/MM/dd", "yyyyMMdd", "dd/MM/yyyy", "d/M/yyyy", "dd-MM-yyyy", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-ddTHH:mm:ss"];

    [GeneratedRegex(@"\s+")] private static partial Regex Espacios();
    [GeneratedRegex(@"^[^@\s]+@[^@\s]+\.[^@\s]+$")] private static partial Regex EmailValido();

    /// <summary>Comprueba que estén todas las columnas esperadas. Devuelve la posición de cada una.</summary>
    public static Dictionary<string, int> ValidarEstructura(DefinicionArchivo def, IReadOnlyList<string> encabezado)
    {
        var posiciones = encabezado
            .Select((nombre, i) => (Nombre: Texto.NormalizarEncabezado(nombre), i))
            .GroupBy(x => x.Nombre)
            .ToDictionary(g => g.Key, g => g.First().i);

        var faltantes = def.Columnas.Where(c => !posiciones.ContainsKey(Texto.NormalizarEncabezado(c.Nombre)))
                                    .Select(c => c.Nombre).ToList();
        if (faltantes.Count > 0)
            throw new InvalidDataException(
                $"Estructura inválida en {def.Nombre}: faltan las columnas {string.Join(", ", faltantes)}. " +
                $"Encabezado leído: {string.Join(", ", encabezado)}");

        return def.Columnas.ToDictionary(c => c.ColumnaStg, c => posiciones[Texto.NormalizarEncabezado(c.Nombre)]);
    }

    public static ResultadoValidacion Validar(DefinicionArchivo def, ArchivoCsv archivo)
    {
        var posiciones = ValidarEstructura(def, archivo.Encabezado);
        var resultado = new ResultadoValidacion();
        var vistos = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var origen = Path.GetFileName(archivo.Ruta);

        foreach (var (linea, campos) in archivo.Filas)
        {
            resultado.Procesados++;
            string claveCruda = posiciones.TryGetValue(def.ColumnaClave, out var pk) && pk < campos.Length ? campos[pk].Trim() : "";

            if (campos.Length != archivo.Encabezado.Count)
            {
                resultado.Rechazos.Add(new(origen, claveCruda,
                    $"Línea {linea}: tiene {campos.Length} columnas y se esperaban {archivo.Encabezado.Count}"));
                continue;
            }

            var registro = new RegistroLimpio { NumeroLinea = linea, Clave = claveCruda };
            var errores = new List<string>();

            foreach (var col in def.Columnas)
            {
                var (valor, error) = LimpiarYValidar(col, campos[posiciones[col.ColumnaStg]]);
                if (error is not null) errores.Add(error);
                registro.Valores[col.ColumnaStg] = valor;
            }

            if (errores.Count > 0)
            {
                resultado.Rechazos.Add(new(origen, claveCruda, $"Línea {linea}: {string.Join("; ", errores)}"));
                continue;
            }

            var clave = registro.Valores[def.ColumnaClave]!;
            if (!vistos.Add(clave))
            {
                resultado.Duplicados++;
                continue;
            }

            if (def.ColumnaClasificacionCalculada is { } colClas)
            {
                registro.Valores[colClas] = registro.Valores.TryGetValue("Rating", out var rating) && rating is not null
                    ? ClasificadorSentimiento.PorCalificacion(int.Parse(rating, CultureInfo.InvariantCulture))
                    : ClasificadorSentimiento.Clasificar(registro.Valores["Comentario"]);
            }

            resultado.Validos.Add(new RegistroLimpio { NumeroLinea = linea, Clave = clave }.Con(registro.Valores));
        }
        return resultado;
    }

    private static RegistroLimpio Con(this RegistroLimpio r, Dictionary<string, string?> valores)
    {
        foreach (var kv in valores) r.Valores[kv.Key] = kv.Value;
        return r;
    }

    /// <summary>Limpia el valor (espacios, mayúsculas, formato de fecha) y valida tipo, formato y rango.</summary>
    public static (string? Valor, string? Error) LimpiarYValidar(ColumnaCsv col, string? crudo)
    {
        var valor = Espacios().Replace((crudo ?? "").Trim().Trim('"'), " ");
        if (valor.Length == 0)
            return col.Obligatoria ? (null, $"{col.Nombre} es obligatorio") : (null, null);

        switch (col.Tipo)
        {
            case TipoDato.Entero:
                if (!int.TryParse(valor, NumberStyles.Integer, CultureInfo.InvariantCulture, out var n))
                {
                    // Acepta 4.0 o 4,0 cuando la parte decimal es cero
                    if (decimal.TryParse(valor.Replace(',', '.'), NumberStyles.Number, CultureInfo.InvariantCulture, out var d) && d == Math.Truncate(d))
                        n = (int)d;
                    else
                        return (valor, $"{col.Nombre} '{valor}' no es un número entero");
                }
                if (col.Minimo is { } min && n < min || col.Maximo is { } max && n > max)
                    return (valor, $"{col.Nombre} {n} fuera de rango ({col.Minimo}-{col.Maximo?.ToString() ?? "sin límite"})");
                return (n.ToString(CultureInfo.InvariantCulture), null);

            case TipoDato.Fecha:
                if (!DateTime.TryParseExact(valor, FormatosFecha, CultureInfo.InvariantCulture, DateTimeStyles.None, out var f))
                    return (valor, $"{col.Nombre} '{valor}' no tiene un formato de fecha válido");
                if (f.Year < 2000 || f > DateTime.Today.AddDays(1))
                    return (valor, $"{col.Nombre} {f:yyyy-MM-dd} fuera del rango permitido");
                return (f.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture), null);

            case TipoDato.Email:
                valor = valor.ToLowerInvariant();
                if (!EmailValido().IsMatch(valor)) return (valor, $"{col.Nombre} '{valor}' no tiene formato de correo");
                break;

            case TipoDato.Codigo:
                valor = valor.ToUpperInvariant();
                if (col.Patron is not null && !Regex.IsMatch(valor, col.Patron))
                    return (valor, $"{col.Nombre} '{valor}' no cumple el formato {col.Patron}");
                break;

            case TipoDato.Texto:
                if (col.ValoresPermitidos is { } permitidos)
                {
                    var canonico = permitidos.FirstOrDefault(p =>
                        string.Equals(Texto.SinAcentos(p), Texto.SinAcentos(valor), StringComparison.OrdinalIgnoreCase));
                    if (canonico is null)
                        return (valor, $"{col.Nombre} '{valor}' no es un valor permitido ({string.Join(", ", permitidos)})");
                    valor = canonico;
                }
                break;
        }

        if (valor.Length > col.LongitudMaxima)
            return (valor, $"{col.Nombre} supera {col.LongitudMaxima} caracteres");
        return (valor, null);
    }
}
