/// Los archivos de un tema: qué se enseña, de qué repositorio es cada uno y
/// qué no se abre con un clic.
@TestOn('vm')
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:didacta_app/data/preferences.dart';
import 'package:didacta_app/model/catalogue.dart';
import 'package:didacta_app/state/session.dart';
import 'package:didacta_app/ui/theme.dart';
import 'package:didacta_app/ui/theme_files.dart';
import 'package:didacta_app/ui/year_page.dart';

import 'fixture.dart';

CourseYear year(String repo, List<Map<String, dynamic>> files) =>
    CourseYear.fromJson({
      'year': '2025-2026',
      'themes': [
        {
          'id': 'tema-1',
          'title': const {'es': 'Teselados'},
          'files': files,
        },
      ],
    }, repo: repo);

void main() {
  test('dos repositorios con el mismo tema suman sus archivos', () {
    final merged =
        year('a', [
          {'path': 'files/a.pdf', 'bytes': 1},
        ]).mergedWith(
          year('b', [
            {'path': 'files/b.pdf', 'bytes': 1},
          ]),
          [],
        );
    expect(
      [for (final file in merged.themes.single.files) (file.path, file.repo)],
      [('files/a.pdf', 'a'), ('files/b.pdf', 'b')],
    );
    // Y apagar uno se lleva solo los suyos.
    expect(merged.without({'b'})!.themes.single.files.single.repo, 'a');
  });

  test('un índice de antes, sin archivos, se lee igual', () {
    final theme = CourseTheme.fromJson(const {'id': 'tema-1'});
    expect(theme.files, isEmpty);
  });

  test('lo que se ejecutaría no se abre', () {
    bool runs(String path) => ThemeFile(path: path, bytes: 1).runs;
    expect(runs('files/a.command'), isTrue);
    expect(runs('files/a.JAR'), isTrue);
    expect(runs('files/sin-extension'), isTrue);
    expect(runs('files/a.pdf'), isFalse);
    expect(runs('files/a.mp4'), isFalse);
  });

  test('el tamaño se lee', () {
    expect(fileSize(12), '12 B');
    expect(fileSize(2048), '2 KB');
    expect(fileSize(3 * 1024 * 1024 ~/ 2), '1.5 MB');
    expect(fileSize(68 * 1024 * 1024), '68 MB');
  });

  testWidgets('salen en su tema, con su procedencia, y el que falta se dice', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final catalogue = catalogueWith(
      defaultUnits(),
      courses: [
        {
          'id': 'am-iii',
          'title': const {'es': 'Análisis Matemático III'},
          'language': 'es',
          'years': {
            '2025-2026': {
              'year': '2025-2026',
              'language': 'es',
              'themes': const [
                {
                  'id': 'tema-1',
                  'title': {'es': 'Teselados'},
                  'files': [
                    {
                      'path': 'files/g/grupos.pdf',
                      'title': 'Los 17 grupos',
                      'source': 'Una autora',
                      'bytes': 2048,
                    },
                    {'path': 'files/g/perdido.mp4', 'bytes': null},
                    {
                      'path': 'files/g/p1.pdf',
                      'title': 'Lámina p1',
                      'folder': 'Láminas',
                      'bytes': 1024,
                    },
                  ],
                },
              ],
              'documents': const <Map<String, dynamic>>[],
            },
          },
        },
      ],
    );
    final session = FakeSession(
      gatewayOverride: FakeGateway(
        files: {
          'courses/am-iii/2025-2026/year.yaml':
              'course: am-iii\nyear: 2025-2026\nlanguage: es\n\ndocuments:\n',
        },
      ),
      catalogue: catalogue,
      preferencesOverride: MemoryPreferences(),
    );
    await session.primeForTest(catalogue);
    await session.useCloneForTest('/tmp/didacta-test');
    await tester.pumpWidget(
      ChangeNotifierProvider<Session>.value(
        value: session,
        child: MaterialApp(
          theme: didactaTheme(),
          home: const Scaffold(
            body: YearPage(courseId: 'am-iii', year: '2025-2026'),
          ),
        ),
      ),
    );
    for (var i = 0; i < 10; i += 1) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    expect(find.text('0 documentos · 3 archivos'), findsOneWidget);
    expect(find.text('Los 17 grupos'), findsOneWidget);
    expect(find.text('Una autora'), findsOneWidget);
    expect(find.text('PDF · 2 KB'), findsOneWidget);
    expect(find.text('perdido.mp4'), findsOneWidget);
    expect(find.text('no está en el repositorio'), findsOneWidget);
    expect(find.byKey(const Key('add-files-tema-1')), findsOneWidget);

    // La carpeta sale cerrada, y se abre con un clic.
    expect(find.text('Láminas'), findsOneWidget);
    expect(find.text('Lámina p1'), findsNothing);
    await tester.tap(find.byKey(const Key('theme-folder-tema-1-Láminas')));
    await tester.pumpAndSettle();
    expect(find.text('Lámina p1'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('theme-file-menu-files/g/grupos.pdf')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cambiar nombre, carpeta y procedencia'), findsOneWidget);
    expect(find.text('Quitar del tema'), findsOneWidget);
  });
}
