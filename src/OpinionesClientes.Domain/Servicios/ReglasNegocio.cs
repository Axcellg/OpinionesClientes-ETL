using System.Globalization;
using System.Text;
using OpinionesClientes.Domain.Modelos;

namespace OpinionesClientes.Domain.Servicios;

/// <summary>
/// Clasifica un comentario sin calificación (redes sociales) contando
/// términos positivos y negativos de un diccionario fijo.
/// </summary>
public static class ClasificadorSentimiento
{
    private static readonly string[] Positivos =
    [
        "excelente", "recomiendo", "recomendable", "satisfecho", "contento", "encanta",
        "gran relacion", "perfecto", "superior", "rapido y", "supero"
    ];

    private static readonly string[] Negativos =
    [
        "mala", "malo", "pesima", "pesimo", "danado", "decepcionado", "insatisfecho",
        "no cumple", "no funciona", "tardio", "se rompio", "no lo recomiendo"
    ];

    public static string Clasificar(string? comentario)
    {
        if (string.IsNullOrWhiteSpace(comentario)) return "Neutra";
        var texto = Texto.SinAcentos(comentario).ToLowerInvariant();
        int neg = Negativos.Count(texto.Contains);
        // "no lo recomiendo" contiene "recomiendo": se descuenta.
        int pos = Positivos.Count(texto.Contains) - (texto.Contains("no lo recomiendo") ? 1 : 0);
        if (pos > neg) return "Positiva";
        if (neg > pos) return "Negativa";
        return "Neutra";
    }

    /// <summary>Clasificación de una reseña a partir de su rating 1 a 5.</summary>
    public static string PorCalificacion(int rating) => rating >= 4 ? "Positiva" : rating == 3 ? "Neutra" : "Negativa";
}

/// <summary>Medidas de la tabla de hechos.</summary>
public static class CalculadoraMedidas
{
    /// <summary>(Calificacion - 3) / 2 o, sin calificación, 0.6 / 0 / -0.6 según la clasificación.</summary>
    public static decimal PuntajeSentimiento(byte? calificacion, string? clasificacion)
    {
        if (calificacion is >= 1 and <= 5) return Math.Round((calificacion.Value - 3) / 2m, 3);
        return clasificacion switch
        {
            "Positiva" => 0.6m,
            "Negativa" => -0.6m,
            _ => 0m
        };
    }

    public static RangoSentimiento? Sentimiento(decimal puntaje, IReadOnlyList<RangoSentimiento> rangos) =>
        rangos.FirstOrDefault(r => puntaje >= r.Minimo && puntaje <= r.Maximo);

    /// <summary>Satisfecho si la calificación es 4 o 5, o si no hay calificación y el sentimiento es positivo.</summary>
    public static bool EsSatisfecho(byte? calificacion, string clasificacionSentimiento) =>
        calificacion.HasValue ? calificacion.Value >= 4 : clasificacionSentimiento == "Positivo";

    public static int FechaKey(DateTime fecha) => fecha.Year * 10000 + fecha.Month * 100 + fecha.Day;
}

public static class Texto
{
    public static string SinAcentos(string valor)
    {
        var normal = valor.Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder(normal.Length);
        foreach (var c in normal)
            if (CharUnicodeInfo.GetUnicodeCategory(c) != UnicodeCategory.NonSpacingMark) sb.Append(c);
        return sb.ToString().Normalize(NormalizationForm.FormC);
    }

    /// <summary>Nombre de columna comparable: sin acentos, sin espacios, en minúsculas.</summary>
    public static string NormalizarEncabezado(string valor) =>
        SinAcentos(valor).Replace(" ", "").Replace("_", "").Trim().ToLowerInvariant();
}
