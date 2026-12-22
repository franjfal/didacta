"""Los archivos de un tema: lo que se guarda con él y no se compila.

Lo que se fija: que el archivo esté una vez y los temas lo nombren, que
escribir `themes.yaml` no se lleve por delante lo que hay a mano en él, y que
ninguna ruta pueda salir de `files/`.
"""

from __future__ import annotations

import contextlib
import io
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

from test_themes import Repository, load_cli  # noqa: E402

from didacta import files as files_mod  # noqa: E402
from didacta import index as index_mod  # noqa: E402
from didacta import repo as repo_mod  # noqa: E402

THEMES = "courses/am-i/2026-2027/themes.yaml"

HAND_WRITTEN = """# Por qué hay dos temas y no tres.
themes:
  - id: tema-1
    title:
      es: "Tema 1: la recta"
      # TODO: va

  # Este se da en enero.
  - id: tema-2
    title:
      es: Tema 2
"""


class FilesCase(Repository):
    def setUp(self):
        super().setUp()
        self.year([("a", ["tema-1"])], themes=[("tema-1", "x")])
        self.write(THEMES, HAND_WRITTEN)
        self.cli = load_cli()
        self.outside = self.write("../%s-src/Los 17 grupós.PDF"
                                  % os.path.basename(self.root), "uno")
        import shutil
        self.addCleanup(shutil.rmtree, os.path.dirname(self.outside), True)

    def run_cli(self, *arguments):
        self.out = io.StringIO()
        with contextlib.redirect_stdout(self.out), \
                contextlib.redirect_stderr(self.out):
            return self.cli.main(["--root", self.root, *arguments])

    def add(self, *extra, theme="tema-1", source=None):
        return self.run_cli("files", "add", "am-i", "2026-2027",
                            source or self.outside, "--theme", theme, *extra)

    def themes(self):
        courses, errors = repo_mod.scan_courses(self.root, self.settings)
        self.assertEqual(errors, [])
        return {t.id: t for t in courses["am-i"].years["2026-2027"].themes}

    def text(self):
        with open(os.path.join(self.root, THEMES), encoding="utf-8") as handle:
            return handle.read()


class AddingTests(FilesCase):
    def test_it_is_copied_and_named(self):
        self.assertEqual(self.add("--source", 'Quien "sea": yo # mismo'), 0)
        each = self.themes()["tema-1"].files[0]
        self.assertEqual(each.path, "files/am-i/tema-1/los-17-grupos.pdf")
        self.assertEqual(each.title, "Los 17 grupós")
        self.assertEqual(each.source, 'Quien "sea": yo # mismo')
        self.assertTrue(os.path.isfile(os.path.join(self.root, each.path)))
        self.assertEqual(self.themes()["tema-2"].files, [])

    def test_the_rest_of_the_file_survives(self):
        self.add()
        self.add(theme="tema-2")
        body = self.text()
        for line in HAND_WRITTEN.splitlines():
            self.assertIn(line, body)
        self.assertEqual(self.themes()["tema-1"].title("es"), "Tema 1: la recta")

    def test_removing_the_last_one_leaves_it_as_it_was(self):
        self.add()
        path = self.themes()["tema-1"].files[0].path
        self.assertEqual(self.run_cli("files", "remove", "am-i", "2026-2027",
                                      path, "--theme", "tema-1"), 0)
        self.assertEqual(self.text(), HAND_WRITTEN)
        self.assertFalse(os.path.exists(os.path.join(self.root, path)))

    def test_the_same_file_twice_is_one(self):
        self.add("--into", "geometria")
        self.add("--into", "geometria", theme="tema-2")
        self.assertEqual(files_mod.on_disk(self.root),
                         ["files/geometria/los-17-grupos.pdf"])

    def test_another_file_with_the_same_name_does_not_replace_it(self):
        self.add()
        other = self.write("../%s-src/otro/Los 17 grupós.pdf"
                           % os.path.basename(self.root), "dos")
        self.add(source=other)
        self.assertEqual(
            [f.path for f in self.themes()["tema-1"].files],
            ["files/am-i/tema-1/los-17-grupos.pdf",
             "files/am-i/tema-1/los-17-grupos-2.pdf"])

    def test_one_that_another_theme_uses_is_not_deleted(self):
        self.add("--into", "g")
        self.add("--into", "g", theme="tema-2")
        path = "files/g/los-17-grupos.pdf"
        self.run_cli("files", "remove", "am-i", "2026-2027", path,
                     "--theme", "tema-1")
        self.assertTrue(os.path.isfile(os.path.join(self.root, path)))
        self.assertEqual(self.themes()["tema-1"].files, [])

    def test_editing_changes_only_what_is_said(self):
        self.add("--source", "Alguien")
        path = self.themes()["tema-1"].files[0].path
        self.assertEqual(self.run_cli(
            "files", "edit", "am-i", "2026-2027", path,
            "--theme", "tema-1", "--title", "Otro"), 0)
        each = self.themes()["tema-1"].files[0]
        self.assertEqual((each.title, each.source), ("Otro", "Alguien"))

    def test_what_cannot_be_done_is_said(self):
        self.assertEqual(self.add(theme="tema-9"), 1)
        self.assertIn("tema-9", self.out.getvalue())
        self.assertEqual(self.add(source=self.outside + "x"), 1)
        self.assertEqual(self.add("--into", "../fuera"), 1)
        self.assertEqual(self.text(), HAND_WRITTEN)


