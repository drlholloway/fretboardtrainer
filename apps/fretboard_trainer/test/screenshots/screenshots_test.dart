// Renders every screen at iPhone size with a real font and writes PNGs to
// docs/screenshots. Run with `just screenshots` (sets SCREENSHOTS=1 and
// --update-goldens); skipped otherwise because the output depends on the
// fonts installed on the machine.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fretboard_theory/fretboard_theory.dart';
import 'package:fretboard_trainer/app/theme.dart';
import 'package:fretboard_trainer/features/learn/lesson_screen.dart';
import 'package:fretboard_trainer/features/splash/splash.dart';
import 'package:fretboard_trainer/main.dart';
import 'package:fretboard_trainer/widgets/drill_runner.dart';
import 'package:fretboard_trainer/widgets/question_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _fonts = [
  '/System/Library/Fonts/Supplemental/Arial.ttf',
  '/System/Library/Fonts/Supplemental/Arial Bold.ttf',
  '/System/Library/Fonts/Supplemental/Arial Unicode.ttf',
];

Future<void> _loadFonts() async {
  final loader = FontLoader('Roboto');
  for (final f in _fonts) {
    final file = File(f);
    if (file.existsSync()) {
      loader.addFont(
        Future.value(ByteData.sublistView(file.readAsBytesSync())),
      );
    }
  }
  await loader.load();

  // Material icons live in the Flutter SDK cache next to the test runner.
  final exe = Platform.resolvedExecutable;
  final at = exe.indexOf('/bin/cache/');
  if (at < 0) return;
  final icons = File(
    '${exe.substring(0, at)}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (icons.existsSync()) {
    final il = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
    await il.load();
  }
}

