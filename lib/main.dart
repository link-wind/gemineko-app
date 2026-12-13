import 'package:material_ui/material_ui.dart';

import 'app/app_shell.dart';
import 'app/theme.dart';

void main() {
  runApp(const GemiNekoApp());
}

class GemiNekoApp extends StatefulWidget {
  const GemiNekoApp({super.key});

  @override
  State<GemiNekoApp> createState() => _GemiNekoAppState();
}

class _GemiNekoAppState extends State<GemiNekoApp> {
  bool _isDark = true;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GemiNeko',
      debugShowCheckedModeBanner: false,
      theme: GemiNekoTheme.light(),
      darkTheme: GemiNekoTheme.dark(),
      themeMode: _isDark ? ThemeMode.dark : ThemeMode.light,
      home: GemiNekoShell(
        isDark: _isDark,
        onToggleTheme: () => setState(() => _isDark = !_isDark),
      ),
    );
  }
}
