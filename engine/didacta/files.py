"""Los archivos de un tema: lo que se guarda con él y no se compila.

Un tema no lleva solo lo que se escribe para él. Lleva también el artículo que
se reparte, la plantilla que se recorta, el vídeo que se proyecta y la
aplicación que se enseña: material que hizo otra persona, o que no tiene un
`.tex` detrás. Hasta ahora eso vivía fuera de Didacta, en una carpeta del
disco, y organizar el curso eran dos sitios.

La forma que tiene, y por qué:

* **El archivo está una vez**, bajo `files/`, con su nombre.
* **El tema lo nombra** desde `themes.yaml`, con su título y su procedencia::

      - id: tema-1
        title:
          es: Teselados
        files:
          - path: files/geometria/teselados/grupos-del-plano.pdf
            title: Los 17 grupos del plano
            source: Autor o dirección de donde salió
            folder: Artículos

Es la misma regla que tienen las lecciones: un curso referencia, no contiene.
Duplicar el año copia `themes.yaml` y por tanto las referencias, y los sesenta
megas de vídeos siguen estando una sola vez.

Y es aparte de `content/` a propósito. Una unidad es material propio, que se
edita, se traduce y se compila; un archivo se guarda tal cual. `source` existe
para que esa diferencia no se pierda: dice de quién es lo que no es nuestro.

`folder` es la carpeta **del tema** en que se enseña, y no la del disco. Son
dos cosas porque el archivo está una vez y lo pueden nombrar varios temas, cada
uno ordenado a su manera. Un solo nivel: con dos, encontrar una plantilla son
tres clics.
"""

from __future__ import annotations

import filecmp
import os
import re
import shutil
import unicodedata

#: La carpeta de los archivos, en la raíz del repositorio.
FILES = "files"

#: GitHub rechaza el push entero si lleva un fichero de más de 100 MiB, y lo
#: hace cuando el commit ya está hecho: sacarlo entonces es reescribir el
#: historial. Mejor no dejarlo entrar.
MAX_BYTES = 100 * 1024 * 1024
#: A partir de aquí GitHub avisa en cada push.
LARGE_BYTES = 50 * 1024 * 1024


class FilesError(Exception):
    """Un archivo que no se puede guardar, o mal declarado."""


class ThemeFile:
    """Un archivo nombrado por un tema."""

    __slots__ = ("path", "title", "source", "folder")

    def __init__(self, path, title=None, source=None, folder=None):
        self.path = path
        self.title = title or ""
        self.source = source or ""
        #: En qué carpeta del tema se enseña. Vacía, suelto.
        self.folder = folder_name(folder)

    def as_dict(self, root=None):
        record = {"path": self.path, "title": self.title, "source": self.source}
        if self.folder:
            record["folder"] = self.folder
        if root is not None:
            # `null` es «no está», que la interfaz enseña en su sitio en lugar
            # de saltárselo.
            absolute = os.path.join(root, *self.path.split("/"))
            record["bytes"] = (os.path.getsize(absolute)
                               if os.path.isfile(absolute) else None)
        return record


def folder_name(name):
    """El nombre de una carpeta, en una línea y sin espacios de más: con ellos
    «Láminas » y «Láminas» serían dos."""
    return " ".join(str(name or "").split())


def check_path(path):
    """La ruta, si es de las que un tema puede nombrar.

    Solo dentro de `files/`. `themes.yaml` viaja con el repositorio y lo que
    diga lo abre la aplicación con un clic: una ruta que saliera de ahí sería
    abrir cualquier fichero del ordenador.
    """
    text = str(path or "").strip()
    parts = text.split("/")
    if (len(parts) < 2 or parts[0] != FILES or "\\" in text or ":" in text
            or any(part in ("", ".", "..") for part in parts)):
        raise FilesError(
            "`%s` no es una ruta de archivo: tiene que estar dentro de `%s/`"
            % (text, FILES))
    return text


def parse(declared, where):
    """Los archivos de la entrada `files:` de un tema."""
    if declared is None:
        return []
    if not isinstance(declared, list):
        raise FilesError("%s: `files` should be a list" % where)
    found, seen = [], set()
    for item in declared:
        if isinstance(item, str):
            item = {"path": item}
        if not isinstance(item, dict):
            raise FilesError("%s: each file should be a mapping" % where)
        try:
            path = check_path(item.get("path"))
        except FilesError as exc:
            raise FilesError("%s: %s" % (where, exc))
        if path in seen:
            continue
        seen.add(path)
        found.append(ThemeFile(
            path,
            title=str(item["title"]) if item.get("title") else "",
            source=str(item["source"]) if item.get("source") else "",
            folder=item.get("folder"),
        ))
    return found


def _quoted(text):
    """Un valor de una línea que se lee de vuelta igual, lleve lo que lleve."""
    flat = " ".join(str(text).split())
    return '"%s"' % flat.replace("\\", "\\\\").replace('"', '\\"')


def lines_for(files, indent="    "):
    """La entrada `files:` de un tema, en líneas."""
    if not files:
        return []
    out = [indent + "files:"]
    for each in files:
        out.append("%s  - path: %s" % (indent, _quoted(each.path)))
        if each.title:
            out.append("%s    title: %s" % (indent, _quoted(each.title)))
        if each.source:
            out.append("%s    source: %s" % (indent, _quoted(each.source)))
        if each.folder:
            out.append("%s    folder: %s" % (indent, _quoted(each.folder)))
    return out


