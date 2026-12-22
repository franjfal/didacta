/// Los archivos de un tema, debajo de sus documentos.
///
/// Un artículo que se reparte, una plantilla que se recorta, un vídeo: lo que
/// acompaña al tema y no se compila. Van en la misma tarjeta porque la
/// pregunta es la misma --qué entra en el Tema 1-- y en su propia lista,
/// porque no son material de la biblioteca: no tienen idiomas, ni versiones,
/// ni PDF que rehacer.
library;

import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../data/file_manager.dart';
import '../l10n/tr.dart';
import '../model/catalogue.dart';
import '../state/session.dart';
import 'course_admin_ui.dart';
import 'problem.dart';
import 'theme.dart';

/// Lo que ocupa un archivo, para leerlo.
String fileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  final megas = bytes / (1024 * 1024);
  return '${megas.toStringAsFixed(megas < 10 ? 1 : 0)} MB';
}

IconData fileIcon(String extension) => switch (extension) {
  'pdf' || 'djvu' => Icons.picture_as_pdf_outlined,
  'png' || 'jpg' || 'jpeg' || 'gif' || 'svg' || 'webp' => Icons.image_outlined,
  'mp4' || 'mov' || 'm4v' || 'webm' || 'avi' => Icons.movie_outlined,
  'mp3' || 'wav' || 'm4a' => Icons.audiotrack_outlined,
  'zip' || 'jar' || 'gz' || '7z' => Icons.folder_zip_outlined,
  'html' || 'htm' || 'ggb' => Icons.web_asset_outlined,
  _ => Icons.insert_drive_file_outlined,
};

/// Elige archivos del ordenador y los guarda en [theme].
Future<void> addThemeFiles(
  BuildContext context,
  Session session, {
  required String course,
  required String year,
  required CourseTheme theme,
  String folder = '',
}) async {
  final chosen = await openFiles(confirmButtonText: tr('Guardar en el tema'));
  if (chosen.isEmpty || !context.mounted) return;
  final about = await showDialog<ThemeFileDetails>(
    context: context,
    builder: (context) => ThemeFileDialog(
      heading: chosen.length == 1
          ? tr('Guardar «{0}»', [chosen.single.name])
          : tr('Guardar {0} archivos', [chosen.length]),
      title: chosen.length == 1 ? _stem(chosen.single.name) : null,
      folder: folder,
      folders: theme.folders,
    ),
  );
  if (about == null || !context.mounted) return;
  final done = await runAdmin(
    context,
    session,
    (admin) => admin.addThemeFiles(
      course: course,
      year: year,
      theme: theme.id,
      files: [for (final file in chosen) file.path],
      title: about.title,
      source: about.source,
      folder: about.folder,
    ),
    repo: theme.repo,
    done: chosen.length == 1
        ? tr('Archivo guardado en el tema.')
        : tr('{0} archivos guardados en el tema.', [chosen.length]),
  );
  if (done) await session.reloadCatalogue();
}

String _stem(String name) {
  final dot = name.lastIndexOf('.');
  return dot <= 0 ? name : name.substring(0, dot);
}

class ThemeFilesList extends StatefulWidget {
  const ThemeFilesList({
    super.key,
    required this.session,
    required this.course,
    required this.year,
    required this.theme,
  });

  final Session session;
  final String course;
  final String year;
  final CourseTheme theme;

  @override
  State<ThemeFilesList> createState() => _ThemeFilesListState();
}

class _ThemeFilesListState extends State<ThemeFilesList> {
  /// Las que están abiertas. Empiezan cerradas: una carpeta existe para no
  /// ver diecisiete láminas cuando se busca otra cosa.
  final Set<String> _unfolded = {};

  Session get session => widget.session;
  String get course => widget.course;
  String get year => widget.year;
  CourseTheme get theme => widget.theme;

