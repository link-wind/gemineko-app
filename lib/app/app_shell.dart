import 'package:material_ui/material_ui.dart';

import '../protocols/maccms/subscription_parser.dart';

/// Android (<840px BottomNavigationBar) 与 macOS (≥840px NavigationRail) 自适应主壳。
class GemiNekoShell extends StatefulWidget {
  const GemiNekoShell({
    super.key,
    required this.isDark,
    required this.onToggleTheme,
  });

  final bool isDark;
  final VoidCallback onToggleTheme;

  @override
  State<GemiNekoShell> createState() => _GemiNekoShellState();
}

class _GemiNekoShellState extends State<GemiNekoShell> {
  static const double _wideBreakpoint = 840;

  int _tabIndex = 0;
  List<ParsedSourceSite> _importedSources = const <ParsedSourceSite>[];

  static const List<_NavItem> _navItems = <_NavItem>[
    _NavItem(label: '发现', icon: Icons.explore_outlined, selectedIcon: Icons.explore),
    _NavItem(label: '索引', icon: Icons.grid_view_outlined, selectedIcon: Icons.grid_view),
    _NavItem(label: '收藏', icon: Icons.bookmark_border, selectedIcon: Icons.bookmark),
    _NavItem(label: '片源与设置', icon: Icons.tune_outlined, selectedIcon: Icons.tune),
  ];

  void _handleImportResult(List<ParsedSourceSite> sites) {
    setState(() {
      _importedSources = sites;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool isWide = MediaQuery.sizeOf(context).width >= _wideBreakpoint;
    final Widget body = switch (_tabIndex) {
      0 => _DiscoveryPlaceholder(
          sourceCount: _importedSources.length,
          onOpenSourceTab: () => setState(() => _tabIndex = 3),
        ),
      1 => _EmptySectionView(
          icon: Icons.grid_view_outlined,
          title: '片库索引',
          subtitle: _importedSources.isEmpty
              ? '请先在「片源与设置」中导入您的外部片源配置，软件本身不内置任何源。'
              : '已识别 ${_importedSources.length} 个外部片源，M1 阶段接入 MacCMS 索引与筛选。',
        ),
      2 => const _EmptySectionView(
          icon: Icons.bookmark_border,
          title: '收藏与继续观看',
          subtitle: 'M1 阶段将接入本地 SQLite（Drift）持久化收藏、续播与观看历史。',
        ),
      _ => _SourceImportView(
          sources: _importedSources,
          onImported: _handleImportResult,
        ),
    };

    final AppBar appBar = AppBar(
      title: const Text('GemiNeko'),
      actions: <Widget>[
        IconButton(
          tooltip: widget.isDark ? '切换浅色主题' : '切换深色主题',
          onPressed: widget.onToggleTheme,
          icon: Icon(widget.isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
        ),
      ],
    );

    if (isWide) {
      return Scaffold(
        appBar: appBar,
        body: Row(
          children: <Widget>[
            NavigationRail(
              selectedIndex: _tabIndex,
              extended: MediaQuery.sizeOf(context).width >= 1120,
              onDestinationSelected: (int idx) => setState(() => _tabIndex = idx),
              destinations: _navItems
                  .map(
                    (_NavItem item) => NavigationRailDestination(
                      icon: Icon(item.icon),
                      selectedIcon: Icon(item.selectedIcon),
                      label: Text(item.label),
                    ),
                  )
                  .toList(),
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: appBar,
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (int idx) => setState(() => _tabIndex = idx),
        destinations: _navItems
            .map(
              (_NavItem item) => NavigationDestination(
                icon: Icon(item.icon),
                selectedIcon: Icon(item.selectedIcon),
                label: item.label,
              ),
            )
            .toList(),
      ),
    );
  }
}

class _NavItem {
  const _NavItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

class _DiscoveryPlaceholder extends StatelessWidget {
  const _DiscoveryPlaceholder({
    required this.sourceCount,
    required this.onOpenSourceTab,
  });

  final int sourceCount;
  final VoidCallback onOpenSourceTab;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Icon(Icons.movie_filter_outlined, size: 44),
                  const SizedBox(height: 12),
                  Text('零内置源 · 纯本地客户端', style: textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(
                    sourceCount == 0
                        ? '本软件不内置任何第三方影视或番剧源。请前往「片源与设置」粘贴您的 MoonTV / TVBox / Base58 订阅配置。'
                        : '当前已载入 $sourceCount 个外部片源，准备就绪。',
                    textAlign: TextAlign.center,
                    style: textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: onOpenSourceTab,
                    icon: const Icon(Icons.playlist_add),
                    label: Text(sourceCount == 0 ? '导入外部片源' : '管理已导入片源'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptySectionView extends StatelessWidget {
  const _EmptySectionView({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 42),
            const SizedBox(height: 12),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Text(subtitle, textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
  }
}

class _SourceImportView extends StatefulWidget {
  const _SourceImportView({
    required this.sources,
    required this.onImported,
  });

  final List<ParsedSourceSite> sources;
  final ValueChanged<List<ParsedSourceSite>> onImported;

  @override
  State<_SourceImportView> createState() => _SourceImportViewState();
}

class _SourceImportViewState extends State<_SourceImportView> {
  final TextEditingController _controller = TextEditingController();
  String? _statusMessage;
  bool _isError = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _parseAndImport() {
    try {
      final SubscriptionParseResult res =
          SubscriptionParser.parseRaw(_controller.text);
      widget.onImported(res.sites);
      setState(() {
        _isError = false;
        _statusMessage =
            '解析成功（格式：${res.format}）：有效 ${res.sites.length} 个，已忽略 ${res.rejected.length} 个。';
      });
    } on FormatException catch (e) {
      setState(() {
        _isError = true;
        _statusMessage = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: <Widget>[
        Text('片源导入（兼容 MoonTV / TVBox / LibreTV / Base58）',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        TextField(
          controller: _controller,
          maxLines: 6,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: '粘贴 config.json 或 Base58 订阅文本…',
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            FilledButton.icon(
              onPressed: _parseAndImport,
              icon: const Icon(Icons.check_circle_outline),
              label: const Text('解析并载入'),
            ),
            const SizedBox(width: 12),
            if (_statusMessage != null)
              Expanded(
                child: Text(
                  _statusMessage!,
                  style: TextStyle(
                    color: _isError
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 20),
        Text('当前已载入片源（${widget.sources.length}）',
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        if (widget.sources.isEmpty)
          const Text('尚未导入任何外部片源。')
        else
          ...widget.sources.map(
            (ParsedSourceSite s) => ListTile(
              dense: true,
              leading: const Icon(Icons.dns_outlined, size: 18),
              title: Text(s.name),
              subtitle: Text(s.apiUrl, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: Text(s.sourceKey),
            ),
          ),
      ],
    );
  }
}
