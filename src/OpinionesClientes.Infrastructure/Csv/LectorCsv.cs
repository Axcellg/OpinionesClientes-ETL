using System.Text;
using OpinionesClientes.Application.Abstracciones;

namespace OpinionesClientes.Infrastructure.Csv;

/// <summary>
/// Lector de CSV (RFC 4180: comillas, comas y saltos de línea dentro de comillas).
/// Detecta la codificación: UTF-8 si el archivo es UTF-8 válido, si no Windows-1252.
/// </summary>
public sealed class LectorCsv : ILectorCsv
{
    static LectorCsv() => Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);

    public IReadOnlyList<string> BuscarArchivos(string carpeta, string patron) =>
        Directory.Exists(carpeta)
            ? Directory.GetFiles(carpeta, patron).OrderBy(f => f, StringComparer.OrdinalIgnoreCase).ToList()
            : throw new DirectoryNotFoundException($"No existe la carpeta de CSV {carpeta}");

    public ArchivoCsv Leer(string ruta)
    {
        var bytes = File.ReadAllBytes(ruta);
        if (bytes.Length == 0) throw new InvalidDataException($"{Path.GetFileName(ruta)} está vacío");

        string texto, codificacion;
        try
        {
            texto = new UTF8Encoding(false, throwOnInvalidBytes: true).GetString(bytes);
            codificacion = "UTF-8";
        }
        catch (DecoderFallbackException)
        {
            texto = Encoding.GetEncoding(1252).GetString(bytes);
            codificacion = "Windows-1252";
        }
        texto = texto.TrimStart('﻿');

        var filas = Parsear(texto);
        if (filas.Count == 0) throw new InvalidDataException($"{Path.GetFileName(ruta)} no tiene encabezado");

        var encabezado = filas[0].Campos.Select(c => c.Trim()).ToList();
        var datos = filas.Skip(1).Where(f => !(f.Campos.Length == 1 && string.IsNullOrWhiteSpace(f.Campos[0]))).ToList();
        return new ArchivoCsv(ruta, codificacion, encabezado, datos);
    }

    private static List<(int Linea, string[] Campos)> Parsear(string texto)
    {
        var filas = new List<(int, string[])>();
        var campos = new List<string>();
        var actual = new StringBuilder();
        bool enComillas = false;
        int linea = 1, inicioFila = 1;

        for (int i = 0; i < texto.Length; i++)
        {
            char c = texto[i];
            if (enComillas)
            {
                if (c == '"')
                {
                    if (i + 1 < texto.Length && texto[i + 1] == '"') { actual.Append('"'); i++; }
                    else enComillas = false;
                }
                else
                {
                    if (c == '\n') linea++;
                    actual.Append(c);
                }
                continue;
            }

            switch (c)
            {
                case '"': enComillas = true; break;
                case ',': campos.Add(actual.ToString()); actual.Clear(); break;
                case '\r': break;
                case '\n':
                    campos.Add(actual.ToString()); actual.Clear();
                    filas.Add((inicioFila, campos.ToArray())); campos.Clear();
                    linea++; inicioFila = linea;
                    break;
                default: actual.Append(c); break;
            }
        }
        if (actual.Length > 0 || campos.Count > 0)
        {
            campos.Add(actual.ToString());
            filas.Add((inicioFila, campos.ToArray()));
        }
        return filas;
    }
}
