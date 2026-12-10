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


def imagen(nombre, titulo, enc, datos):
    datos = [[formato(c) for c in f] for f in datos]
    import textwrap
    anchos = [max([len(h) * 1.2] + [len(f[j]) for f in datos]) + 2 for j, h in enumerate(enc)]
    ancho_in = max(7.0, sum(anchos) * 0.085 + 0.6)
    lineas = textwrap.wrap(titulo, int(ancho_in * 8.5))
    cab = 0.25 + 0.27 * len(lineas) + 0.45
    alto_in = cab + 0.3 * (len(datos) + 1) + 0.2
    fig = plt.figure(figsize=(ancho_in, alto_in), dpi=150)
    fig.text(0.02, 1 - 0.2 / alto_in, "\n".join(lineas), fontsize=12, fontweight="bold", va="top", ha="left", linespacing=1.3)
    fig.text(0.02, 1 - (0.25 + 0.27 * len(lineas) + 0.08) / alto_in, f"{len(datos)} fila(s)  |  OpinionesClientesDB, ejecutado con sqlcmd",
             fontsize=9, color="#555555", va="top", ha="left")
    alto_tabla = 0.3 * (len(datos) + 1) / alto_in
    ax = fig.add_axes([0.02, 0.15 / alto_in, 0.96, alto_tabla])
    ax.axis("off")
    total = sum(anchos)
    t = ax.table(cellText=datos if datos else [["(sin filas)"] + [""] * (len(enc) - 1)], colLabels=enc,
                 colWidths=[a / total for a in anchos], loc="upper left", cellLoc="left", bbox=[0, 0, 1, 1])
    t.auto_set_font_size(False)
    t.set_fontsize(9)
    for (r, c), celda in t.get_celld().items():
        celda.set_edgecolor("#999999")
        celda.PAD = 0.04
        if r == 0:
            celda.set_facecolor("#D9D9D9")
            celda.set_text_props(fontweight="bold")
        elif r % 2 == 0:
            celda.set_facecolor("#F5F5F5")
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
