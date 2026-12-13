import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/browse/browse_page.dart';
import '../features/discover/discover_page.dart';
import '../features/player/player_page.dart';
import '../features/settings/settings_page.dart';
import '../features/shelf/shelf_page.dart';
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
      GoRoute(path: '/player', builder: (context, state) => const PlayerPage()),
    ],
  );
}