class PathTests(unittest.TestCase):
    def test_only_inside_files(self):
        for bad in ("", "files", "/etc/passwd", "content/a.pdf", "C:\\x",
                    "files/../../x", "files//x", "files/./x"):
            with self.assertRaises(files_mod.FilesError, msg=bad):
                files_mod.check_path(bad)
        self.assertEqual(files_mod.check_path("files/a.pdf"), "files/a.pdf")


class TellingTests(FilesCase):
    def test_the_index_carries_them_with_their_size(self):
        self.add()
        built = index_mod.build(self.root, self.settings)
        year = built["courses.json"]["courses"][0]["years"]["2026-2027"]
        self.assertEqual(year["themes"][0]["files"][0]["bytes"], 3)
        self.assertNotIn("files", year["themes"][1])

    def test_check_tells_a_missing_one_and_a_loose_one(self):
        self.add()
        path = self.themes()["tema-1"].files[0].path
        os.remove(os.path.join(self.root, path))
        self.write("files/suelto.pdf", "x")
        courses, _ = repo_mod.scan_courses(self.root, self.settings)
        errors, warnings = files_mod.problems(self.root, courses)
        self.assertEqual((len(errors), len(warnings)), (1, 1))
        self.assertIn(path, errors[0])
        self.assertIn("files/suelto.pdf", warnings[0])

    def test_copying_the_year_copies_the_references_and_not_the_files(self):
        self.add()
        self.assertEqual(self.run_cli("new", "year", "am-i", "2027-2028"), 0)
        courses, errors = repo_mod.scan_courses(self.root, self.settings)
        self.assertEqual(errors, [])
        themes = courses["am-i"].years["2027-2028"].themes
        self.assertEqual(len(themes[0].files), 1)
        self.assertEqual(len(files_mod.on_disk(self.root)), 1)

    def test_copying_a_document_takes_the_files_of_its_theme(self):
        self.add()
        self.run_cli("new", "year", "am-i", "2027-2028", "--empty")
        code = self.run_cli("copy", "--from", "am-i@2026-2027", "--to",
                            "am-i@2027-2028", "a")
        self.assertEqual(code, 0, self.out.getvalue())
        courses, _ = repo_mod.scan_courses(self.root, self.settings)
        themes = courses["am-i"].years["2027-2028"].themes
        self.assertEqual([len(t.files) for t in themes], [1])


class FolderTests(FilesCase):
    def files(self, theme="tema-1"):
        return self.themes()[theme].files

    def test_se_guarda_en_una_carpeta_del_tema_y_se_lee_de_vuelta(self):
        self.assertEqual(self.add("--folder", " Láminas  de color "), 0)
        each, = self.files()
        self.assertEqual(each.folder, "Láminas de color")
        self.assertEqual(each.path,
                         "files/am-i/tema-1/laminas-de-color/los-17-grupos.pdf")
        self.assertEqual(each.as_dict()["folder"], "Láminas de color")

    def test_sin_carpeta_el_indice_no_la_nombra(self):
        self.add()
        self.assertNotIn("folder", self.files()[0].as_dict())

    def test_cada_tema_lo_pone_en_la_suya_y_el_archivo_esta_una_vez(self):
        self.add("--into", "g", "--folder", "A")
        self.add("--into", "g", "--folder", "B", theme="tema-2")
        one, two = self.files()[0], self.files("tema-2")[0]
        self.assertEqual(one.path, two.path)
        self.assertEqual((one.folder, two.folder), ("A", "B"))

    def test_mover_y_sacar_no_tocan_lo_demas(self):
        self.add("--title", "Título", "--source", "Alguien")
        path = self.files()[0].path
        edit = ("files", "edit", "am-i", "2026-2027", path, "--theme", "tema-1")
        self.assertEqual(self.run_cli(*edit, "--folder", "A"), 0)
        self.assertEqual(self.run_cli(*edit, "--title", "Otro"), 0)
        each, = self.files()
        self.assertEqual((each.title, each.source, each.folder),
                         ("Otro", "Alguien", "A"))
        self.run_cli(*edit, "--folder", "")
        self.assertEqual(self.files()[0].folder, "")

    def test_renombrar_y_deshacer_una_carpeta(self):
        self.add("--folder", "A")
        rename = ("files", "rename-folder", "am-i", "2026-2027",
                  "--theme", "tema-1", "--")
        self.assertEqual(self.run_cli(*rename, "A", "B"), 0)
        self.assertEqual(self.files()[0].folder, "B")
        self.assertEqual(self.run_cli(*rename, "A", "C"), 1)
        self.assertEqual(self.run_cli(*rename, "B", ""), 0)
        self.assertEqual(self.files()[0].folder, "")


if __name__ == "__main__":
    unittest.main()