void main() {
  final enabled = Platform.environment.containsKey('SCREENSHOTS');

  setUpAll(_loadFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> phone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await tester.pumpAndSettle();
    // Widget tests never decode images on their own; do it for the icon.
    final images = find.byType(Image).evaluate().toList();
    if (images.isNotEmpty) {
      await tester.runAsync(() async {
        for (final e in images) {
          await precacheImage((e.widget as Image).image, e);
        }
      });
      await tester.pumpAndSettle();
    }
    await expectLater(
      find.byType(MaterialApp).first,
      matchesGoldenFile('../../../../docs/screenshots/$name.png'),
    );
  }

  Widget wrap(Widget child, {ThemeMode mode = ThemeMode.light}) =>
      ProviderScope(
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: mode,
          home: Scaffold(
            appBar: AppBar(title: const Text('Drill')),
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: child,
            ),
          ),
        ),
      );

  testWidgets('app screens', (tester) async {
    await phone(tester);
    await tester.pumpWidget(const ProviderScope(child: FretboardTrainerApp()));
    await shot(tester, 'learn');
    await tester.tap(find.byIcon(Icons.bolt_outlined));
    await shot(tester, 'drill');
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await shot(tester, 'settings');
    await tester.tap(find.byIcon(Icons.school_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await shot(tester, 'lesson-teach');
    await tester.tap(find.text('Start questions'));
    await shot(tester, 'lesson-question');
  }, skip: !enabled);

  testWidgets('question types', (tester) async {
    await phone(tester);
    final guitar = Instrument.standard(InstrumentKind.guitar);
    Question pick(DrillMode m, int seed) => DrillGenerator(
      DrillConfig(instrument: guitar, modes: {m}),
      seed: seed,
    ).next();
    final cases = {
      'q-fret-to-note': (pick(DrillMode.fretToNote, 5), null),
      'q-note-to-fret': (pick(DrillMode.noteToFret, 6), null),
      'q-chord-to-name': (pick(DrillMode.chordToName, 7), null),
      'q-name-to-chord': (pick(DrillMode.nameToChord, 8), null),
      'q-octave': (pick(DrillMode.octave, 10), null),
      'q-wrong-answer': (pick(DrillMode.fretToNote, 9), 0),
    };
    for (final e in cases.entries) {
      final (q, sel) = e.value;
      final selected = sel == null ? null : (q.isCorrect(0) ? 1 : 0);
      await tester.pumpWidget(
        wrap(
          QuestionView(
            question: q,
            selected: selected,
            onSelect: (_) {},
            accidentals: Accidentals.sharps,
          ),
          mode: e.key == 'q-name-to-chord' ? ThemeMode.dark : ThemeMode.light,
        ),
      );
      await shot(tester, e.key);
    }
  }, skip: !enabled);

  testWidgets('teach cards', (tester) async {
    await phone(tester);
    final c = Curriculum(InstrumentKind.guitar, 6);
    final barre = c.lessonById('g6-barre-e')!;
    final card = barre.teach().first;
    await tester.pumpWidget(
      wrap(TeachCardView(card: card, instrument: barre.instrument)),
    );
    await shot(tester, 'teach-barre');
    final bass = Curriculum(
      InstrumentKind.bass,
      4,
    ).lessonById('b4-fretboard-b')!;
    await tester.pumpWidget(
      wrap(
        TeachCardView(card: bass.teach().first, instrument: bass.instrument),
      ),
    );
    await shot(tester, 'teach-bass-fretboard');
  }, skip: !enabled);

  testWidgets('wiki: progress, bass, results', (tester) async {
    await phone(tester);

    // A learner two thirds of the way through the guitar path.
    final c = Curriculum(InstrumentKind.guitar, 6);
    final done = c
        .lessonsIn(Track.fretboard)
        .takeWhile((l) => !l.unitId.endsWith('-open'))
        .toList();
    SharedPreferences.setMockInitialValues({
      'progress': jsonEncode({
        for (final l in done)
          l.id: {'attempts': 1, 'bestScore': 0.9, 'completed': true},
      }),
    });
    await tester.pumpWidget(const ProviderScope(child: FretboardTrainerApp()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Open chords'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await shot(tester, 'wiki-learn-progress');

    // Lesson results, passed and not.
    final lesson = c.lessonById('g6-string0-c')!;
    final next = c.lessonById('g6-string0-test')!;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            appBar: AppBar(title: Text(lesson.title)),
            body: LessonResultView(
              lesson: lesson,
              result: const DrillResult(
                correct: 9,
                total: 10,
                misses: ['The low E string at fret 6 is A♯.'],
              ),
              passed: true,
              next: next,
              onRetry: () {},
              onReview: () {},
            ),
          ),
        ),
      ),
    );
    await shot(tester, 'wiki-lesson-passed');
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            appBar: AppBar(title: Text(lesson.title)),
            body: LessonResultView(
              lesson: lesson,
              result: const DrillResult(
                correct: 5,
                total: 10,
                misses: [
                  'The low E string at fret 6 is A♯.',
                  'The low E string at fret 8 is C.',
                  'D♯ is the low E string at fret 11.',
                ],
              ),
              passed: false,
              next: null,
              onRetry: () {},
              onReview: () {},
            ),
          ),
        ),
      ),
    );
    await shot(tester, 'wiki-lesson-failed');

    // Octave shape teach card.
    final oct = c.lessonById('g6-octaves-a')!;
    await tester.pumpWidget(
      wrap(TeachCardView(card: oct.teach().first, instrument: oct.instrument)),
    );
    await shot(tester, 'wiki-teach-octave');

    // Power chord teach card.
    final power = c.lessonById('g6-power-a')!;
    await tester.pumpWidget(
      wrap(TeachCardView(card: power.teach()[2], instrument: power.instrument)),
    );
    await shot(tester, 'wiki-teach-power');
  }, skip: !enabled);

  testWidgets('wiki: bass in drop D', (tester) async {
    await phone(tester);
    SharedPreferences.setMockInitialValues({
      'kind': 'bass',
      'tuningId': 'dropdb4',
      'drillModes': ['fretToNote', 'chordToName'],
    });
    await tester.pumpWidget(const ProviderScope(child: FretboardTrainerApp()));
    await tester.pumpAndSettle();
    await shot(tester, 'wiki-learn-bass');
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await shot(tester, 'wiki-settings-bass-dropd');
    await tester.tap(find.byIcon(Icons.bolt_outlined));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Start'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('Start')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await shot(tester, 'wiki-drill-bass');
  }, skip: !enabled);

  testWidgets('splash scenes', (tester) async {
    await phone(tester);
    for (final s in sightings) {
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.dark),
          home: SplashView(sighting: s),
        ),
      );
      await shot(tester, 'splash-${s.asset}');
    }
  }, skip: !enabled);

  testWidgets('stats', (tester) async {
    await phone(tester);
    // A learner a couple of weeks in: the low strings and first frets are
    // solid, the high frets and the B string less so.
    final guitar = Instrument.standard(InstrumentKind.guitar);
    final rnd = Random(7);
    final now = DateTime.now();
    var book = const StatsBook();
    for (var day = 4; day >= 0; day--) {
      final at = now.subtract(Duration(days: day));
      for (var s = 0; s < 6; s++) {
        for (var f = 0; f <= 12; f++) {
          if (s >= 3 && f > 7 && day > 1) continue;
          final skill = 0.97 - s * 0.05 - f * 0.025 - (s == 4 ? 0.12 : 0);
          final p = FretPosition(s, f);
          final q = FretToNoteQuestion(
            instrument: guitar,
            position: p,
            choices: [guitar.pitchAt(p)],
            correctIndex: 0,
          );
          book = book.record(
            guitar,
            q,
            correct: rnd.nextDouble() < skill,
            time: Duration(milliseconds: 900 + s * 500 + f * 250),
            at: at,
            answerStreak: 14,
          );
        }
      }
    }
    SharedPreferences.setMockInitialValues({
      'stats': jsonEncode(book.toJson()),
    });
    await tester.pumpWidget(const ProviderScope(child: FretboardTrainerApp()));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.insights_outlined));
    await shot(tester, 'stats');
    await tester.tap(find.text('How fast'));
    await shot(tester, 'wiki-stats-speed');
  }, skip: !enabled);

  testWidgets('ear path', (tester) async {
    await phone(tester);
    SharedPreferences.setMockInitialValues({'learnTrack': 'ear'});
    await tester.pumpWidget(const ProviderScope(child: FretboardTrainerApp()));
    await shot(tester, 'ear-learn');
    await tester.tap(find.text('Continue'));
    await shot(tester, 'ear-teach');
    await tester.tap(find.text('Start questions'));
    await shot(tester, 'ear-question');
    await tester.tap(find.byKey(const ValueKey('choice0')));
    await tester.pump();
    await shot(tester, 'ear-answered');

    Future<void> open(String title) async {
      await tester.pumpWidget(const SizedBox());
      SharedPreferences.setMockInitialValues({
        'learnTrack': 'ear',
        'unlockAll': true,
      });
      await tester.pumpWidget(
        const ProviderScope(child: FretboardTrainerApp()),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(title),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(find.text(title)),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }

    await open('The low E string, frets 0–5');
    await shot(tester, 'ear-find-teach');
    await tester.tap(find.text('Start questions'));
    await shot(tester, 'ear-find');

    await open('Add the fourth');
    await tester.tap(find.text('Skip'));
    await shot(tester, 'ear-interval');
  }, skip: !enabled);

  testWidgets('every place', (tester) async {
    await phone(tester);
    Future<void> open(String title, {String track = 'fretboard'}) async {
      await tester.pumpWidget(const SizedBox());
      SharedPreferences.setMockInitialValues({
        'unlockAll': true,
        'learnTrack': track,
      });
      await tester.pumpWidget(
        const ProviderScope(child: FretboardTrainerApp()),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(title),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(find.text(title)),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }

    Question current() =>
        tester.widget<QuestionView>(find.byType(QuestionView)).question;
    Future<void> pick(int i) async {
      await tester.ensureVisible(find.byKey(ValueKey('choice$i')));
      await tester.tap(find.byKey(ValueKey('choice$i')));
      await tester.pump();
    }

    await open('Every place test');
    await shot(tester, 'every-place');
    // One right place and one wrong one, then Check: the reveal.
    final q = current();
    await pick(q.correctIndices.first);
    await pick(
      [
        for (var i = 0; i < q.choiceCount; i++)
          if (!q.isCorrect(i)) i,
      ].first,
    );
    await shot(tester, 'every-place-picked');
    await tester.tap(find.byKey(const ValueKey('check')));
    await tester.pump();
    await shot(tester, 'every-place-revealed');

    await open('Every place by ear test', track: 'ear');
    await shot(tester, 'ear-every-place');
  }, skip: !enabled);
}
