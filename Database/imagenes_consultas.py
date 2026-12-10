"""Ejecuta cada consulta de validación con sqlcmd y guarda su resultado como imagen (matplotlib)."""
import os, re, subprocess, tempfile
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

DB = r"C:\BigData\OpinionesClientes.ETL\Database"
SALIDA = r"C:\BigData\evidencias\consultas"
os.makedirs(SALIDA, exist_ok=True)
SEP = "\x7c"  # |


def consultas_de(archivo, prefijo):
    texto = open(os.path.join(DB, archivo), encoding="utf-8-sig").read()
    partes = re.split(rf"(?m)^(?=-- {prefijo}\d+\.)", texto)
    salida = []
    for p in partes[1:]:
        p = re.split(r"(?m)^GO\s*$", p)[0].strip()
        lineas = p.splitlines()
        titulo = lineas[0][3:].strip()
        # la descripción puede seguir en líneas de comentario que empiezan con "--"
        i = 1
        while i < len(lineas) and lineas[i].startswith("--"):
            titulo += " " + lineas[i][2:].strip()
            i += 1
        salida.append((titulo, "\n".join(lineas[i:])))
    return salida


def ejecutar(sql):
    with tempfile.NamedTemporaryFile("w", suffix=".sql", delete=False, encoding="utf-8") as f:
        f.write("SET NOCOUNT ON;\n" + sql + "\n")
        ruta = f.name
    r = subprocess.run(["sqlcmd", "-S", "localhost", "-E", "-d", "OpinionesClientesDB", "-I", "-f", "65001",
                        "-W", "-s", SEP, "-i", ruta], capture_output=True)
    os.remove(ruta)
    out = r.stdout.decode("utf-8", errors="replace")
    if r.returncode != 0 or "Msg " in out:
        raise RuntimeError(out)
    filas = [l.rstrip("\r") for l in out.splitlines() if l.strip()]
    enc = filas[0].split(SEP)
    datos = [l.split(SEP) for l in filas[2:]]
    return enc, datos


def formato(v):
    if re.fullmatch(r"-?\.\d+", v):
        v = v.replace(".", "0.", 1) if not v.startswith("-") else "-0" + v[1:]
    if re.fullmatch(r"\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d+", v):
        v = v[:19]
    return v


ANCHO_MAX_IN = 8.0   # al ajustarse a 16.6 cm en el PDF, la letra de 9 pt queda en unos 7.3 pt
PULG_CHAR = 0.078    # ancho medio de un carácter de 9 pt (DejaVu Sans)


def partir_encabezado(h):
    """Encabezados de dos palabras en CamelCase van en dos líneas: CalificacionPromedio -> Calificacion / Promedio."""
    partes = re.findall(r"[A-Z][a-záéíóú]+|[A-Z]+(?![a-z])|[a-záéíóú]+|\d+", h)
    if len(h) > 10 and len(partes) >= 2:
        mitad = max(range(1, len(partes)), key=lambda k: -abs(len("".join(partes[:k])) - len("".join(partes[k:]))))
        return "".join(partes[:mitad]) + "\n" + "".join(partes[mitad:])
    return h


