import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/browse/browse_page.dart';
import '../features/detail/detail_page.dart';
import '../features/discover/discover_page.dart';
import '../features/manga/manga_detail_page.dart';
import '../features/manga/manga_reader_page.dart';
import '../features/player/player_page.dart';
import '../features/settings/settings_page.dart';
import '../features/shelf/shelf_page.dart';
import '../protocols/maccms/maccms_client.dart';
import 'app_shell.dart';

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
        builder: (context, state) => DetailPage(
          sourceKey: state.pathParameters['sourceKey']!,
          vodId: state.pathParameters['vodId']!,
          alternatives: state.extra is List<VodSummary>
              ? state.extra! as List<VodSummary>
              : const [],
          resume: state.uri.queryParameters['resume'] == '1',
        ),
      ),
      GoRoute(
        path: '/player',
        builder: (context, state) =>
            PlayerPage(args: state.extra as PlayerLaunchArgs?),
      ),
      GoRoute(
        path: '/manga/detail/:sourceKey/:mangaId',
        builder: (context, state) => MangaDetailPage(
          sourceKey: state.pathParameters['sourceKey']!,
          mangaId: state.pathParameters['mangaId']!,
        ),
      ),
      GoRoute(
        path: '/manga/read',
        builder: (context, state) =>
            MangaReaderPage(args: state.extra as MangaReaderLaunchArgs?),
      ),
    ],
  );
}
