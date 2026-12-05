using OpinionesClientes.Domain.Modelos;

namespace OpinionesClientes.Application.Validacion;

/// <summary>
/// Estructura esperada de cada CSV, en el orden de carga que exigen las
/// relaciones: primero los maestros y después las opiniones.
/// </summary>
public static class DefinicionesCsv
{
    private static readonly string[] Clasificaciones = ["Positiva", "Neutra", "Negativa"];

    public static readonly IReadOnlyList<DefinicionArchivo> Todas =
    [
        new("Clientes", "clients*.csv", "stg.Clients", "IdCliente",
        [
            new("IdCliente", "IdCliente", TipoDato.Entero, Minimo: 1),
            new("Nombre", "Nombre", TipoDato.Texto, LongitudMaxima: 100),
            new("Email", "Email", TipoDato.Email, LongitudMaxima: 150)
        ]),
        new("Productos", "products*.csv", "stg.Products", "IdProducto",
        [
            new("IdProducto", "IdProducto", TipoDato.Entero, Minimo: 1),
            new("Nombre", "Nombre", TipoDato.Texto, LongitudMaxima: 100),
            new("Categoria", "Categoria", TipoDato.Texto, LongitudMaxima: 50)
        ]),
        new("FuenteDatos", "fuente_datos*.csv", "stg.FuenteDatos", "IdFuente",
        [
            new("IdFuente", "IdFuente", TipoDato.Codigo, LongitudMaxima: 10, Patron: @"^F\d{1,9}$"),
            new("TipoFuente", "TipoFuente", TipoDato.Texto, ValoresPermitidos: ["CSV", "Web", "Red Social"]),
            new("FechaCarga", "FechaCarga", TipoDato.Fecha)
        ]),
        new("Encuestas", "surveys*.csv", "stg.Surveys", "IdOpinion",
        [
            new("IdOpinion", "IdOpinion", TipoDato.Entero, Minimo: 1),
            new("IdCliente", "IdCliente", TipoDato.Entero, Minimo: 1),
            new("IdProducto", "IdProducto", TipoDato.Entero, Minimo: 1),
            new("Fecha", "Fecha", TipoDato.Fecha),
            new("Comentario", "Comentario", TipoDato.Texto, LongitudMaxima: 500),
            new("Clasificacion", "Clasificacion", TipoDato.Texto, ValoresPermitidos: Clasificaciones),
            new("PuntajeSatisfaccion", "PuntajeSatisfaccion", TipoDato.Entero, Minimo: 1, Maximo: 5),
            new("Fuente", "Fuente", TipoDato.Texto, Obligatoria: false, LongitudMaxima: 30)
        ]),
        new("ResenasWeb", "web_reviews*.csv", "stg.WebReviews", "IdReview",
        [
            new("IdReview", "IdReview", TipoDato.Codigo, LongitudMaxima: 20, Patron: @"^W\d{1,9}$"),
            new("IdCliente", "IdCliente", TipoDato.Codigo, Patron: @"^C\d{1,9}$"),
            new("IdProducto", "IdProducto", TipoDato.Codigo, Patron: @"^P\d{1,9}$"),
            new("Fecha", "Fecha", TipoDato.Fecha),
            new("Comentario", "Comentario", TipoDato.Texto, LongitudMaxima: 500),
            new("Rating", "Rating", TipoDato.Entero, Minimo: 1, Maximo: 5)
        ], ColumnaClasificacionCalculada: "Clasificacion"),
        new("ComentariosSociales", "social_comments*.csv", "stg.SocialComments", "IdComment",
        [
            new("IdComment", "IdComment", TipoDato.Codigo, LongitudMaxima: 20, Patron: @"^T\d{1,9}$"),
            new("IdCliente", "IdCliente", TipoDato.Codigo, Obligatoria: false, Patron: @"^C\d{1,9}$"),
            new("IdProducto", "IdProducto", TipoDato.Codigo, Patron: @"^P\d{1,9}$"),
            new("Fuente", "Fuente", TipoDato.Texto, ValoresPermitidos: ["Facebook", "Instagram", "Twitter"]),
            new("Fecha", "Fecha", TipoDato.Fecha),
            new("Comentario", "Comentario", TipoDato.Texto, LongitudMaxima: 500)
        ], ColumnaClasificacionCalculada: "Clasificacion")
    ];
}
