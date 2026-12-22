/// One academic year: the documents it is made of.
///
/// This is the composition view. What matters here is that a year holds no
/// content -- every line is a reference into `content/` or `problems/` -- so
/// the screen's job is to make the *selection and order* legible, and to say
/// when a reference points at nothing.
///
/// A broken reference is shown in place rather than skipped. A composition
/// that silently omits a missing unit looks complete and compiles short, which
/// is the failure that is hardest to notice.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../data/compiler.dart';
import '../data/content_gateway.dart';
import '../data/course_admin.dart';
import '../data/diagnostics.dart';
import '../model/catalogue.dart';
import '../model/composition_file.dart';
import '../model/document_master.dart';
import '../model/line_diff.dart';
import '../router.dart';
import '../state/session.dart';
import 'command_palette.dart';
import 'shortcuts.dart';
import 'build_console.dart';
import 'commit_dialog.dart';
import 'save_review.dart';
import 'course_admin_ui.dart';
import 'document_links.dart';
import 'freezes.dart';
import 'problem.dart';
import 'reuse.dart';
import 'new_document.dart';
import 'pdf_dialog.dart';
import 'problem_set.dart';
import 'save_shortcut.dart';
import 'shell.dart';
import 'sync_bar.dart';
import 'build_button.dart';
import 'document_properties.dart';
import 'export_actions.dart';
import 'heading_title.dart';
import 'theme.dart';
import 'theme_files.dart';
import 'tour.dart';
import '../l10n/tr.dart';

class YearPage extends StatelessWidget {
  const YearPage({super.key, required this.courseId, required this.year});

  final String courseId;
  final String year;

  @override
  Widget build(BuildContext context) {
    final session = watchSession(context);
    final course = session.courseById(courseId);
    final entry = course?.years[year];

    if (course == null || entry == null) {
      return _NotHere(
        what: '$courseId · $year',
        hint: tr(
          'No está en el catálogo. Puede que el año no exista todavía, o '
          'que el catálogo esté desactualizado (`didacta index`).',
        ),
      );
    }

    final references = entry.documents.fold<int>(
      0,
      (sum, document) => sum + document.unitRefs.length,
    );
    final broken = session.catalogue.brokenReferencesIn(entry);
    final crossing = [
      for (final use in session.catalogue.crossRepoUses)
        if (use.course == courseId && use.year == year) use,
    ];

    return Column(
      children: [
        PageHeader(
          title: '${course.title(session.language)} · $year',
          subtitle: [
            entry.documents.length == 1
                ? tr('1 documento')
                : tr('{0} documentos', [entry.documents.length]),
            references == 1
                ? tr('1 referencia')
                : tr('{0} referencias', [references]),
            if (entry.group != null) entry.group!,
            tr('idioma {0}', [entry.language]),
          ].join(' · '),
          breadcrumbs: [(tr('Asignaturas'), Routes.courses())],
          // En «…» y no una papelera suelta en la cabecera: quitar un curso
          // entero es lo que menos se hace, y era lo único que había arriba,
          // a la vista, al lado del título. Con lo que sí se hace mirando el
          // curso: congelarlo.
          actions: [
            if (session.admin() != null)
              MenuAnchor(
                builder: (context, controller, child) => IconButton(
                  key: const Key('year-page-menu'),
                  tooltip: tr('Más de este curso académico'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.more_horiz, size: 18),
                  onPressed: () => controller.isOpen
                      ? controller.close()
                      : controller.open(),
                ),
                menuChildren: [
                  MenuItemButton(
                    key: const Key('year-page-freeze'),
                    leadingIcon: const Icon(Icons.ac_unit, size: 15),
                    onPressed: () =>
                        createFreeze(context, session, course, year),
                    child: Text(tr('Crear versión congelada…')),
                  ),
                  MenuItemButton(
                    key: const Key('year-page-freezes'),
                    leadingIcon: const Icon(Icons.history_toggle_off, size: 15),
                    onPressed: () =>
                        showFreezes(context, session, course, year),
                    child: Text(tr('Ver versiones congeladas…')),
                  ),
                  const Divider(height: 1),
                  MenuItemButton(
                    key: const Key('remove-year'),
                    leadingIcon: Icon(
                      Icons.delete_outline,
                      size: 15,
                      color: context.palette.teacher,
                    ),
                    onPressed: () => _removeYear(context, session, course),
                    child: Text(
                      tr('Quitar este curso académico…'),
                      style: TextStyle(color: context.palette.teacher),
                    ),
                  ),
                ],
              ),
          ],
        ),
        if (broken > 0)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Note(
              broken == 1
                  ? tr(
                      'Una referencia de esta composición no apunta a ninguna '
                      'unidad del catálogo. Se muestra en su sitio, no se '
                      'omite: una composición que se salta lo que falta parece '
                      'completa y compila corta.',
                    )
                  : tr(
                      '{0} referencias de esta composición no apuntan a '
                      'ninguna unidad del catálogo. Se muestran en su sitio, no '
                      'se omiten: una composición que se salta lo que falta '
                      'parece completa y compila corta.',
                      [broken],
                    ),
              tone: context.palette.teacher,
            ),
          ),
        // Lo que compila aquí y no compilaría en la máquina de al lado.
        if (crossing.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Note(
              crossing.length == 1
                  ? tr(
                      'Una referencia de este curso llama a una lección de otro '
                      'repositorio. Compila aquí, donde están los dos '
                      'abiertos, y no compila para quien solo tenga uno.\n\n'
                      '{0}',
                      [crossing.single],
                    )
                  : tr(
                      '{0} referencias de este curso llaman a lecciones de '
                      'otro repositorio. Compilan aquí, donde están los dos '
                      'abiertos, y no compilan para quien solo tenga uno.\n\n'
                      '{1}'
                      '{2}',
                      [
                        crossing.length,
                        crossing.take(3).join('\n'),
                        crossing.length > 3 ? '\n…' : '',
                      ],
                    ),
              tone: context.palette.teacher,
            ),
          ),
        Expanded(
          child: _Documents(
            // Con clave: cambiar de año tiene que recargar el fichero, y sin
            // esto el estado del anterior se quedaría pegado. Lo mismo al
            // abrir o cerrar una versión congelada: su `year.yaml` y lo que
            // hay compilado son los de su árbol, no los de hoy.
            key: ValueKey(
              '${course.id}/$year/${session.frozen?.freeze.id ?? ''}',
            ),
            course: course,
            year: year,
            entry: entry,
            session: session,
          ),
        ),
      ],
    );
  }

  /// Quita este curso académico, y vuelve a la asignatura.
  ///
  /// Vuelve porque la pantalla en la que estás deja de existir: quedarse
  /// enseñando un curso borrado es peor que navegar.
  Future<void> _removeYear(
    BuildContext context,
    Session session,
    Course course,
  ) async {
    // De todos los repositorios donde está este año, no solo del primero:
    // en una asignatura repartida, la mitad que quedaba seguía enseñando el
    // curso como si no se hubiera quitado.
    final repos = <String?>[...?course.years[year]?.presentIn];
    if (repos.isEmpty) repos.add(null);
    final admins = [for (final repo in repos) session.admin(repo: repo)];
    if (admins.any((admin) => admin == null)) return;

    final onlyOne = course.years.length == 1;
    final confirmed = await confirmRemoval(
      context,
      title: tr('¿Quitar el curso {0} de «{1}»?', [
        year,
        course.title(session.language),
      ]),
      freezes: course.years[year]?.freezes.length ?? 0,
      preview: () async => RemovalPreview.across([
        for (final admin in admins)
          await admin!.previewRemoveYear(course.id, year),
      ]),
      warning: onlyOne
          ? tr(
              'Es el único curso de la asignatura, así que se queda sin '
              'ninguno. Las unidades no se tocan: lo que se pierde es la '
              'selección y el orden de este curso.',
            )
          : tr(
              'Las unidades no se tocan, y los demás cursos de la asignatura '
              'tampoco. Lo que se pierde es la selección y el orden de '
              'este.',
            ),
    );
    if (!confirmed || !context.mounted) return;

    // El HEAD de antes, al que vuelve «Deshacer». Con el contexto raíz: al
    // terminar se sale de esta página, y el aviso vive más que ella.
    final heads = <String?, String>{};
    final root = Navigator.of(context, rootNavigator: true).context;
    final done = await runAdminIn(
      context,
      session,
      repos,
      (admin, repo) async {
        heads[repo] = await admin.clone.head();
        await admin.removeYear(course.id, year);
      },
      done: tr('Curso {0} quitado. Queda en el historial.', [year]),
      onUndo: () => undoAdminIn(
        root,
        session,
        heads,
        paths: ['courses/${course.id}/$year'],
        message: tr('Deshacer: quitar el curso {0} de {1}', [year, course.id]),
        done: tr('El curso {0} ha vuelto.', [year]),
      ),
    );
    if (!done || !context.mounted) return;
    await session.reloadCatalogue();
    if (context.mounted) context.go(Routes.courses());
  }
}

/// Los grupos de contenido de un año: su orden, y los que hay.
///
/// La misma idea que el editor de composición pero un nivel más arriba. Un
/// año es una lista de documentos --temas, hojas de problemas, seminarios--
/// y reordenarlos es una edición tan normal como reordenar las unidades de
/// dentro: el tema 3 pasa a darse antes que el 2, y el fichero tiene que
/// decirlo.
///
/// Mueve **bloques enteros de `year.yaml`**, comentarios incluidos, y guarda
/// como un commit con su diff delante, igual que todo lo demás.
class _Documents extends StatefulWidget {
  const _Documents({
    super.key,
    required this.course,
    required this.year,
    required this.entry,
    required this.session,
  });

  final Course course;
  final String year;
  final CourseYear entry;
  final Session session;

  /// El repositorio cuyo `year.yaml` se edita.
  ///
  /// Con varios abiertos, un año puede tener temas de más de uno: cada uno
  /// tiene su `year.yaml` y el orden vive dentro de cada fichero, así que
  /// reordenar cruzando repositorios no es una operación que exista. Se edita
  /// el del primero que aporte algo, y los demás se ven con su color.
  String get repo => entry.documents.isEmpty ? '' : entry.documents.first.repo;

  String get path => 'courses/${course.id}/$year/year.yaml';

  @override
  State<_Documents> createState() => _DocumentsState();
}

class _DocumentsState extends State<_Documents> {
  /// Un `year.yaml` por repositorio que aporte algo al año.
  ///
  /// Todos a la vez y no uno elegido, que es lo que había: con uno, la
  /// pantalla enseñaba media asignatura y cambiar de repositorio parecía
  /// navegar a otro sitio. Son dos fuentes de **una** composición, así que se
  /// leen las dos y se escribe en la que toque según el documento que se
  /// mueva. El orden vive dentro de cada fichero, así que es lo único que no
  /// cruza: arrastrar ordena entre los del mismo repositorio.
  final Map<String, ContentFile> _files = {};
  final Map<String, String> _text = {};
  final Map<String, String> _loaded = {};

