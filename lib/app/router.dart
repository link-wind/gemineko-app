import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/media_domain.dart';
import '../features/browse/browse_page.dart';
import '../features/detail/detail_page.dart';
import '../features/discover/discover_page.dart';
import '../features/manga/manga_detail_page.dart';
import '../features/manga/manga_reader_page.dart';
import '../features/player/player_page.dart';
import '../features/repository/rule_repositories_page.dart';
import '../features/settings/settings_page.dart';
import '../features/shelf/shelf_page.dart';
import '../protocols/maccms/maccms_client.dart';
import 'app_shell.dart';
import 'motion.dart';

Page<void> _expressivePage({
  required LocalKey key,
  required Widget child,
  bool immersive = false,
}) {
  return CustomTransitionPage<void>(
    key: key,
    child: child,
    transitionDuration: const Duration(milliseconds: 280),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    transitionsBuilder:
        (
          BuildContext context,
          Animation<double> animation,
          Animation<double> secondaryAnimation,
          Widget pageChild,
        ) {
          if (GemiNekoMotion.reduced(context)) return pageChild;
          final CurvedAnimation curved = CurvedAnimation(
            parent: animation,
            curve: GemiNekoMotion.smoothOut,
            reverseCurve: Curves.easeInCubic,
          );
          if (immersive) {
            return FadeTransition(
              opacity: curved,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.97, end: 1.0).animate(curved),
                child: pageChild,
              ),
            );
          }
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.03),
                end: Offset.zero,
              ).animate(curved),
              child: pageChild,
            ),
          );
        },
  );
}

GoRouter createGemiNekoRouter() {
  StatefulShellBranch branch(String path, Widget page) => StatefulShellBranch(
    routes: [GoRoute(path: path, builder: (context, state) => page)],
  );

  return GoRouter(
    initialLocation: '/discover',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) =>
            GemiNekoShell(navigationShell: shell),
        branches: [
          branch('/discover', const DiscoverPage()),
          branch('/browse', const BrowsePage()),
          branch('/shelf', const ShelfPage()),
          branch('/settings', const SettingsPage()),
        ],
      ),
      GoRoute(
        path: '/detail/:sourceKey/:vodId',
        pageBuilder: (context, state) => _expressivePage(
          key: state.pageKey,
          child: DetailPage(
            sourceKey: state.pathParameters['sourceKey']!,
            vodId: state.pathParameters['vodId']!,
            alternatives: state.extra is List<VodSummary>
                ? state.extra! as List<VodSummary>
                : const [],
            resume: state.uri.queryParameters['resume'] == '1',
            heroTag: state.uri.queryParameters['hero'],
            domain: parseMediaDomain(state.uri.queryParameters['domain']),
          ),
        ),
      ),
      GoRoute(
        path: '/player',
        pageBuilder: (context, state) => _expressivePage(
          key: state.pageKey,
          immersive: true,
          child: PlayerPage(args: state.extra as PlayerLaunchArgs?),
        ),
      ),
      GoRoute(
        path: '/manga/detail/:sourceKey/:mangaId',
        pageBuilder: (context, state) => _expressivePage(
          key: state.pageKey,
          child: MangaDetailPage(
            sourceKey: state.pathParameters['sourceKey']!,
            mangaId: state.pathParameters['mangaId']!,
            heroTag: state.uri.queryParameters['hero'],
          ),
        ),
      ),
      GoRoute(
        path: '/manga/read',
        pageBuilder: (context, state) => _expressivePage(
          key: state.pageKey,
          immersive: true,
          child: MangaReaderPage(args: state.extra as MangaReaderLaunchArgs?),
        ),
      ),
      GoRoute(
        path: '/repositories',
        pageBuilder: (context, state) => _expressivePage(
          key: state.pageKey,
          child: RuleRepositoriesPage(
            initialUrl: state.uri.queryParameters['url'],
          ),
        ),
      ),
    ],
  );
}