def imagen(nombre, titulo, enc, datos):
    import textwrap
    datos = [[formato(c) for c in f] for f in datos]
    datos = [[c.replace(" ", "\n", 1) if re.fullmatch(r"\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}", c) else c for c in f] for f in datos]
    enc2 = [partir_encabezado(h) for h in enc]
    lin = lambda s: max(len(x) for x in s.split("\n"))
    anchos_in = [max([lin(h) * 1.15] + [lin(f[j]) for f in datos]) * PULG_CHAR + 0.18 for j, h in enumerate(enc2)]

    # bloques de columnas que caben en ANCHO_MAX_IN; la primera columna se repite en cada bloque
    bloques, actual = [], [0]
    for j in range(1, len(enc2)):
        if sum(anchos_in[k] for k in actual) + anchos_in[j] > ANCHO_MAX_IN and len(actual) > 1:
            bloques.append(actual); actual = [0]
        actual.append(j)
    bloques.append(actual)

    ancho_fig = max(6.0, max(sum(anchos_in[k] for k in b) for b in bloques) + 0.3)
    lineas_tit = textwrap.wrap(titulo, int(ancho_fig * 8.3))
    cab = 0.25 + 0.27 * len(lineas_tit) + 0.45
    lineas_enc = max(h.count("\n") + 1 for h in enc2)
    lineas_dat = max([c.count("\n") + 1 for f in datos for c in f] or [1])
    alto_enc, alto_fila = 0.12 + 0.18 * lineas_enc, 0.12 + 0.18 * lineas_dat
    altos = [alto_enc + alto_fila * max(1, len(datos)) for _ in bloques]
    alto_fig = cab + sum(altos) + 0.25 * (len(bloques) - 1) + 0.2
    fig = plt.figure(figsize=(ancho_fig, alto_fig), dpi=150)
    fig.text(0.15 / ancho_fig, 1 - 0.2 / alto_fig, "\n".join(lineas_tit), fontsize=12, fontweight="bold", va="top", ha="left", linespacing=1.3)
    nota = f"{len(datos)} fila(s)  |  OpinionesClientesDB, ejecutado con sqlcmd"
    if len(bloques) > 1:
        nota += f"  |  columnas en {len(bloques)} bloques, se repite {enc[0]}"
    fig.text(0.15 / ancho_fig, 1 - (0.25 + 0.27 * len(lineas_tit) + 0.08) / alto_fig, nota, fontsize=9, color="#555555", va="top", ha="left")

    y = alto_fig - cab
    for b, alto in zip(bloques, altos):
        w = sum(anchos_in[k] for k in b)
        ax = fig.add_axes([0.15 / ancho_fig, (y - alto) / alto_fig, w / ancho_fig, alto / alto_fig])
        ax.axis("off")
        celdas = [[f[k] for k in b] for f in datos] or [["(sin filas)"] + [""] * (len(b) - 1)]
        t = ax.table(cellText=celdas, colLabels=[enc2[k] for k in b], colWidths=[anchos_in[k] / w for k in b],
                     loc="upper left", cellLoc="left", bbox=[0, 0, 1, 1])
        t.auto_set_font_size(False)
        t.set_fontsize(9)
        n = len(celdas)
        for (r, c), celda in t.get_celld().items():
            celda.set_edgecolor("#999999")
            celda.PAD = 0.03
            celda.set_height((alto_enc if r == 0 else alto_fila) / alto)
            if r == 0:
                celda.set_facecolor("#D9D9D9")
                celda.set_text_props(fontweight="bold")
            elif r % 2 == 0:
                celda.set_facecolor("#F5F5F5")
        y -= alto + 0.25
    ruta = os.path.join(SALIDA, nombre + ".png")
    fig.savefig(ruta, dpi=150)
    plt.close(fig)
    return ruta

trabajos = []
trabajos.append(("T1_filas_por_tabla", "T1. Filas por tabla de los esquemas stg, dbo y dw",
                 "SELECT s.name + '.' + t.name AS Tabla, SUM(p.rows) AS Filas FROM sys.tables t "
                 "JOIN sys.schemas s ON s.schema_id = t.schema_id "
                 "JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0, 1) "
                 "WHERE s.name IN ('stg', 'dbo', 'dw') AND t.name <> 'sysdiagrams' GROUP BY s.name, t.name ORDER BY 1;"))
for i, (tit, sql) in enumerate(consultas_de("Validacion_Transaccional.sql", "V"), 1):
    trabajos.append((f"V{i}_transaccional", tit, sql))
for i, (tit, sql) in enumerate(consultas_de("Validacion_DW.sql", "D"), 1):
    trabajos.append((f"D{i}_dw", tit, sql))

for nombre, tit, sql in trabajos:
    enc, datos = ejecutar(sql)
    print(imagen(nombre, tit, enc, datos), len(datos), "filas")