  /// El orden en pantalla, por repositorio. Sale del fichero y no del
  /// catálogo: el catálogo se genera aparte y puede ir por detrás de lo que
  /// se acaba de guardar.
  final Map<String, List<String>> _order = {};

  bool _loading = true;
  bool _saving = false;
  Object? _error;

  /// El bloque que se está mirando, o null para todos.
  ///
  /// De la pantalla y no del sitio de trabajo: es una forma de mirar un rato
  /// --«enséñame solo las hojas de problemas»--, no una preferencia. Volver
  /// al curso lo enseña entero, que es lo que nadie se puede dejar puesto sin
  /// darse cuenta.
  String? _block;

  /// Los repositorios que aportan algo a este año, en el orden del espacio de
  /// trabajo: es el que da el mismo resultado en todas las pantallas.
  ///
  /// Los que el espacio de trabajo no conoce van detrás en lugar de caerse.
  /// Quien manda en qué hay que enseñar es el catálogo, y un documento cuyo
  /// repositorio no se reconozca sigue siendo un documento: desaparecer de la
  /// pantalla es la única respuesta que no vale.
  List<String> get _repos {
    // `widget.entry` ya viene filtrado, así que un repositorio apagado no
    // aporta nada y su `year.yaml` no se abre. Eso es lo que hace que apagar
    // sea apagar: leerlo igual dejaba sus documentos en la lista del fichero
    // y fuera del catálogo, que es exactamente la forma que tiene un
    // documento recién creado -- y salían en gris, como si estuvieran a
    // medias.
    final aporta = widget.entry.repos;
    final ordered = [
      for (final repo in widget.session.workspace.repos)
        if (aporta.contains(repo.id)) repo.id,
    ];
    return [
      ...ordered,
      for (final repo in aporta)
        if (!ordered.contains(repo)) repo,
    ];
  }

  Iterable<String> get _dirtyRepos => [
    for (final repo in _text.keys)
      if (_text[repo] != _loaded[repo]) repo,
  ];

  bool get _dirty => _dirtyRepos.isNotEmpty;

  String _pathIn(String repo) =>
      'courses/${widget.course.id}/${widget.year}/year.yaml';

  @override
  void initState() {
    super.initState();
    scheduleMicrotask(_load);
    scheduleMicrotask(_loadOutputs);
  }

  @override
  void didUpdateWidget(_Documents old) {
    super.didUpdateWidget(old);
    // Apagar un repositorio cambia qué composiciones hay abiertas. Se quitan
    // las que sobran y se traen las que falten, en vez de recargarlo todo:
    // recargar se llevaría por delante lo que estuviera sin guardar en las
    // demás, y filtrar no es motivo para perder una edición.
    final want = _repos.toSet();
    final have = _files.keys.toSet();
    if (want.length == have.length && want.containsAll(have)) return;
    setState(() {
      for (final gone in have.difference(want)) {
        _files.remove(gone);
        _text.remove(gone);
        _loaded.remove(gone);
        _order.remove(gone);
      }
    });
    final missing = want.difference(have);
    if (missing.isNotEmpty) scheduleMicrotask(() => _loadInto(missing));
  }

