import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fretboard_theory/fretboard_theory.dart';
import 'package:go_router/go_router.dart';

import '../features/drill/drill_run_screen.dart';
import '../features/drill/drill_screen.dart';
import '../features/learn/learn_screen.dart';
import '../features/learn/lesson_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/shell/app_shell.dart';
import '../features/stats/stats_screen.dart';

/// Debug builds can be launched straight onto a screen, which is how the
/// screenshots in `docs/` are taken (`FRETBOARD_ROUTE=/lesson/g6-string0-a`).
String? launchRoute() {
  if (!kDebugMode) return null;
  try {
    return Platform.environment['FRETBOARD_ROUTE'];
  } catch (_) {
    return null;
  }
}

/// The shell's pages have no Scaffold of their own, and the page transition
/// paints an opaque background over the shell's. A transparent Material on
/// each page keeps list tiles' ink and highlights above that background.
Widget _page(Widget screen) =>
    Material(type: MaterialType.transparency, child: screen);

/// One router per app instance (a global would keep its location across
/// widget tests).
GoRouter createRouter() => GoRouter(
  initialLocation: launchRoute() ?? '/learn',
  routes: [
    ShellRoute(
      builder: (context, state, child) => AppShell(child: child),
      routes: [
        GoRoute(path: '/learn', builder: (c, s) => _page(const LearnScreen())),
        GoRoute(path: '/drill', builder: (c, s) => _page(const DrillScreen())),
        GoRoute(path: '/stats', builder: (c, s) => _page(const StatsScreen())),
        GoRoute(
          path: '/settings',
          builder: (c, s) => _page(const SettingsScreen()),
        ),
      ],
    ),
    // Full-screen flows sit outside the shell so the tab bar goes away.
    GoRoute(
      path: '/lesson/:id',
      pageBuilder: (c, s) {
        final id = s.pathParameters['id']!;
        // Keyed by lesson so "Next lesson" gets a fresh screen rather than
        // the previous lesson's state.
        return MaterialPage(
          key: ValueKey('lesson-$id'),
          fullscreenDialog: true,
          child: LessonScreen(key: ValueKey(id), lessonId: id),
        );
      },
    ),
    GoRoute(
      path: '/drill/run',
      pageBuilder: (c, s) {
        final q = s.uri.queryParameters;
        return MaterialPage(
          fullscreenDialog: true,
          child: DrillRunScreen(
            modes: q['modes'] == null
                ? null
                : {
                    for (final m in q['modes']!.split(','))
                      DrillMode.values.byName(m),
                  },
          ),
        );
      },
    ),
  ],
);