  @override
  Widget build(BuildContext context) {
    if (theme.files.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 4),
          child: Text(
            tr('Archivos'),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: context.palette.muted,
            ),
          ),
        ),
        for (final folder in theme.folders) ...[
          _folder(context, folder),
          if (_unfolded.contains(folder))
            for (final file in theme.files)
              if (file.folder == folder) _tile(context, file, indent: 24),
        ],
        for (final file in theme.files)
          if (file.folder.isEmpty) _tile(context, file),
      ],
    );
  }

  Widget _folder(BuildContext context, String folder) {
    final open = _unfolded.contains(folder);
    final inside = [
      for (final file in theme.files)
        if (file.folder == folder) file,
    ];
    // Con dos repositorios, la carpeta puede tener archivos de los dos, y
    // renombrarla en uno la partiría: solo cuando es de uno.
    final repos = {for (final file in inside) file.repo};
    final canRename = repos.length == 1 && session.canWriteIn(repos.single);
    final canAdd = session.canWriteIn(theme.repo);
    return InkWell(
      key: Key('theme-folder-${theme.id}-$folder'),
      onTap: () => setState(
        () => open ? _unfolded.remove(folder) : _unfolded.add(folder),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 3, 6, 3),
        child: Row(
          children: [
            Icon(
              open ? Icons.folder_open_outlined : Icons.folder_outlined,
              size: 17,
              color: context.palette.muted,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                folder,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            if (inside.any((file) => file.missing)) ...[
              Icon(Icons.error_outline, size: 15, color: context.palette.ex),
              const SizedBox(width: 6),
            ],
            Text(
              inside.length == 1
                  ? tr('1 archivo')
                  : tr('{0} archivos', [inside.length]),
              style: TextStyle(fontSize: 11.5, color: context.palette.muted),
            ),
            Icon(
              open ? Icons.expand_less : Icons.expand_more,
              size: 17,
              color: context.palette.muted,
            ),
            if (canAdd || canRename)
              PopupMenuButton<VoidCallback>(
                key: Key('theme-folder-menu-${theme.id}-$folder'),
                tooltip: tr('Qué hacer con esta carpeta'),
                icon: const Icon(Icons.more_vert, size: 17),
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  if (canAdd)
                    PopupMenuItem(
                      value: () => unawaited(
                        addThemeFiles(
                          context,
                          session,
                          course: course,
                          year: year,
                          theme: theme,
                          folder: folder,
                        ),
                      ),
                      child: Text(tr('Guardar archivos aquí')),
                    ),
                  if (canRename) ...[
                    PopupMenuItem(
                      value: () => unawaited(
                        _renameFolder(context, folder, repos.single),
                      ),
                      child: Text(tr('Cambiar el nombre de la carpeta')),
                    ),
                    PopupMenuItem(
                      value: () => unawaited(
                        _moveFolder(context, folder, '', repos.single),
                      ),
                      child: Text(tr('Deshacer la carpeta')),
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _renameFolder(
    BuildContext context,
    String folder,
    String repo,
  ) async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _FolderNameDialog(name: folder),
    );
    if (name == null || name == folder || !context.mounted) return;
    await _moveFolder(context, folder, name, repo);
  }

  Future<void> _moveFolder(
    BuildContext context,
    String from,
    String to,
    String repo,
  ) async {
    final done = await runAdmin(
      context,
      session,
      (admin) => admin.renameThemeFolder(
        course: course,
        year: year,
        theme: theme.id,
        from: from,
        to: to,
      ),
      repo: repo,
      done: to.isEmpty
          ? tr('Carpeta deshecha: sus archivos siguen en el tema.')
          : tr('Carpeta cambiada.'),
    );
    if (!done) return;
    if (mounted && _unfolded.remove(from) && to.isNotEmpty) _unfolded.add(to);
    await session.reloadCatalogue();
  }

  Widget _tile(BuildContext context, ThemeFile file, {double indent = 0}) {
    final muted = TextStyle(fontSize: 11.5, color: context.palette.muted);
    final canWrite = session.canWriteIn(file.repo);
    final canOpen = !file.missing && session.pathOf(file.repo) != null;
    return InkWell(
      key: Key('theme-file-${file.path}'),
      onTap: canOpen ? () => unawaited(_open(context, file)) : null,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16 + indent, 3, 6, 3),
        child: Row(
          children: [
            Icon(
              file.missing ? Icons.error_outline : fileIcon(file.extension),
              size: 17,
              color: file.missing ? context.palette.ex : context.palette.muted,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    file.title,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
                  if (file.source.isNotEmpty)
                    Text(
                      file.source,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              file.missing
                  ? tr('no está en el repositorio')
                  : [
                      if (file.extension.isNotEmpty)
                        file.extension.toUpperCase(),
                      fileSize(file.bytes!),
                    ].join(' · '),
              style: muted,
            ),
            PopupMenuButton<VoidCallback>(
              key: Key('theme-file-menu-${file.path}'),
              tooltip: tr('Qué hacer con este archivo'),
              icon: const Icon(Icons.more_vert, size: 17),
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                if (canOpen && !file.runs)
                  PopupMenuItem(
                    value: () => unawaited(_open(context, file)),
                    child: Text(tr('Abrir')),
                  ),
                if (canOpen)
                  PopupMenuItem(
                    value: () => unawaited(_open(context, file, reveal: true)),
                    child: Text(const FileManager().revealLabel),
                  ),
                if (canWrite) ...[
                  PopupMenuItem(
                    value: () => unawaited(_edit(context, file)),
                    child: Text(tr('Cambiar nombre, carpeta y procedencia')),
                  ),
                  PopupMenuItem(
                    value: () => unawaited(_remove(context, file)),
                    child: Text(tr('Quitar del tema')),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _open(
    BuildContext context,
    ThemeFile file, {
    bool reveal = false,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final root = session.compileRootOf(file.repo);
    final compiler = session.compiler(repo: file.repo);
    if (root == null || compiler == null) return;
    try {
      final path = '$root/${file.path}';
      if (reveal || file.runs) {
        await compiler.reveal(path);
      } else {
        await compiler.open(path);
      }
    } catch (error) {
      showProblemIn(messenger, error);
    }
  }

  Future<void> _edit(BuildContext context, ThemeFile file) async {
    final about = await showDialog<ThemeFileDetails>(
      context: context,
      builder: (context) => ThemeFileDialog(
        heading: tr('Cambiar nombre, carpeta y procedencia'),
        title: file.title,
        source: file.source,
        folder: file.folder,
        folders: theme.folders,
      ),
    );
    if (about == null || !context.mounted) return;
    final done = await runAdmin(
      context,
      session,
      (admin) => admin.editThemeFile(
        course: course,
        year: year,
        theme: theme.id,
        path: file.path,
        title: about.title,
        source: about.source,
        folder: about.folder,
      ),
      repo: file.repo,
      done: tr('Archivo cambiado.'),
    );
    if (done) await session.reloadCatalogue();
  }

  Future<void> _remove(BuildContext context, ThemeFile file) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('¿Quitar «{0}» del tema?', [file.title])),
        content: Text(
          tr(
            'Si ningún otro tema lo usa, se borra también del repositorio. '
            'Queda en el historial.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('Cancelar')),
          ),
          FilledButton(
            key: const Key('confirm-remove-theme-file'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('Quitar')),
          ),
        ],
      ),
    );
    if (sure != true || !context.mounted) return;
    final done = await runAdmin(
      context,
      session,
      (admin) => admin.removeThemeFile(
        course: course,
        year: year,
        theme: theme.id,
        path: file.path,
      ),
      repo: file.repo,
      done: tr('Archivo quitado del tema.'),
    );
    if (done) await session.reloadCatalogue();
  }
}

class ThemeFileDetails {
  const ThemeFileDetails({
    required this.title,
    required this.source,
    required this.folder,
  });
  final String title;
  final String source;

  /// La carpeta del tema, o vacía para dejarlo suelto.
  final String folder;
}

/// Cómo se enseña un archivo y de quién es.
class ThemeFileDialog extends StatefulWidget {
  const ThemeFileDialog({
    super.key,
    required this.heading,
    this.title,
    this.source = '',
    this.folder = '',
    this.folders = const [],
  });

  final String heading;

  /// Null cuando son varios a la vez: cada uno se queda con su nombre.
  final String? title;
  final String source;
  final String folder;

  /// Las que ya hay en el tema, para elegir una sin volver a escribirla.
  final List<String> folders;

  @override
  State<ThemeFileDialog> createState() => _ThemeFileDialogState();
}

class _ThemeFileDialogState extends State<ThemeFileDialog> {
  late final TextEditingController _title = TextEditingController(
    text: widget.title ?? '',
  );
  late final TextEditingController _source = TextEditingController(
    text: widget.source,
  );
  late final TextEditingController _folder = TextEditingController(
    text: widget.folder,
  );

  @override
  void dispose() {
    _title.dispose();
    _source.dispose();
    _folder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.heading),
    content: SizedBox(
      width: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.title != null) ...[
            TextField(
              key: const Key('theme-file-title'),
              controller: _title,
              autofocus: true,
              decoration: InputDecoration(labelText: tr('Cómo se llama')),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
          ],
          TextField(
            key: const Key('theme-file-source'),
            controller: _source,
            decoration: InputDecoration(
              labelText: tr('De quién es'),
              helperText: tr('Autor o dirección. En blanco si es tuyo.'),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('theme-file-folder'),
            controller: _folder,
            decoration: InputDecoration(
              labelText: tr('En qué carpeta'),
              helperText: tr('Si no existe, se crea. En blanco, suelto.'),
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (widget.folders.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final folder in widget.folders)
                  ChoiceChip(
                    label: Text(folder),
                    selected: _folder.text.trim() == folder,
                    onSelected: (on) =>
                        setState(() => _folder.text = on ? folder : ''),
                  ),
              ],
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(tr('Cancelar')),
      ),
      FilledButton(
        key: const Key('confirm-theme-file'),
        onPressed: widget.title != null && _title.text.trim().isEmpty
            ? null
            : () => Navigator.of(context).pop(
                ThemeFileDetails(
                  title: _title.text.trim(),
                  source: _source.text.trim(),
                  folder: _folder.text.trim(),
                ),
              ),
        child: Text(tr('Guardar')),
      ),
    ],
  );
}

class _FolderNameDialog extends StatefulWidget {
  const _FolderNameDialog({required this.name});
  final String name;

  @override
  State<_FolderNameDialog> createState() => _FolderNameDialogState();
}

class _FolderNameDialogState extends State<_FolderNameDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.name,
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Cambiar el nombre de la carpeta')),
    content: SizedBox(
      width: 380,
      child: TextField(
        key: const Key('theme-folder-name'),
        controller: _name,
        autofocus: true,
        decoration: InputDecoration(labelText: tr('Cómo se llama')),
        onChanged: (_) => setState(() {}),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(tr('Cancelar')),
      ),
      FilledButton(
        key: const Key('confirm-theme-folder'),
        onPressed: _name.text.trim().isEmpty
            ? null
            : () => Navigator.of(context).pop(_name.text.trim()),
        child: Text(tr('Guardar')),
      ),
    ],
  );
}