  /// Trae las composiciones de [repos] sin tocar las que ya están abiertas.
  Future<void> _loadInto(Set<String> repos) async {
    for (final repo in repos) {
      try {
        final file = await widget.session.gatewayFor(repo).read(_pathIn(repo));
        if (!mounted) return;
        setState(() {
          _files[repo] = file;
          _text[repo] = file.text;
          _loaded[repo] = file.text;
          _order[repo] = CompositionFile(file.text).documentIds();
        });
      } catch (caught, trace) {
        Diagnostics.instance.note('year_page._loadInto', caught, trace);
        // Uno que no se deja leer no puede con los demás.
      }
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final files = <String, ContentFile>{};
    Object? failure;
    for (final repo in _repos) {
      try {
        files[repo] = await widget.session.gatewayFor(repo).read(_pathIn(repo));
      } catch (thrown) {
        // Uno que no se deja leer no puede llevarse por delante a los demás:
        // es la misma regla que abrir repositorios.
        failure ??= thrown;
      }
    }
    if (!mounted) return;
    setState(() {
      _files
        ..clear()
        ..addAll(files);
      _text
        ..clear()
        ..addAll({for (final e in files.entries) e.key: e.value.text});
      _loaded
        ..clear()
        ..addAll({for (final e in files.entries) e.key: e.value.text});
      _order
        ..clear()
        ..addAll({
          for (final e in files.entries)
            e.key: CompositionFile(e.value.text).documentIds(),
        });
      _error = files.isEmpty ? failure : null;
      _loading = false;
    });
  }

  /// Aplica un cambio al fichero de un repositorio, o dice por qué no.
  /// Aplica un cambio al `year.yaml` de [repo], sin guardar. Falso si el
  /// fichero no lo admite, y entonces ya se ha dicho por qué.
  bool _edit(
    String repo,
    void Function(CompositionFile file) change, {
    String? failure,
  }) {
    final composition = CompositionFile(_text[repo] ?? '');
    try {
      change(composition);
    } on CompositionException catch (thrown) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${failure ?? tr('No se ha tocado el fichero')}: ${thrown.message}',
          ),
          backgroundColor: context.palette.teacher,
          duration: const Duration(seconds: 7),
        ),
      );
      return false;
    }
    setState(() {
      _text[repo] = composition.text;
      _order[repo] = CompositionFile(composition.text).documentIds();
    });
    return true;
  }

  /// Reordena dentro de una tarjeta, sin tocar lo que hay fuera de ella.
  ///
  /// Un tema no tiene por qué ocupar posiciones seguidas en el `year.yaml`
  /// --sus documentos pueden estar repartidos, y uno puede pertenecer a dos
  /// temas--, así que no se mueve un elemento de la lista global: se toman
  /// **las posiciones que ocupan estos ids** y se rellenan con ellos en el
  /// orden nuevo. Lo de en medio se queda donde estaba.
  void _reorderWithin(String repo, List<String> ids, int from, int to) {
    if (from == to || ids.length < 2) return;
    final order = _order[repo];
    if (order == null) return;
    final moved = [...ids];
    moved.insert(to, moved.removeAt(from));

    final slots = [
      for (var index = 0; index < order.length; index += 1)
        if (ids.contains(order[index])) index,
    ];
    if (slots.length != moved.length) return;

    final next = [...order];
    for (var index = 0; index < slots.length; index += 1) {
      next[slots[index]] = moved[index];
    }
    _edit(repo, (file) => file.setDocumentOrder(next));
  }

  /// Los temas y lo que va en cada uno, listos para dibujar.
  ///
  /// El catálogo manda en qué hay y cómo se agrupa --junta los repositorios,
  /// que es de lo que trata esto-- y el fichero abierto manda el orden de lo
  /// suyo: es lo que hace que arrastrar se vea antes de guardar. Un documento
  /// que está en el fichero y todavía no en el índice --recién creado-- sale
  /// suelto hasta el próximo `didacta index`, porque quién lo agrupa lo dice
  /// el índice.
  /// Los bloques que aparecen en este curso, en el orden del catálogo.
  ///
  /// Los que **se usan**, no los declarados: un curso de solo teoría no
  /// necesita una pestaña de problemas vacía. Y de los documentos de este
  /// año, que es lo que se está mirando.
  List<CourseBlock> get _blocksHere {
    final catalogue = widget.session.catalogue;
    final present = <String>{};
    for (final document in widget.entry.documents) {
      present.addAll(catalogue.blocksOf(document));
    }
    return [
      for (final block in catalogue.blocksInUse)
        if (present.contains(block.id)) block,
    ];
  }

  /// Si un documento entra en el filtro puesto.
  ///
  /// Un documento pertenece a los bloques de las lecciones que compone: un
  /// tema con su teoría y sus ejercicios está en los dos, y sale con
  /// cualquiera de los dos filtros. Uno todavía sin lecciones no se esconde
  /// nunca: es el que se acaba de crear, y esconderlo sería esconder el
  /// trabajo a medias de quien está mirando.
  bool _passes(Document? document) {
    if (_block == null || document == null) return true;
    final blocks = widget.session.catalogue.blocksOf(document);
    return blocks.isEmpty || blocks.contains(_block);
  }

  List<_CardGroup> _groups(Map<String, Document> byId) {
    final groups = [
      for (final group in widget.entry.byTheme) _CardGroup.from(group, _repos),
    ];

    // Los recién creados: están en un fichero y todavía no en el índice. El
    // tema al que pertenecen lo dice **el fichero**, que acaba de escribirlo,
    // así que van a su tarjeta y no a un limbo al final de la pantalla --
    // crear un documento en el Tema 1 y verlo aparecer debajo de todo, sin
    // nombre, parecía que hubiera salido mal.
    for (final entry in _drafts.entries) {
      for (final draft in entry.value) {
        if (byId.containsKey(draft.id)) continue;
        final theme = draft.themes.isEmpty ? null : draft.themes.first;
        var target = groups
            .where((group) => group.theme?.id == theme)
            .firstOrNull;
        if (target == null && theme == null) {
          target = groups.where((group) => group.isLoose).firstOrNull;
        }
        if (target == null) {
          // Su tema no está declarado en ningún repositorio abierto: sale
          // suelto, como cualquier otro documento en ese caso.
          target = _CardGroup.pending(const {});
          groups.add(target);
        }
        target.pending.putIfAbsent(entry.key, () => []).add(draft.id);
      }
    }

    // El filtro de bloque, después de armarlos y antes de ordenarlos: así lo
    // que se esconde son documentos, y el orden de los que quedan sigue
    // siendo el del fichero.
    if (_block != null) {
      for (final group in groups) {
        // `byRepo` es constante y vacío en un grupo que solo lleva borradores
        // --los recién creados--, y un mapa constante no se deja tocar.
        if (group.byRepo.isEmpty) continue;
        for (final entry in group.byRepo.entries) {
          entry.value.removeWhere((id) => !_passes(byId[id]));
        }
        group.byRepo.removeWhere((_, ids) => ids.isEmpty);
      }
      // Un tema que se queda sin nada se va con ellos. Vacío es normal
      // --acaba de crearse-- pero vacío **por el filtro** es una tarjeta que
      // dice «Tema 3» encima de nada, y parece que el tema se haya perdido.
      groups.removeWhere((group) => group.length == 0);
    }

    // El orden en vivo de cada fichero, que es lo que hace que arrastrar se
    // vea antes de guardar.
    for (final group in groups) {
      for (final entry in group.byRepo.entries) {
        final order = _order[entry.key];
        if (order == null) continue;
        final rank = {for (var i = 0; i < order.length; i += 1) order[i]: i};
        entry.value.sort((a, b) => (rank[a] ?? 0).compareTo(rank[b] ?? 0));
      }
    }
    return groups;
  }

  /// Lo que hay compilado de cada documento de este curso.
  ///
  /// Se pregunta al motor una vez por curso, no documento por documento: es
  /// lo que decide si cada fila enseña el atajo de ver el PDF, y treinta
  /// procesos para dibujar una lista no es una opción.
  Map<String, List<ExistingOutput>> _outputs = const {};

  /// De todos los repositorios que aportan algo a este curso, no del primero.
  ///
  /// Cada uno compila en su propia carpeta de salida, así que preguntando solo
  /// al primero la mitad de los documentos de una asignatura partida salen sin
  /// icono de PDF aunque estén compilados. No se notaba mientras el visor
  /// enseñaba un idioma: se notó al enseñar los que hay.
  Future<void> _loadOutputs() async {
    final found = <String, List<ExistingOutput>>{};
    for (final repo in _repos) {
      final compiler = widget.session.compiler(repo: repo);
      if (compiler == null) continue;
      try {
        final mine = await compiler.documentOutputs(
          '${widget.course.id}@${widget.year}',
        );
        for (final entry in mine.entries) {
          (found[entry.key] ??= []).addAll(entry.value);
        }
      } catch (caught, trace) {
        Diagnostics.instance.note('year_page._loadOutputs', caught, trace);
        // No poder saberlo quita un atajo, no una pantalla. Y que un
        // repositorio no conteste no puede dejar sin atajos a los demás.
      }
    }
    if (!mounted) return;
    setState(() => _outputs = found);
  }

  /// Lo que cada fichero abierto dice de sus documentos.
  ///
  /// Se lee del texto en vivo y no del catálogo: es lo único que sabe de un
  /// documento en los segundos que van desde crearlo hasta guardarlo y
  /// reindexar.
  Map<String, List<DocumentDraft>> get _drafts => {
    for (final entry in _text.entries)
      entry.key: CompositionFile(entry.value).documentDrafts(),
  };

  /// Los temas plegados. Una decisión del sitio de trabajo, no de la pantalla:
  /// quien no da el Tema 3 este año lo pliega una vez, no cada mañana.
  Set<String> get _collapsed =>
      widget.session.collapsedThemes(widget.course.id, widget.year);

  bool _isCollapsed(_CardGroup group) =>
      group.theme != null && _collapsed.contains(group.theme!.id);

  void _toggleCollapsed(_CardGroup group) {
    final theme = group.theme;
    if (theme == null) return;
    unawaited(
      widget.session.setThemeCollapsed(
        course: widget.course.id,
        year: widget.year,
        theme: theme.id,
        collapsed: !_collapsed.contains(theme.id),
      ),
    );
  }

  /// Crea un documento, dentro de un tema o suelto.
  Future<void> _add({String? theme}) async {
    // Dónde se crea. Con varios repositorios hay que decirlo, porque el
    // documento vive entero en uno: se compila contra su raíz y referencia
    // unidades suyas. Con uno, no hay nada que preguntar.
    final repo = await _whereToWrite();
    if (repo == null || !mounted) return;

    final draft = await showDialog<NewDocument>(
      context: context,
      builder: (context) => NewDocumentDialog(
        taken: [for (final ids in _order.values) ...ids],
        language: widget.session.language,
        languages: widget.session.languagesIn(widget.course.id),
      ),
    );
    if (draft == null || !mounted) return;
    _edit(
      repo,
      (file) => file.addDocument(
        id: draft.id,
        kind: draft.kind,
        title: draft.title,
        themes: theme == null ? const [] : [theme],
      ),
    );
  }

  /// Un examen o una hoja, con sus problemas, en un solo guardado.
  ///
  /// El documento se crea y se compone a la vez, en el `year.yaml` del
  /// repositorio de los problemas, y se guarda de una vez: un commit. Después
  /// se abre, que es donde se compila y se retoca el orden.
  Future<void> _addProblemSet() async {
    final session = widget.session;
    final repos = [
      for (final repo in _writable)
        if (session.canWriteIn(repo)) repo,
    ];
    final draft = await showDialog<ProblemSetDraft>(
      context: context,
      builder: (context) => ProblemSetDialog(
        session: session,
        course: widget.course,
        year: widget.year,
        taken: [for (final ids in _order.values) ...ids],
        repos: repos,
        themes: widget.entry.themes,
      ),
    );
    if (draft == null || !mounted) return;
    final applied = _edit(
      draft.repo,
      (file) => file
        ..addDocument(
          id: draft.id,
          kind: draft.kind,
          title: draft.title,
          pending: draft.pending,
          themes: draft.theme == null ? const [] : [draft.theme!],
        )
        ..setStructure(draft.id, [
          for (final unit in draft.problems)
            StructureEntry(kind: EntryKind.unit, value: unit.reference_),
        ]),
      failure: tr('No se ha creado'),
    );
    if (!applied) return;
    await _save();
    if (!mounted || _dirtyRepos.contains(draft.repo)) return;
    GoRouter.maybeOf(
      context,
    )?.go(Routes.document(widget.course.id, widget.year, draft.id));
  }

  /// Declara un tema en este curso.
  ///
  /// Escribe en `themes.yaml` y no en el `year.yaml`, así que pasa por el
  /// motor y queda en un commit como el resto de operaciones de estructura.
  Future<void> _addTheme() async {
    final repo = await _whereToWrite();
    if (repo == null || !mounted) return;

    final draft = await showDialog<NewTheme>(
      context: context,
      builder: (context) => NewThemeDialog(
        taken: [for (final theme in widget.entry.themes) theme.id],
        language: widget.session.language,
      ),
    );
    if (draft == null || !mounted) return;

    final done = await runAdmin(
      context,
      widget.session,
      (admin) => admin.createTheme(
        course: widget.course.id,
        year: widget.year,
        id: draft.id,
        title: draft.title,
        language: widget.session.language,
      ),
      repo: repo,
      done: tr('Tema «{0}» creado.', [draft.title]),
    );
    if (done) await widget.session.reloadCatalogue();
  }

  /// Los repositorios donde se puede escribir en este curso.
  ///
  /// Los que ya aportan algo; y si no aporta ninguno --un curso recién
  /// creado, o un tema recién declarado y todavía vacío-- los que estén
  /// abiertos. Sin esto, un año sin documentos no dejaba crear el primero:
  /// no había de dónde sacar en qué repositorio escribirlo.
  List<String> get _writable {
    final repos = _repos;
    if (repos.isNotEmpty) return repos;
    return [for (final repo in widget.session.workspace.repos) repo.id];
  }

  /// Compila lo que cuelga de un tema, o el curso entero.
  ///
  /// Todas las versiones de cada documento: es lo que se quiere al darle a
  /// compilar sobre un bloque, y elegir cuáles sería otra pantalla.
  /// Los idiomas de esta asignatura, con su nombre, para el menú de compilar.
  List<LanguageOption> get _buildLanguages => buildLanguagesOf(
    declared: [
      for (final option in widget.session.languageChoicesFor(widget.course))
        option.code,
    ],
    known: widget.session.catalogue.languageOptions,
    fallback: widget.session.language,
  );

  /// Cómo se llama el idioma en el que se está trabajando.
  String _currentLanguageName() {
    final current = widget.session.language;
    for (final option in _buildLanguages) {
      if (option.code == current) return option.name;
    }
    // El de la barra puede no ser de esta asignatura; entonces se compila el
    // primero suyo, y el botón dice ese.
    return _buildLanguages.first.name;
  }

  /// Lo que compila una pulsación corta: el idioma actual si la asignatura lo
  /// da, y si no el primero que dé.
  List<String> _tapLanguages() {
    final current = widget.session.language;
    final options = _buildLanguages;
    return options.any((option) => option.code == current)
        ? [current]
        : [options.first.code];
  }

  /// Las salidas que se han quedado viejas de cada documento, por versión e
  /// idioma. Viejas por el contenido de lo que entró en el PDF --lo apunta
  /// el motor al compilar--, no por las fechas.
  Map<String, List<({String profile, String language})>> _staleIn(
    Iterable<String> ids,
  ) {
    final found = <String, List<({String profile, String language})>>{};
    for (final id in ids) {
      final stale = [
        for (final output in _outputs[id] ?? const <ExistingOutput>[])
          if (output.stale)
            (profile: output.profile, language: output.language),
      ];
      if (stale.isNotEmpty) found[id] = stale;
    }
    return found;
  }

  /// «Compilar lo desactualizado»: de [theme], o del curso entero, solo las
  /// salidas que se han quedado viejas. Lo que sigue al día se queda como
  /// está, que es lo que hace que después de corregir dos erratas no haya que
  /// esperar por los cuarenta documentos.
  Future<void> _buildStale({String? theme}) async {
    final candidates = [
      for (final document in widget.entry.documents)
        if (theme == null || document.themes.contains(theme)) document,
    ];
    final stale = _staleIn(candidates.map((document) => document.id));
    if (stale.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Nada desactualizado: todo está como se compiló.')),
        ),
      );
      return;
    }
    final wanted = [
      for (final document in candidates)
        if (stale.containsKey(document.id))
          (
            repo: document.repo,
            course: widget.course.id,
            year: widget.year,
            id: document.id,
            title: document.title(widget.session.language),
          ),
    ];
    final what = theme == null
        ? '${widget.course.title(widget.session.language)} · ${widget.year}'
        : widget.entry.themes
                  .where((t) => t.id == theme)
                  .map((t) => t.title(widget.session.language))
                  .firstOrNull ??
              theme;
    if (!await confirmBigBuild(
          context,
          documents: wanted.length,
          what: what,
          question: tr('¿Compilar lo desactualizado de {0}?', [what]),
        ) ||
        !mounted) {
      return;
    }
    unawaited(showBuildConsole(context, widget.session.buildConsole));
    await widget.session.buildDocuments(
      wanted,
      title: tr('Lo desactualizado de {0}', [what]),
      only: stale,
    );
    await _loadOutputs();
  }

  Future<void> _buildAll({
    String? theme,
    String? document,
    List<String> languages = const [],
    bool everyVersion = false,
  }) async {
    final entry = widget.entry;
    final wanted = [
      for (final candidate in entry.documents)
        if (document != null
            ? candidate.id == document
            : theme == null || candidate.themes.contains(theme))
          (
            repo: candidate.repo,
            course: widget.course.id,
            year: widget.year,
            id: candidate.id,
            title: candidate.title(widget.session.language),
          ),
    ];
    if (wanted.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Aquí no hay nada que compilar todavía.'))),
      );
      return;
    }

    final what = document != null
        ? wanted.single.title
        : theme == null
        ? '${widget.course.title(widget.session.language)} · ${widget.year}'
        : entry.themes
                  .where((t) => t.id == theme)
                  .map((t) => t.title(widget.session.language))
                  .firstOrNull ??
              theme;

    if (!await confirmBigBuild(
          context,
          documents: wanted.length,
          what: what,
          languages: languages,
        ) ||
        !mounted) {
      return;
    }
    final console = widget.session.buildConsole;
    unawaited(showBuildConsole(context, console));
    await widget.session.buildDocuments(
      wanted,
      title: what,
      languages: languages,
      everyVersion: everyVersion,
    );
    // Lo que acaba de salir, para que los atajos de ver el PDF aparezcan sin
    // tener que volver a entrar.
    await _loadOutputs();
  }

  /// Si dos listas de plantillas dicen lo mismo, en el mismo orden.
  ///
  /// El orden cuenta: es el orden en que salen las versiones, y reordenarlas
  /// es un cambio aunque las plantillas sean las mismas.
  static bool _sameTemplates(List<String> before, List<String> after) =>
      before.length == after.length &&
      List.generate(
        before.length,
        (i) => before[i] == after[i],
      ).every((x) => x);

  /// El título de un tema, en todos los idiomas a la vez.
  ///
  /// Se escribe en el `themes.yaml` del repositorio que lo declara, que es
  /// **uno**: los demás solo lo nombran desde sus documentos. Esa asimetría
  /// es lo que permite que quien no tenga ese repositorio siga viendo todo el
  /// material, suelto.
  Future<void> _editThemeTitle(CourseTheme theme) async {
    final titles = await editHeadingTitles(
      context,
      heading: tr('Tema'),
      languages: [for (final option in _buildLanguages) option.code],
      titles: theme.titles,
      reference: widget.entry.language,
      note: tr(
        'Un idioma en blanco se queda marcado como pendiente en el fichero, '
        'no se borra el tema.',
      ),
    );
    if (titles == null || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.session.setThemeTitles(
        repo: theme.repo,
        course: widget.course.id,
        year: widget.year,
        id: theme.id,
        titles: titles,
      );
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Título del tema cambiado.'))),
      );
    } catch (error) {
      showProblemIn(messenger, error);
    }
  }

  /// Las propiedades de un documento: su título y qué se puede compilar de él.
  ///
  /// Las dos cosas en el mismo sitio porque es el mismo gesto --«tocar este
  /// documento»-- y porque separarlas dejaba las plantillas escondidas en la
  /// pantalla del tema, que es donde no se entra a configurar.
  Future<void> _editDocumentTitle(Document document) async {
    final repo = _repoOf(document.id) ?? document.repo;
    final answer = await editDocumentProperties(
      context,
      session: widget.session,
      document: document,
      languages: [for (final option in _buildLanguages) option.code],
      allowed: widget.session.catalogue.templatesForDocument(document),
    );
    if (answer == null || !mounted) return;
    final titles = answer.titles;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.session.setDocumentTitles(
        repo: repo,
        course: widget.course.id,
        year: widget.year,
        id: document.id,
        titles: titles,
      );
      // Y la restricción, si ha cambiado. En su propio guardado: son dos
      // decisiones distintas y el historial tiene que poder contarlas por
      // separado.
      if (!_sameTemplates(document.profiles, answer.templates)) {
        await widget.session.setDocumentTemplates(
          repo: repo,
          course: widget.course.id,
          year: widget.year,
          id: document.id,
          templates: answer.templates,
        );
      }
      // El `year.yaml` que esta pantalla tiene abierto acaba de cambiar en
      // disco; sin releerlo, el siguiente guardado escribiría encima con el
      // título viejo.
      await _loadInto({repo});
      messenger.showSnackBar(SnackBar(content: Text(tr('Título cambiado.'))));
    } catch (error) {
      showProblemIn(messenger, error);
    }
  }

  /// Abre lo compilado de un documento, con una pestaña por versión.
  Future<void> _openPdfs(String id, String title) async {
    final outputs = _outputs[id] ?? const <ExistingOutput>[];
    if (outputs.isEmpty) return;
    final compiler = widget.session.compiler(repo: _repoOf(id));
    await showBuiltPdfs(
      context,
      title: title,
      outputs: outputs,
      // El de la barra de arriba sale elegido, que es en el que se está
      // trabajando; si de ese no hay nada compilado, el primero que haya.
      language: widget.session.language,
      languages: _buildLanguages,
      onOpenExternally: compiler == null
          ? null
          : (path) => unawaited(compiler.open(path)),
    );
  }

  /// En qué repositorio se escribe. Se pregunta solo si hay más de uno.
  Future<String?> _whereToWrite() async {
    final repos = _writable;
    if (repos.length == 1) return repos.single;
    return pickRepository(context, widget.session);
  }

  /// En qué `year.yaml` está un documento.
  String? _repoOf(String id) {
    for (final entry in _order.entries) {
      if (entry.value.contains(id)) return entry.key;
    }
    return null;
  }

  Future<void> _remove(String id, String title) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('¿Quitar «{0}»?', [title])),
        content: SizedBox(
          width: 420,
          child: Text(
            tr(
              'Se va el grupo y su composición: qué unidades llevaba y en qué '
              'orden. Las unidades no se tocan, siguen en la biblioteca y en '
              'los demás grupos que las usen.\n\n'
              'No se guarda hasta que pulses Guardar: hasta entonces, '
              'Descartar lo trae de vuelta.',
            ),
            style: TextStyle(fontSize: 12.5, height: 1.45),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('Cancelar')),
          ),
          FilledButton(
            key: const Key('confirm-remove-document'),
            style: FilledButton.styleFrom(
              backgroundColor: context.palette.teacher,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('Quitar')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final repo = _repoOf(id);
    if (repo != null) _edit(repo, (file) => file.removeDocument(id));
  }

  /// Guarda lo que se haya tocado: un commit por repositorio.
  ///
  /// Uno por repositorio y no uno solo porque son ficheros de historiales
  /// distintos. Con uno tocado --lo normal-- esto es exactamente lo de
  /// siempre: un diálogo y un commit.
  Future<void> _save() async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final saved =
        <({String repo, String before, String after, String message})>[];
    for (final repo in _dirtyRepos.toList()) {
      final before = _loaded[repo] ?? '';
      final after = _text[repo] ?? '';
      final suggested = _suggested(repo);
      final message = await askSaveMessage(
        context,
        widget.session,
        suggested: suggested,
        dialog: (context) =>
            CommitDialog(before: before, after: after, suggested: suggested),
      );
      if (message == null || !mounted) return;

      setState(() => _saving = true);
      try {
        final gateway = widget.session.gatewayFor(repo);
        final masters = await _newMasters(repo, before: before, after: after);
        final String sha;
        if (masters.isEmpty) {
          sha = await gateway.save(
            path: _pathIn(repo),
            text: after,
            sha: _files[repo]?.sha ?? '',
            message: message,
          );
        } else {
          // El `year.yaml` y los masters de lo nuevo, en un solo cambio: un
          // documento son las dos cosas, y guardadas por separado habría un
          // commit en el que existe y no compila.
          await gateway.saveAll(
            files: [
              (path: _pathIn(repo), text: after, sha: _files[repo]?.sha ?? ''),
              for (final master in masters.entries)
                (path: master.key, text: master.value, sha: ''),
            ],
            message: message,
          );
          sha = (await gateway.read(_pathIn(repo))).sha;
        }
        if (!mounted) return;
        setState(() {
          _loaded[repo] = after;
          _files[repo] = ContentFile(
            path: _pathIn(repo),
            text: after,
            sha: sha,
          );
          _saving = false;
        });
        saved.add((repo: repo, before: before, after: after, message: message));
      } on ContentException catch (thrown) {
        if (!mounted) return;
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(thrown.message),
            backgroundColor: context.palette.teacher,
            duration: const Duration(seconds: 6),
          ),
        );
        return;
      }
    }
    if (!mounted || saved.isEmpty) return;
    // Uno --lo normal--, con su «Ver cambios»; varios, contados.
    final only = saved.length == 1 ? saved.single : null;
    ScaffoldMessenger.of(context).showSnackBar(
      only == null
          ? SnackBar(
              content: Text(
                widget.session.saveNotice(null, files: saved.length),
              ),
            )
          : savedNotice(
              notice: widget.session.saveNotice(only.repo),
              message: only.message,
              before: only.before,
              after: only.after,
              what: _pathIn(only.repo),
              navigator: navigator,
              // Lo que se acaba de guardar --quitar un documento, reordenar--
              // se deshace guardando lo de antes. Un cambio nuevo, con su
              // mensaje: el deshecho sigue en la historia.
              followUp: (
                label: tr('Deshacer'),
                icon: Icons.undo,
                onPressed: () =>
                    _undoSave(only.repo, only.before, only.message),
              ),
            ),
    );
    await widget.session.reloadCatalogue();
  }

  /// Vuelve a guardar el `year.yaml` como estaba antes del último guardado.
  Future<void> _undoSave(String repo, String before, String message) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final path = _pathIn(repo);
      final current = await widget.session.gatewayFor(repo).read(path);
      final sha = await widget.session
          .gatewayFor(repo)
          .save(
            path: path,
            text: before,
            sha: current.sha,
            message: tr('Deshacer: {0}', [message]),
          );
      if (mounted) {
        setState(() {
          _loaded[repo] = before;
          _text[repo] = before;
          _order[repo] = CompositionFile(before).documentIds();
          _files[repo] = ContentFile(path: path, text: before, sha: sha);
        });
      }
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Deshecho: el curso está como antes.'))),
      );
      await widget.session.reloadCatalogue();
    } on ContentException catch (thrown) {
      showProblemIn(messenger, thrown);
    }
  }

  /// Los masters que les faltan a los documentos nuevos de [repo], por ruta.
  ///
  /// El motor escribe la composición dentro del `<id>.tex` pero no lo crea, y
  /// sin él el documento no compila. Uno que ya exista --de un documento que
  /// se quitó y se vuelve a poner-- se deja como está.
  Future<Map<String, String>> _newMasters(
    String repo, {
    required String before,
    required String after,
  }) async {
    final existing = CompositionFile(before).documentIds().toSet();
    final gateway = widget.session.gatewayFor(repo);
    final folder = 'courses/${widget.course.id}/${widget.year}';
    final masters = <String, String>{};
    for (final draft in CompositionFile(after).documentDrafts()) {
      if (existing.contains(draft.id) || draft.link.isNotEmpty) continue;
      final path = '$folder/${draft.id}.tex';
      try {
        await gateway.read(path);
        continue;
      } on ContentException catch (thrown) {
        if (thrown.kind != ContentFailure.missing) rethrow;
      }
      final language = widget.session.language;
      masters[path] = documentMaster(
        id: draft.id,
        kind: draft.kind,
        title:
            draft.titles[language] ??
            draft.titles[widget.course.language] ??
            draft.titles.values.firstOrNull ??
            draft.id,
        courseTitle: widget.course.title(language),
        teacher: widget.course.teacher,
      );
    }
    return masters;
  }

  /// Qué ha cambiado, en palabras.
  String _suggested(String repo) {
    final before = CompositionFile(_loaded[repo] ?? '').documentIds();
    final now = _order[repo] ?? const <String>[];
    final added = now.where((id) => !before.contains(id)).toList();
    final gone = before.where((id) => !now.contains(id)).toList();
    final where = '${widget.course.id} ${widget.year}';

    if (added.length == 1 && gone.isEmpty) {
      return tr('Añadir el grupo {0} a {1}', [added.first, where]);
    }
    if (gone.length == 1 && added.isEmpty) {
      return tr('Quitar el grupo {0} de {1}', [gone.first, where]);
    }
    if (added.isEmpty && gone.isEmpty) {
      return tr('Cambiar el orden de los grupos de {0}', [where]);
    }
    return tr('Cambiar los grupos de {0}', [where]);
  }

  @override
  void dispose() {
    widget.session.unsaved.mark(this, null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PaletteCommands(
    commands: _paletteCommands,
    child: ListenableBuilder(
      listenable: sessionOf(context).libraryPrefs,
      builder: (context, _) => _listenedBuild(context),
    ),
  );

  /// Lo que ofrece la paleta de órdenes en un curso: lo mismo que la barra de
  /// encima de los documentos.
  List<PaletteCommand> _paletteCommands(BuildContext context) {
    if (_loading || _error != null) return const [];
    final session = widget.session;
    final canWrite = _writable.any(session.canWriteIn) && !session.isFrozen;
    final title = '${widget.course.title(session.language)} ${widget.year}';
    return [
      if (_dirty && canWrite)
        PaletteCommand(
          title: tr('Guardar el orden y los grupos de {0}', [title]),
          keywords: tr('guardar composición'),
          icon: Icons.save_outlined,
          shortcut: AppShortcut.save,
          run: _save,
        ),
      if (session.canCompile) ...[
        PaletteCommand(
          title: tr('Compilar lo desactualizado'),
          detail: title,
          keywords: tr('pdf compilar pendientes'),
          icon: Icons.update,
          run: () => _buildStale(),
        ),
        PaletteCommand(
          title: tr('Compilar todo el curso'),
          detail: title,
          keywords: tr('pdf compilar documentos'),
          icon: Icons.play_arrow_outlined,
          run: () => _buildAll(languages: _tapLanguages()),
        ),
      ],
      if (canWrite) ...[
        PaletteCommand(
          title: tr('Nuevo tema'),
          detail: title,
          keywords: tr('añadir crear'),
          icon: Icons.create_new_folder_outlined,
          run: _addTheme,
        ),
        PaletteCommand(
          title: tr('Nuevo documento suelto'),
          detail: title,
          keywords: tr('añadir crear'),
          icon: Icons.note_add_outlined,
          run: () => _add(),
        ),
        PaletteCommand(
          title: tr('Nuevo examen u hoja de problemas'),
          detail: title,
          keywords: tr('añadir crear prueba ejercicios'),
          icon: Icons.quiz_outlined,
          run: _addProblemSet,
        ),
      ],
    ];
  }

  Widget _listenedBuild(BuildContext context) {
    widget.session.unsaved.mark(
      this,
      _dirty
          ? tr(
              'El orden y los grupos de '
              '{0} {1}',
              [widget.course.title(widget.session.language), widget.year],
            )
          : null,
      place: Routes.year(widget.course.id, widget.year),
    );
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return _LoadFailed(
        error: _error!,
        path: _pathIn(_repos.firstOrNull ?? ''),
        onRetry: _load,
      );
    }

    final session = widget.session;
    final canWrite = _writable.any(session.canWriteIn);
    var added = 0;
    var removed = 0;
    for (final repo in _dirtyRepos) {
      final size = diffSize(_loaded[repo] ?? '', _text[repo] ?? '');
      added += size.added;
      removed += size.removed;
    }
    final byId = {
      for (final document in widget.entry.documents) document.id: document,
    };
    final draftsById = {
      for (final list in _drafts.values)
        for (final draft in list) draft.id: draft,
    };

    final blocks = _blocksHere;
    final groups = _groups(byId);
    final firstFull = groups.indexWhere(
      (group) => group.byRepo.values.any((ids) => ids.isNotEmpty),
    );

    return SaveShortcut(
      onSave: canWrite && _dirty && !_saving ? _save : null,
      child: Column(
        children: [
          // Discreto y arriba del todo: es una forma de mirar, no una acción.
          // Solo con más de uno -- con uno, la única respuesta posible es «todo
          // lo que hay», y una barra que no puede cambiar nada es una barra que
          // solo quita alto a la lista.
          if (blocks.length > 1)
            _BlockBar(
              blocks: blocks,
              chosen: _block,
              language: session.language,
              onChanged: (value) => setState(() => _block = value),
            ),
          if (_dirty || _saving)
            _SaveBar(
              added: added,
              removed: removed,
              saving: _saving,
              onDiscard: _saving
                  ? null
                  : () => setState(() {
                      for (final repo in _text.keys.toList()) {
                        final original = _loaded[repo] ?? '';
                        _text[repo] = original;
                        _order[repo] = CompositionFile(original).documentIds();
                      }
                    }),
              onSave: canWrite && !_saving ? _save : null,
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 72),
              children: [
                for (final (index, group) in groups.indexed)
                  _ThemeCard(
                    key: ValueKey('theme-${group.theme?.id ?? 'loose'}'),
                    // El primero con algo dentro es el que señala el tour: un
                    // tema recién creado y vacío no enseña qué es un tema.
                    first: index == firstFull,
                    group: group,
                    course: widget.course,
                    year: widget.year,
                    session: session,
                    collapsed: _isCollapsed(group),
                    canWrite: canWrite,
                    drafts: draftsById,
                    outputs: _outputs,
                    onBuild: (choice) => _buildAll(
                      theme: group.theme?.id,
                      languages: choice.languages,
                      everyVersion: choice.everyVersion,
                    ),
                    stale: _staleIn(
                      group.byRepo.values.expand((ids) => ids),
                    ).length,
                    onBuildStale: () => _buildStale(theme: group.theme?.id),
                    onBuildDocument: (id, choice) => _buildAll(
                      document: id,
                      languages: choice.languages,
                      everyVersion: choice.everyVersion,
                    ),
                    buildLanguages: _buildLanguages,
                    onEditTitle:
                        group.theme != null &&
                            widget.session.canWriteIn(group.theme!.repo)
                        ? () => _editThemeTitle(group.theme!)
                        : null,
                    onEditDocumentTitle: canWrite ? _editDocumentTitle : null,
                    onOpenPdfs: _openPdfs,
                    onToggle: () => _toggleCollapsed(group),
                    onReorder: _reorderWithin,
                    onRemove: (id, title) => _remove(id, title),
                    onAdd: () => _add(theme: group.theme?.id),
                    onAddFiles:
                        group.theme != null &&
                            widget.session.canWriteIn(group.theme!.repo)
                        ? () => addThemeFiles(
                            context,
                            widget.session,
                            course: widget.course.id,
                            year: widget.year,
                            theme: group.theme!,
                          )
                        : null,
                  ),
              ],
            ),
          ),
          if (canWrite)
            TourTarget(
              id: 'year-actions',
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: context.palette.panel,
                  border: Border(top: BorderSide(color: context.palette.rule)),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                // En `Wrap` y no en `Row`: en una pantalla estrecha los dos
                // botones no caben en una línea, y una fila que no cabe no se
                // parte, se desborda.
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    // Un tema y no un documento: es el nivel que se crea primero.
                    // Los documentos van dentro de un tema, y tienen su botón
                    // allí -- crearlos aquí obligaba a decir después a cuál
                    // pertenecen, que es el paso que se olvida.
                    FilledButton.icon(
                      key: const Key('add-theme'),
                      icon: const Icon(Icons.add, size: 16),
                      label: Text(tr('Nuevo tema')),
                      onPressed: _addTheme,
                    ),
                    // Para lo que no es de ningún tema: la FAQ, la notación, el
                    // calendario. Existe, así que tiene por dónde crearse.
                    TextButton(
                      key: const Key('add-document'),
                      onPressed: () => _add(),
                      child: Text(tr('Documento suelto')),
                    ),
                    // Un examen o una hoja, elegidos los problemas en el
                    // mismo paso: es el documento que más se crea a lo largo
                    // del curso, y el único que se compone de algo que ya
                    // existe.
                    TextButton.icon(
                      key: const Key('add-problem-set'),
                      icon: const Icon(Icons.quiz_outlined, size: 16),
                      onPressed: _addProblemSet,
                      label: Text(tr('Examen u hoja de problemas')),
                    ),
                    // El curso entero. Detrás y con otro relieve: es la
                    // operación más larga que hay aquí --puede ser media hora-- y
                    // no se pulsa por error al ir a crear algo. En el mismo
                    // `Wrap` que los demás, porque `Spacer` no cabe en uno y una
                    // fila que no cabe se desborda.
                    GestureDetector(
                      onLongPressStart: (details) async {
                        final chosen = await askBuildLanguages(
                          context,
                          at: details.globalPosition,
                          options: _buildLanguages,
                          current: widget.session.language,
                        );
                        if (chosen != null) {
                          await _buildAll(
                            languages: chosen.languages,
                            everyVersion: chosen.everyVersion,
                          );
                        }
                      },
                      child: OutlinedButton.icon(
                        key: const Key('build-year'),
                        icon: const Icon(Icons.play_circle_outline, size: 16),
                        label: Text(
                          _buildLanguages.length < 2
                              ? tr('Compilar el curso')
                              : tr('Compilar el curso en {0}', [
                                  _currentLanguageName(),
                                ]),
                        ),
                        onPressed: () => _buildAll(languages: _tapLanguages()),
                      ),
                    ),
                    // Solo lo que ha cambiado desde la última vez. Solo cuando
                    // hay algo: un botón que dice «0» es un botón que sobra.
                    if (_staleIn(
                          widget.entry.documents.map((document) => document.id),
                        ).length
                        case final stale when stale > 0)
                      OutlinedButton.icon(
                        key: const Key('build-stale-year'),
                        icon: Icon(
                          Icons.change_circle_outlined,
                          size: 16,
                          color: context.palette.ex,
                        ),
                        label: Text(
                          tr('Compilar lo desactualizado ({0})', [stale]),
                        ),
                        onPressed: () => _buildStale(),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// La barra de guardar, que solo aparece cuando hay algo que guardar.
/// Lo que va en una tarjeta: un tema, y sus documentos por repositorio.
///
/// Repartidos por repositorio y no en una lista porque el orden no es global.
/// Cada `year.yaml` guarda el suyo, así que arrastrar ordena entre los del
/// mismo fichero; lo que sí es común es el tema, que es de lo que trata esto.
/// El filtro de bloque de un curso: teoría, problemas, prácticas.
///
/// Una tira de texto y no unas pestañas: lo que se está mirando es el curso,
/// y esto es una forma de estrecharlo. Unas pestañas de verdad dirían que hay
/// tres sitios donde estar, y no los hay: hay un curso.
///
/// Los documentos no declaran bloque -- lo heredan de las lecciones que
/// componen, ver [Catalogue.blocksOf] --, así que un tema con su teoría y sus
/// ejercicios sale con los dos filtros. Es lo correcto: está en los dos.
class _BlockBar extends StatelessWidget {
  const _BlockBar({
    required this.blocks,
    required this.chosen,
    required this.language,
    required this.onChanged,
  });

  final List<CourseBlock> blocks;
  final String? chosen;
  final String language;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.palette.rule)),
    ),
    padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
    child: Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Padding(
          padding: EdgeInsets.only(right: 4),
          child: Text(
            tr('Bloque'),
            style: TextStyle(fontSize: 11, color: context.palette.muted),
          ),
        ),
        _BlockChoice(
          label: tr('todos'),
          selected: chosen == null,
          onTap: () => onChanged(null),
        ),
        for (final block in blocks)
          _BlockChoice(
            id: block.id,
            label: block.title(language),
            selected: chosen == block.id,
            // Volver a pulsar el puesto lo quita: es el gesto que todo el
            // mundo prueba, y sin él hay que ir a buscar «todos».
            onTap: () => onChanged(chosen == block.id ? null : block.id),
          ),
      ],
    ),
  );
}