def safe_name(name):
    """Un nombre de fichero que vale en los tres sistemas y en una URL.

    Sin acentos porque macOS y Linux no los guardan igual, y el mismo fichero
    saldría dos veces en git.
    """
    stem, extension = os.path.splitext(os.path.basename(name))
    text = unicodedata.normalize("NFKD", stem)
    text = "".join(c for c in text if not unicodedata.combining(c))
    text = re.sub(r"[^A-Za-z0-9]+", "-", text).strip("-").lower()
    extension = re.sub(r"[^A-Za-z0-9.]", "", extension).lower()
    return (text or "archivo") + extension


def store(root, source, folder):
    """Copia [source] dentro de `files/<folder>` y devuelve su ruta.

    Si ya está ahí con el mismo contenido, se usa el que hay. Con el mismo
    nombre y otro contenido, el nuevo lleva un número: pisarlo cambiaría lo
    que enseña otro tema.
    """
    if not os.path.isfile(source):
        raise FilesError("no existe el archivo %s" % source)
    size = os.path.getsize(source)
    if size > MAX_BYTES:
        raise FilesError(
            "%s ocupa %d MB y GitHub no admite archivos de más de %d MB"
            % (os.path.basename(source), size // (1024 * 1024),
               MAX_BYTES // (1024 * 1024)))
    folder = "/".join(part for part in folder.replace("\\", "/").split("/")
                      if part)
    if folder == FILES or folder.startswith(FILES + "/"):
        folder = folder[len(FILES):].strip("/")
    name = safe_name(source)
    stem, extension = os.path.splitext(name)
    number = 1
    while True:
        candidate = name if number == 1 else "%s-%d%s" % (stem, number, extension)
        path = check_path("/".join(p for p in (FILES, folder, candidate) if p))
        target = os.path.join(root, *path.split("/"))
        if not os.path.exists(target):
            os.makedirs(os.path.dirname(target), exist_ok=True)
            shutil.copyfile(source, target)
            return path
        if os.path.isfile(target) and filecmp.cmp(source, target, shallow=False):
            return path
        number += 1


# -- escribir `themes.yaml` ------------------------------------------------

_ITEM = re.compile(r"^(\s*)-\s+id:\s*(.*?)\s*(?:\s#.*)?$")


def _indent(line):
    return len(line) - len(line.lstrip())


def _blank(line):
    return not line.strip() or line.lstrip().startswith("#")


def write(path, theme_id, files):
    """Pone [files] como los archivos de un tema, sin tocar el resto.

    Por líneas y no volcando el YAML: `themes.yaml` está escrito a mano y sus
    comentarios --los `# TODO: va` incluidos-- son datos.
    """
    with open(path, encoding="utf-8") as handle:
        lines = handle.read().split("\n")

    start = indent = None
    for number, line in enumerate(lines):
        match = _ITEM.match(line)
        if match and match.group(2).strip("\"'") == theme_id:
            start, indent = number, len(match.group(1))
            break
    if start is None:
        raise FilesError("%s no declara el tema `%s`" % (path, theme_id))

    end = start + 1
    last = start
    while end < len(lines) and (_blank(lines[end]) or _indent(lines[end]) > indent):
        # Los comentarios sangrados son del tema; los del margen, de lo que
        # venga detrás.
        if lines[end].strip() and _indent(lines[end]) > indent:
            last = end
        end += 1

    field = indent + 2
    old = next((n for n in range(start + 1, last + 1)
                if not _blank(lines[n]) and _indent(lines[n]) == field
                and lines[n].strip().startswith("files:")), None)
    block = lines_for(files, " " * field)
    if old is None:
        lines[last + 1:last + 1] = block
    else:
        stop = old + 1
        # Una lista puede ir a la altura de su clave: es YAML válido.
        while stop <= last and (_blank(lines[stop]) or _indent(lines[stop]) > field
                                or lines[stop][field:].startswith("- ")):
            stop += 1
        lines[old:stop] = block

    with open(path, "w", encoding="utf-8") as handle:
        handle.write("\n".join(lines))


def referenced(courses):
    """Qué temas nombran cada archivo: ``{ruta: [curso@año/tema]}``."""
    found = {}
    for course in courses.values():
        for entry in course.years.values():
            for theme in entry.themes:
                for each in theme.files:
                    found.setdefault(each.path, []).append(
                        "%s/%s" % (entry.id, theme.id))
    return found


def on_disk(root):
    """Todo lo que hay bajo `files/`, por ruta."""
    base = os.path.join(root, FILES)
    found = []
    for directory, folders, names in os.walk(base):
        folders[:] = sorted(f for f in folders if not f.startswith("."))
        for name in sorted(names):
            if name.startswith(".") or name.lower() == "readme.md":
                continue
            relative = os.path.relpath(os.path.join(directory, name), root)
            found.append(relative.replace(os.sep, "/"))
    return found


def problems(root, courses):
    """Lo que no cuadra: ``(errores, avisos)``."""
    errors, warnings = [], []
    used = referenced(courses)
    present = set(on_disk(root))
    for path, places in sorted(used.items()):
        absolute = os.path.join(root, *path.split("/"))
        if not os.path.isfile(absolute):
            errors.append("%s: nombra el archivo `%s`, que no existe"
                          % (", ".join(places), path))
    for path in sorted(present):
        size = os.path.getsize(os.path.join(root, *path.split("/")))
        if size > MAX_BYTES:
            errors.append("%s: más de 100 MB, GitHub lo rechazará" % path)
        elif size > LARGE_BYTES:
            warnings.append("%s: más de 50 MB; GitHub avisa en cada envío" % path)
        if path not in used:
            warnings.append("%s: ningún tema nombra este archivo" % path)
    return errors, warnings