class _BlockChoice extends StatelessWidget {
  const _BlockChoice({
    this.id,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String? id;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Hoverable(
    onTap: onTap,
    builder: (context, hovering) => AnimatedContainer(
      key: Key('year-block-${id ?? 'all'}'),
      duration: const Duration(milliseconds: 90),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: selected
            ? context.palette.accent.withValues(alpha: 0.12)
            : (hovering ? context.palette.panel : Colors.transparent),
        border: Border.all(
          color: selected ? context.palette.accent : context.palette.rule,
        ),
        borderRadius: BorderRadius.circular(Radii.control),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          color: selected ? context.palette.accentDark : context.palette.ink,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
    ),
  );
}

class _CardGroup {
  _CardGroup({
    this.theme,
    required this.byRepo,
    Map<String, List<String>>? pending,
    // Copiado y no usado tal cual: los pendientes se van añadiendo mientras
    // se arman los grupos, y un mapa constante no se deja tocar.
  }) : pending = {...?pending};

  factory _CardGroup.from(ThemedDocuments group, List<String> repos) =>
      _CardGroup(
        theme: group.theme,
        byRepo: {
          for (final repo in repos)
            if (group.documents.any((d) => d.repo == repo))
              repo: [
                for (final document in group.documents)
                  if (document.repo == repo) document.id,
              ],
        },
      );

  /// Los recién creados, que están en un fichero y aún no en el índice.
  factory _CardGroup.pending(Map<String, List<String>> ids) =>
      _CardGroup(byRepo: const {}, pending: ids);

  /// Null es «los que no están en ningún tema declarado»: salen sin tarjeta,
  /// tal como salían antes de que los temas existieran.
  final CourseTheme? theme;

  /// Los ids de cada repositorio, en el orden de su fichero.
  final Map<String, List<String>> byRepo;

  final Map<String, List<String>> pending;

  bool get isLoose => theme == null;

  int get length =>
      byRepo.values.fold(0, (sum, ids) => sum + ids.length) +
      pending.values.fold(0, (sum, ids) => sum + ids.length);
}

/// Un tema, con sus documentos dentro.
///
/// Una tarjeta y no una cabecera porque lo que hay que ver de un vistazo es
/// **qué entra en el Tema 1**, y eso incluye material de varios repositorios:
/// la teoría de uno, la práctica de otro. Con una lista corrida eso no se ve,
/// y era la pregunta que la pantalla no contestaba.
class _ThemeCard extends StatelessWidget {
  const _ThemeCard({
    super.key,
    this.first = false,
    required this.group,
    required this.course,
    required this.year,
    required this.session,
    required this.collapsed,
    required this.canWrite,
    required this.drafts,
    required this.outputs,
    required this.onBuild,
    required this.onBuildDocument,
    required this.buildLanguages,
    this.stale = 0,
    this.onBuildStale,
    this.onEditTitle,
    this.onEditDocumentTitle,
    required this.onOpenPdfs,
    required this.onToggle,
    required this.onReorder,
    required this.onRemove,
    required this.onAdd,
    this.onAddFiles,
  });

  /// Si es el tema que señala el tour, y dentro, su primer documento.
  final bool first;

  final _CardGroup group;
  final Course course;
  final String year;
  final Session session;
  final bool collapsed;
  final bool canWrite;

  /// Lo que el fichero sabe de los documentos que aún no están en el índice.
  final Map<String, DocumentDraft> drafts;

  /// Lo que hay compilado, por documento.
  final Map<String, List<ExistingOutput>> outputs;

  /// Compilar todas las versiones de todo lo que cuelga de este tema.
  final BuildRequest onBuild;

  /// Cuántos documentos del tema tienen algo desactualizado, y compilar solo
  /// eso.
  final int stale;
  final VoidCallback? onBuildStale;

  /// Los idiomas entre los que elegir al mantener pulsado el botón.
  final List<LanguageOption> buildLanguages;

  /// Cambiar el título del tema. Null cuando no se puede escribir en el
  /// repositorio que lo declara.
  final VoidCallback? onEditTitle;

  /// Cambiar el título de un documento. Null cuando no se puede escribir.
  final void Function(Document document)? onEditDocumentTitle;

  /// Compilar todas las versiones de un documento.
  final void Function(String id, BuildChoice choice) onBuildDocument;

  /// Ver lo compilado de un documento, con una pestaña por versión.
  final void Function(String id, String title) onOpenPdfs;

  final VoidCallback onToggle;
  final void Function(String repo, List<String> ids, int from, int to)
  onReorder;
  final void Function(String id, String title) onRemove;

  /// Crear un documento **dentro de este tema**. Aquí y no en un botón de
  /// abajo: creado desde el tema ya sabe a cuál pertenece, y ese es el paso
  /// que se olvidaba.
  final VoidCallback onAdd;

  /// Guardar archivos en este tema. Null cuando no se puede escribir en el
  /// repositorio que lo declara, que es donde quedarían.
  final VoidCallback? onAddFiles;

  @override
  Widget build(BuildContext context) {
    final byId = {
      for (final document in session.catalogue.documentsIn(course.id, year))
        document.id: document,
    };

    // Los sueltos no llevan tarjeta: son los de siempre, y enmarcarlos diría
    // que son un grupo, que es justo lo que no son.
    if (group.isLoose) {
      return TourTarget.first(
        id: 'year-theme-first',
        when: first,
        child: Column(children: _tiles(byId)),
      );
    }

    final card = Container(
      margin: const EdgeInsets.fromLTRB(10, 10, 10, 2),
      decoration: BoxDecoration(
        color: context.palette.panel,
        border: Border.all(color: context.palette.rule),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context),
          if (!collapsed)
            Container(
              color: context.palette.card,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ..._tiles(byId),
                  ThemeFilesList(
                    session: session,
                    course: course.id,
                    year: year,
                    theme: group.theme!,
                  ),
                  if (canWrite)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(6, 2, 6, 4),
                        child: Wrap(
                          children: [
                            TextButton.icon(
                              key: Key('add-document-${group.theme!.id}'),
                              icon: const Icon(Icons.add, size: 15),
                              label: Text(tr('Documento en este tema')),
                              onPressed: onAdd,
                            ),
                            if (onAddFiles != null)
                              TextButton.icon(
                                key: Key('add-files-${group.theme!.id}'),
                                icon: const Icon(Icons.attach_file, size: 15),
                                label: Text(tr('Archivos en este tema')),
                                onPressed: onAddFiles,
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
    return TourTarget.first(id: 'year-theme-first', when: first, child: card);
  }

  Widget _header(BuildContext context) => InkWell(
    key: Key('theme-header-${group.theme!.id}'),
    onTap: onToggle,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(10, 9, 12, 9),
      child: Row(
        children: [
          Icon(
            collapsed ? Icons.chevron_right : Icons.expand_more,
            size: 18,
            color: context.palette.muted,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              group.theme!.title(session.language),
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          // Flexible y no fijo: en una ventana estrecha la cabecera lleva el
          // título, la cuenta y tres botones, y el que tiene que ceder es
          // esto. Con un `Text` a secas la fila se desborda quince píxeles.
          Flexible(
            child: Text(
              _count(),
              overflow: TextOverflow.ellipsis,
              softWrap: false,
              style: TextStyle(fontSize: 11.5, color: context.palette.muted),
            ),
          ),
          // El título del tema en todos los idiomas. Solo en el repositorio
          // que lo declara: los demás únicamente lo nombran desde sus
          // documentos, y ahí no hay título que cambiar.
          if (onEditTitle != null)
            TitleButton(
              id: 'theme-${group.theme!.id}',
              what: tr('este tema'),
              onPressed: onEditTitle!,
            ),
          // Lo que se ha quedado viejo del tema, a un clic, y solo cuando hay:
          // se ve de un vistazo qué temas hay que volver a compilar.
          if (stale > 0 && onBuildStale != null)
            TextButton.icon(
              key: Key('build-stale-theme-${group.theme!.id}'),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              icon: Icon(
                Icons.change_circle_outlined,
                size: 15,
                color: context.palette.ex,
              ),
              label: Text(
                stale == 1
                    ? tr('1 desactualizado')
                    : tr('{0} desactualizados', [stale]),
                style: TextStyle(fontSize: 12, color: context.palette.ex),
              ),
              onPressed: onBuildStale,
            ),
          // Compilar el tema entero. En la cabecera y no dentro: es una
          // operación sobre el bloque, y desde aquí se ve sin desplegarlo.
          BuildButton(
            id: 'theme-${group.theme!.id}',
            what: tr('todo el tema «{0}»', [
              group.theme!.title(session.language),
            ]),
            options: buildLanguages,
            current: session.language,
            onBuild: onBuild,
          ),
        ],
      ),
    ),
  );

  /// Cuántos documentos se están viendo, y cuántos hay.
  ///
  /// El total sale del catálogo sin filtrar, así que apagar un repositorio no
  /// esconde en silencio la mitad de un tema: dice «3 de 7» y se ve que falta
  /// algo y dónde está.
  String _count() {
    final visible = group.length;
    final theme = group.theme;
    var total = visible;
    if (theme != null) {
      final full = session.fullYear(course.id, year);
      if (full != null) {
        total = full.documents
            .where((document) => document.themes.contains(theme.id))
            .length;
      }
    }
    final documents = total > visible
        ? tr('{0} de {1} documentos', [visible, total])
        : visible == 1
        ? tr('1 documento')
        : tr('{0} documentos', [visible]);
    final files = theme?.files.length ?? 0;
    if (files == 0) return documents;
    return '$documents · '
        '${files == 1 ? tr('1 archivo') : tr('{0} archivos', [files])}';
  }

  /// Una sublista arrastrable por repositorio.
  ///
  /// Se ven seguidas, sin separador ni título: lo que se enseña es el tema
  /// entero, y de qué repositorio sale cada fila ya lo dice su color. Lo
  /// único que no cruza es el arrastre, porque el orden vive en cada fichero.
  List<Widget> _tiles(Map<String, Document> byId) => [
    for (final entry in group.byRepo.entries)
      ReorderableListView.builder(
        key: ValueKey('${group.theme?.id ?? 'loose'}-${entry.key}'),
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        itemCount: entry.value.length,
        onReorderItem: session.canWriteIn(entry.key)
            ? (from, to) => onReorder(entry.key, entry.value, from, to)
            : (_, _) {},
        itemBuilder: (context, index) {
          final id = entry.value[index];
          final document = byId[id];
          return _DocumentTile(
            key: ValueKey('document-${group.theme?.id ?? 'loose'}-$id'),
            first:
                first &&
                index == 0 &&
                entry.key ==
                    group.byRepo.entries
                        .firstWhere((each) => each.value.isNotEmpty)
                        .key,
            index: index,
            course: course,
            year: year,
            id: id,
            document: document,
            session: session,
            canWrite: session.canWriteIn(entry.key),
            outputs: outputs[id] ?? const [],
            onBuild: (choice) => onBuildDocument(id, choice),
            buildLanguages: buildLanguages,
            onEditTitle:
                document != null &&
                    onEditDocumentTitle != null &&
                    session.canWriteIn(entry.key)
                ? () => onEditDocumentTitle!(document)
                : null,
            onOpenPdfs: () =>
                onOpenPdfs(id, document?.title(session.language) ?? id),
            onRemove: () =>
                onRemove(id, document?.title(session.language) ?? id),
          );
        },
      ),
    for (final entry in group.pending.entries)
      for (final id in entry.value)
        _DocumentTile(
          key: ValueKey('document-pending-$id'),
          index: -1,
          course: course,
          year: year,
          id: id,
          document: null,
          draft: drafts[id],
          session: session,
          canWrite: false,
          onRemove: () {},
        ),
  ];
}

class _SaveBar extends StatelessWidget {
  const _SaveBar({
    required this.added,
    required this.removed,
    required this.saving,
    required this.onDiscard,
    required this.onSave,
  });

  final int added;
  final int removed;
  final bool saving;
  final VoidCallback? onDiscard;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: context.palette.tint(context.palette.accent, 0.05),
      border: Border(bottom: BorderSide(color: context.palette.rule)),
    ),
    padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
    child: Row(
      children: [
        Icon(Icons.edit_outlined, size: 15, color: context.palette.accentDark),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            tr('Sin guardar · +{0} −{1} en year.yaml', [added, removed]),
            style: TextStyle(fontSize: 12.5, color: context.palette.muted),
          ),
        ),
        if (onDiscard != null)
          TextButton(onPressed: onDiscard, child: Text(tr('Descartar'))),
        const SizedBox(width: 4),
        FilledButton.icon(
          key: const Key('documents-save'),
          icon: saving
              ? const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check, size: 16),
          label: Text(saving ? tr('Guardando…') : tr('Guardar')),
          onPressed: onSave,
        ),
      ],
    ),
  );
}

class _LoadFailed extends StatelessWidget {
  const _LoadFailed({
    required this.error,
    required this.path,
    required this.onRetry,
  });

  final Object error;
  final String path;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('No se pudo leer la composición'),
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            SelectableText(
              path,
              style: TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                color: context.palette.muted,
              ),
            ),
            const SizedBox(height: 10),
            SelectableText('$error', style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                icon: const Icon(Icons.refresh, size: 16),
                label: Text(tr('Reintentar')),
                onPressed: onRetry,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _DocumentTile extends StatelessWidget {
  const _DocumentTile({
    super.key,
    this.first = false,
    required this.index,
    required this.course,
    required this.year,
    required this.id,
    required this.document,
    this.draft,
    required this.session,
    required this.canWrite,
    this.outputs = const [],
    this.onBuild,
    this.buildLanguages = const [],
    this.onEditTitle,
    this.onOpenPdfs,
    required this.onRemove,
  });

  /// Si es el documento que señala el tour.
  final bool first;

  final int index;
  final Course course;
  final String year;
  final String id;

  /// Null para un grupo que está en el fichero y todavía no en el catálogo:
  /// el índice se genera aparte, así que el recién creado se ve aquí antes
  /// de que `didacta index` lo recoja. Enseñarlo a medias es mejor que
  /// hacerlo desaparecer hasta el siguiente índice.
  final Document? document;

  /// Lo que el fichero sabe de él, para los segundos que van desde crearlo
  /// hasta que el índice lo recoge. Null cuando ya está en el catálogo.
  final DocumentDraft? draft;

  final Session session;
  final bool canWrite;

  /// Lo que hay compilado de este documento.
  final List<ExistingOutput> outputs;

  /// Compilar todas sus versiones. Null cuando no se puede compilar.
  final BuildRequest? onBuild;
  final List<LanguageOption> buildLanguages;

  /// Cambiar su título en todos los idiomas. Null en un documento que todavía
  /// no está en el índice: no hay entrada que reescribir hasta que se guarde.
  final VoidCallback? onEditTitle;

  /// Ver lo compilado, con una pestaña por versión.
  final VoidCallback? onOpenPdfs;

  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final document = this.document;
    if (document == null) return _pending(context);

    final resolved = [
      for (final reference in document.unitRefs)
        (
          reference,
          session.catalogue.unitByReference(reference, repo: document.repo),
        ),
    ];
    final broken = resolved.where((pair) => pair.$2 == null).length;
    // En cuántos sitios se da este tema. Uno es lo corriente y no se señala:
    // un indicador que sale siempre no indica nada.
    final linked =
        session.catalogue.sharedById(document.content)?.placements.length ?? 1;

    final tile = Hoverable(
      onTap: () => context.go(Routes.document(course.id, year, document.id)),
      builder: (context, hovering) => AnimatedContainer(
        duration: const Duration(milliseconds: 90),
        decoration: BoxDecoration(
          color: hovering ? context.palette.hover : Colors.transparent,
          border: Border(bottom: BorderSide(color: context.palette.rule)),
        ),
        padding: const EdgeInsets.fromLTRB(6, 10, 12, 10),
        // Con `LayoutBuilder` porque la fila tiene un suelo: asa, barra del
        // tipo, título, idiomas, abrir el PDF, título, compilar, quitar y la
        // flecha. En una ventana de móvil eso no cabe, y lo que cede es el
        // resumen de idiomas, que informa pero no se pulsa. Sin esto la fila
        // se desborda quince píxeles, que es como se descubrió.
        child: LayoutBuilder(
          builder: (context, space) => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (canWrite)
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    child: Icon(
                      Icons.drag_indicator,
                      size: 17,
                      color: context.palette.muted,
                    ),
                  ),
                )
              else
                const SizedBox(width: 10),
              Container(
                width: 3,
                height: 34,
                margin: const EdgeInsets.only(top: 2, right: 10),
                decoration: BoxDecoration(
                  color: context.palette.kind(document.kind),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            document.title(session.language),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        // Que este tema se da en más sitios. Discreto: un
                        // icono y un número, porque lo que hace falta es que
                        // se vea que hay algo que mirar. Lo demás está en el
                        // menú.
                        if (linked > 1) ...[
                          const SizedBox(width: 8),
                          LinkBadge(
                            places: linked,
                            what: tr('Este tema'),
                            onPressed: () => _showLinkedPlaces(context),
                          ),
                        ],
                        // De qué repositorio es este tema. Solo con varios
                        // abiertos: con uno, marcar no dice nada.
                        if (session.colourOf(document.repo) != null) ...[
                          const SizedBox(width: 8),
                          RepoChip(
                            colour: session.colourOf(document.repo)!,
                            label:
                                session.workspace.byId(document.repo)?.label ??
                                document.repo,
                            compact: true,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    // A Wrap, not a Row: four pieces of metadata after a
                    // document id do not fit on a phone, and a second line is
                    // better than a hidden one.
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          document.id,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontFamily: 'monospace',
                            color: context.palette.muted,
                          ),
                        ),
                        Text(
                          kindName(document.kind),
                          style: TextStyle(
                            fontSize: 11,
                            color: context.palette.kind(document.kind),
                          ),
                        ),
                        Text(
                          tr('{0} unidades', [document.unitRefs.length]),
                          style: TextStyle(
                            fontSize: 11,
                            color: context.palette.muted,
                          ),
                        ),
                        if (broken > 0)
                          Row(
                            children: [
                              Icon(
                                Icons.link_off,
                                size: 12,
                                color: context.palette.teacher,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                '$broken',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: context.palette.teacher,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Which languages this document's content is available in, taken
              // from the units it uses -- so a document can be seen to be
              // buildable in Valencian before opening it.
              if (space.maxWidth >= 520)
                _LanguageSummary(
                  units: [
                    for (final pair in resolved)
                      if (pair.$2 != null) pair.$2!,
                  ],
                  languages: session.languagesIn(course.id),
                ),
              // Ver lo compilado, si hay algo. Antes que compilar a propósito:
              // mirar cómo quedó es lo que más se hace, y compilar es lo que se
              // hace cuando lo de al lado dice que está viejo.
              _OpenButton(
                id: id,
                outputs: outputs,
                onPressed: onOpenPdfs ?? () {},
              ),
              if (onBuild != null)
                BuildButton(
                  id: 'document-$id',
                  what: '«${document.title(session.language)}»',
                  options: buildLanguages,
                  current: session.language,
                  onBuild: onBuild!,
                ),
              // Mirando una versión congelada no se edita nada, así que en
              // lugar del menú sale lo único que tiene sentido desde aquí:
              // traerse este tema tal como estaba.
              if (session.isFrozen)
                IconButton(
                  key: Key('restore-document-$id'),
                  tooltip: tr(
                    'Restaurar este tema como estaba en esta versión',
                  ),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.restore, size: 16),
                  onPressed: () => showRestore(
                    context,
                    session: session,
                    course: course,
                    year: year,
                    freeze: session.frozen!.freeze,
                    scope: RestoreScope.document,
                    path: document.id,
                    label: document.title(session.language),
                    content: document.content,
                  ),
                ),
              // Lo demás, en «…»: PDF y ▶ son lo que se usa cada día, y seis
              // botones por fila hacían que no se viera ninguno. Llevárselo
              // solo con algo compilado, con la misma regla que el de mirarlo.
              _DocumentMenu(
                session: session,
                course: course,
                year: year,
                document: document,
                reuse: canWrite && !session.isFrozen,
                onExport: outputs.isEmpty
                    ? null
                    : () => exportDocument(
                        context,
                        session: session,
                        course: course,
                        year: year,
                        document: document,
                      ),
                onEditTitle: onEditTitle,
                onRemove: canWrite ? onRemove : null,
              ),
              Icon(Icons.chevron_right, size: 18, color: context.palette.muted),
            ],
          ),
        ),
      ),
    );
    return TourTarget.first(
      id: 'year-document-first',
      when: first,
      child: tile,
    );
  }

  /// Dónde más se da este tema.
  Future<void> _showLinkedPlaces(BuildContext context) {
    final found = document == null
        ? null
        : session.catalogue.sharedById(document!.content);
    return showPlaces(
      context,
      title: '«${document?.title(session.language) ?? id}»',
      places: placementLinks(
        session,
        found?.placements ?? const <ContentPlacement>[],
        course: course.id,
        year: year,
        document: id,
      ),
      explanation: tr(
        'Es el mismo tema en todas ellas, no copias: lo que se edite desde '
        'cualquiera se ve en las demás.',
      ),
    );
  }

  /// Un grupo recién creado, todavía no indexado.
  /// Un documento que está en el fichero y todavía no en el índice.
  ///
  /// Con la misma forma que los demás --asa, barra del tipo, título-- y en
  /// gris. Antes era una línea con el identificador en monoespaciada, y un
  /// documento recién creado parecía un error en lugar de lo que era: el
  /// mismo documento, esperando a que se regenere el índice. Lo que cambia es
  /// el color y la nota de al lado, no la forma.
  Widget _pending(BuildContext context) {
    final title = draft?.title(session.language) ?? id;
    final kind = draft?.kind ?? 'theory';

    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.palette.rule)),
      ),
      padding: const EdgeInsets.fromLTRB(6, 10, 12, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (canWrite)
            ReorderableDragStartListener(
              index: index,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Icon(
                  Icons.drag_indicator,
                  size: 17,
                  color: context.palette.muted,
                ),
              ),
            )
          else
            const SizedBox(width: 10),
          Container(
            width: 3,
            height: 34,
            margin: const EdgeInsets.only(top: 2, right: 10),
            decoration: BoxDecoration(
              // Atenuada, como el resto de la fila: el tipo se ve, y se ve
              // que esto aún no está del todo.
              color: context.palette.kind(kind).withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: context.palette.muted,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Text(
                      kind,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: context.palette.muted,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      tr('sin indexar todavía'),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: context.palette.ex,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (canWrite)
            IconButton(
              key: Key('remove-document-$id'),
              tooltip: tr('Quitar este documento'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close, size: 15),
              onPressed: onRemove,
            ),
        ],
      ),
    );
  }
}

class _LanguageSummary extends StatelessWidget {
  const _LanguageSummary({required this.units, required this.languages});

  final List<Unit> units;
  final List<String> languages;

  @override
  Widget build(BuildContext context) {
    if (units.isEmpty) return const SizedBox.shrink();
    return Row(
      children: [
        for (final code in languages)
          Builder(
            builder: (context) {
              final present = units
                  .where((unit) => unit.statusIn(code).exists)
                  .length;
              final complete = present == units.length;
              final colour = present == 0
                  ? context.palette.muted
                  : complete
                  ? context.palette.accentDark
                  : context.palette.ex;
              return Tooltip(
                message: tr('{0}: {1} de {2} unidades', [
                  code,
                  present,
                  units.length,
                ]),
                child: Container(
                  margin: const EdgeInsets.only(right: 4),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: present == 0 ? null : colour.withValues(alpha: 0.10),
                    border: Border.all(
                      color: present == 0 ? context.palette.rule : colour,
                    ),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Text(
                    complete ? code : '$code $present/${units.length}',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: present == 0 ? context.palette.muted : colour,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

class _NotHere extends StatelessWidget {
  const _NotHere({required this.what, required this.hint});

  final String what;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        PageHeader(
          title: tr('No encontrado'),
          breadcrumbs: [(tr('Asignaturas'), Routes.courses())],
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(
                      what,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontFamily: 'monospace',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(hint, style: const TextStyle(fontSize: 13)),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: () => context.go(Routes.courses()),
                      child: Text(tr('Ver las asignaturas')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// El botón de abrir lo compilado, cuando hay algo que abrir.
///
/// Solo aparece si el PDF existe: un atajo que lleva a un fichero que no está
/// es peor que no tener atajo. Cuando lo que hay se ha quedado viejo respecto
/// a la composición, se dice con el color -- se puede abrir igual, porque
/// mirar un PDF de ayer es una cosa razonable de querer hacer.
class _OpenButton extends StatelessWidget {
  const _OpenButton({
    required this.id,
    required this.outputs,
    required this.onPressed,
  });

  final String id;
  final List<ExistingOutput> outputs;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (outputs.isEmpty) return const SizedBox.shrink();
    final stale = outputs.every((output) => output.stale);
    return IconButton(
      key: Key('open-pdf-$id'),
      tooltip: stale
          ? tr('Ver el PDF (de antes del último cambio)')
          : outputs.length == 1
          ? tr('Ver el PDF')
          : tr('Ver los {0} PDF', [outputs.length]),
      visualDensity: VisualDensity.compact,
      icon: Icon(
        stale ? Icons.picture_as_pdf_outlined : Icons.picture_as_pdf,
        size: 17,
      ),
      color: stale ? context.palette.muted : context.palette.thm,
      onPressed: onPressed,
    );
  }
}

/// Lo que se puede hacer con un tema para reutilizarlo en otro sitio.
///
/// Cuatro operaciones separadas y no una: mover, vincular, duplicar y
/// dividir son cuatro cosas distintas, y confundirlas es cómo se pierde
/// material. Cada una dice lo que hace en el diálogo que abre, que es donde
/// importa la diferencia.
/// El «…» de un documento: lo que no se usa cada día.
///
/// Llevárselo, cambiarle el título, reutilizarlo en otro sitio y quitarlo.
/// Antes eran seis botones en cada fila, más la flecha, y en una lista de
/// treinta documentos eso es una pared de iconos donde no se distingue el
/// que se busca. Fuera se quedan el PDF y ▶, que son los de cada día.
class _DocumentMenu extends StatelessWidget {
  const _DocumentMenu({
    required this.session,
    required this.course,
    required this.year,
    required this.document,
    required this.reuse,
    this.onExport,
    this.onEditTitle,
    this.onRemove,
  });

  final Session session;
  final Course course;
  final String year;
  final Document document;

  /// Si se ofrece mover, vincular y duplicar.
  final bool reuse;
  final VoidCallback? onExport;
  final VoidCallback? onEditTitle;
  final VoidCallback? onRemove;

  List<ContentPlacement> get _places => placementsOf(session, document);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sessionOf(context).settings,
    builder: (context, _) => _listenedBuild(context),
  );

  Widget _listenedBuild(BuildContext context) {
    if (!reuse && onExport == null && onEditTitle == null && onRemove == null) {
      return const SizedBox(width: 40);
    }
    return MenuAnchor(
      builder: (context, controller, child) => IconButton(
        key: Key('document-menu-${document.id}'),
        tooltip: tr('Más: exportar, título, reutilizar, quitar'),
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.more_horiz, size: 17),
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
      menuChildren: [
        if (onExport != null)
          MenuItemButton(
            key: Key('export-document-${document.id}'),
            leadingIcon: const Icon(Icons.file_download_outlined, size: 15),
            onPressed: onExport,
            child: Text(tr('Exportar a una carpeta…')),
          ),
        if (onEditTitle != null)
          MenuItemButton(
            key: Key('edit-title-document-${document.id}'),
            leadingIcon: const Icon(Icons.edit_outlined, size: 15),
            onPressed: onEditTitle,
            child: Text(tr('Cambiar el título…')),
          ),
        if (reuse) ...[
          if (onExport != null || onEditTitle != null) const Divider(height: 1),
          ..._reuseItems(context),
        ],
        if (onRemove != null) ...[
          const Divider(height: 1),
          MenuItemButton(
            key: Key('remove-document-${document.id}'),
            leadingIcon: Icon(
              Icons.close,
              size: 15,
              color: context.palette.teacher,
            ),
            onPressed: onRemove,
            child: Text(
              tr('Quitar de este curso…'),
              style: TextStyle(color: context.palette.teacher),
            ),
          ),
        ],
      ],
    );
  }

  // Mover y gestionar la vinculación, en Completa: son de reorganizar el
  // repositorio, no de dar clase. Añadir vinculado, duplicar, ver dónde se da
  // y separarlo de los demás son de todos.
  List<Widget> _reuseItems(BuildContext context) => [
    if (session.completeInterface)
      MenuItemButton(
        key: Key('document-move-${document.id}'),
        leadingIcon: const Icon(Icons.drive_file_move_outlined, size: 15),
        onPressed: () => _reuse(context, ReuseMode.move),
        child: Text(tr('Mover a…')),
      ),
    MenuItemButton(
      key: Key('document-link-${document.id}'),
      leadingIcon: const Icon(Icons.link, size: 15),
      onPressed: () => _reuse(context, ReuseMode.link),
      child: Text(tr('Añadir vinculado a…')),
    ),
    MenuItemButton(
      key: Key('document-duplicate-${document.id}'),
      leadingIcon: const Icon(Icons.content_copy_outlined, size: 15),
      onPressed: () => _reuse(context, ReuseMode.duplicate),
      child: Text(tr('Duplicar en…')),
    ),
    if (document.isLinked) ...[
      const Divider(height: 1),
      MenuItemButton(
        key: Key('document-places-${document.id}'),
        leadingIcon: const Icon(Icons.travel_explore, size: 15),
        onPressed: () => _showPlaces(context),
        child: Text(tr('Ver ubicaciones vinculadas ({0})', [_places.length])),
      ),
      if (session.completeInterface)
        MenuItemButton(
          key: Key('document-split-${document.id}'),
          leadingIcon: const Icon(Icons.call_split, size: 15),
          onPressed: () => _split(context),
          child: Text(tr('Gestionar vinculación…')),
        ),
      MenuItemButton(
        key: Key('document-unlink-${document.id}'),
        leadingIcon: const Icon(Icons.link_off, size: 15),
        onPressed: () => _unlink(context),
        child: Text(tr('Crear copia independiente')),
      ),
    ],
  ];

  Future<void> _reuse(BuildContext context, ReuseMode mode) async {
    final target = await askReuseTarget(
      context,
      session: session,
      title: '${reuseNames[mode]}: «${document.title(session.language)}»',
      fromCourse: course.id,
      fromYear: year,
      documentId: document.id,
      mode: mode,
      // Mover, solo en Completa, como en el menú: si no, el menú lo escondía
      // y el diálogo lo volvía a ofrecer.
      modes: {
        ReuseMode.link,
        if (session.completeInterface) ReuseMode.move,
        ReuseMode.duplicate,
      },
    );
    if (target == null || !context.mounted) return;
    await reuseDocument(
      context,
      session: session,
      course: course.id,
      year: year,
      document: document.id,
      target: target,
      repo: document.repo,
    );
  }

  Future<void> _showPlaces(BuildContext context) => showPlaces(
    context,
    title: '«${document.title(session.language)}»',
    places: placementLinks(
      session,
      _places,
      course: course.id,
      year: year,
      document: document.id,
    ),
    explanation: tr(
      'Es el mismo tema en todas ellas, no copias: lo que se edite desde '
      'cualquiera se ve en las demás. Para que este deje de serlo, «Crear '
      'copia independiente», en este mismo menú.',
    ),
  );

  Future<void> _split(BuildContext context) =>
      splitDocumentLinks(context, session, document);

  Future<void> _unlink(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          tr('¿Separar «{0}» de las demás?', [
            document.title(session.language),
          ]),
        ),
        content: SizedBox(
          width: 460,
          child: Note(
            tr(
              'Esta ubicación se queda con una copia del tema tal como está '
              'ahora, con identidad propia. A partir de ahí van por su lado: lo '
              'que se edite aquí deja de verse en las demás, y al revés.\n\n'
              'No se pierde nada: las otras ubicaciones siguen igual.',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('Cancelar')),
          ),
          FilledButton(
            key: const Key('confirm-unlink'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('Separar')),
          ),
        ],
      ),
    );
    if (yes != true || !context.mounted) return;
    final ok = await runAdmin(
      context,
      session,
      (admin) => admin.unlinkDocument(
        course: course.id,
        year: year,
        document: document.id,
      ),
      done: tr('Separado. A partir de ahora es un tema aparte.'),
      repo: document.repo,
    );
    if (ok) await session.reloadCatalogue();
  }
}
