import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../core/network/bounded_http.dart';
import '../../protocols/maccms/subscription_parser.dart';
import '../../protocols/repository/rule_repository.dart';
import '../../protocols/repository/rule_repository_client.dart';
import '../../shared/widgets/ambient_canvas.dart';
import '../../shared/widgets/gemi_surfaces.dart';
import '../../shared/widgets/gemi_toast.dart';
import '../../shared/widgets/macos_window_chrome.dart';
import '../../shared/widgets/source_import_sheet.dart';

enum _ProtocolFilter { all, kazumi, manga, maccms }

enum _StatusFilter { all, updatable, notInstalled }

class _RepoLoadState {
  const _RepoLoadState({
    this.loading = false,
    this.catalog,
    this.error,
    this.loadedWithProxy,
  });

  final bool loading;
  final RepoCatalog? catalog;
  final String? error;
  final bool? loadedWithProxy;
}

class RuleRepositoriesPage extends ConsumerStatefulWidget {
  const RuleRepositoriesPage({super.key, this.initialUrl});

  final String? initialUrl;

  @override
  ConsumerState<RuleRepositoriesPage> createState() =>
      _RuleRepositoriesPageState();
}

class _RuleRepositoriesPageState extends ConsumerState<RuleRepositoriesPage> {
  String? _selectedRepoId;
  final Map<String, _RepoLoadState> _states = <String, _RepoLoadState>{};
  final Map<String, CancelToken> _catalogTokens = <String, CancelToken>{};
  final Set<String> _installingEntryIds = <String>{};
  final TextEditingController _searchController = TextEditingController();

  String _searchQuery = '';
  _ProtocolFilter _protocolFilter = _ProtocolFilter.all;
  _StatusFilter _statusFilter = _StatusFilter.all;
  bool _showRejected = false;

  CancelToken? _batchToken;
  int _batchDone = 0;
  int _batchTotal = 0;
  String _batchLabel = '';
  bool _initialUrlPrompted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final List<RuleRepository> repos = ref.read(ruleRepositoriesProvider);
      if (repos.isNotEmpty) {
        _selectAndEnsureLoaded(repos.first);
      }
      final String rawInitial = (widget.initialUrl ?? '').trim();
      if (!_initialUrlPrompted && rawInitial.isNotEmpty) {
        _initialUrlPrompted = true;
        unawaited(_openRepositoryEditor(prefillUrl: rawInitial));
      }
    });
  }

  @override
  void dispose() {
    for (final CancelToken token in _catalogTokens.values) {
      token.cancel();
    }
    _batchToken?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  RuleRepository? _resolveSelected(List<RuleRepository> repos) {
    if (repos.isEmpty) return null;
    if (_selectedRepoId != null) {
      for (final RuleRepository r in repos) {
        if (r.id == _selectedRepoId) return r;
      }
    }
    return repos.first;
  }

  void _selectAndEnsureLoaded(RuleRepository repo) {
    final bool changed = _selectedRepoId != repo.id;
    if (changed) {
      setState(() {
        _selectedRepoId = repo.id;
        _protocolFilter = _ProtocolFilter.all;
        _statusFilter = _StatusFilter.all;
        _showRejected = false;
      });
    }
    final _RepoLoadState? existing = _states[repo.id];
    if (existing == null ||
        (!existing.loading &&
            existing.catalog == null &&
            existing.error == null) ||
        (existing.loadedWithProxy != null &&
            existing.loadedWithProxy != repo.useProxy &&
            !existing.loading)) {
      unawaited(_loadCatalog(repo));
    }
  }

  Future<void> _loadCatalog(RuleRepository repo, {bool force = false}) async {
    final _RepoLoadState? prev = _states[repo.id];
    if (!force && prev != null && prev.loading) return;
    _catalogTokens[repo.id]?.cancel();
    final CancelToken token = CancelToken();
    _catalogTokens[repo.id] = token;
    setState(() {
      _states[repo.id] = _RepoLoadState(
        loading: true,
        catalog: prev?.catalog,
        loadedWithProxy: repo.useProxy,
      );
    });

    try {
      final RuleRepositoryClient client = ref.read(
        ruleRepositoryClientProvider(repo.useProxy),
      );
      final RepoCatalog catalog = await client.fetchCatalog(
        repo,
        cancelToken: token,
      );
      if (!mounted || token.isCancelled) return;
      setState(() {
        _states[repo.id] = _RepoLoadState(
          loading: false,
          catalog: catalog,
          loadedWithProxy: repo.useProxy,
        );
      });
    } on NetworkFailure catch (e) {
      if (!mounted || e.cancelled || token.isCancelled) return;
      setState(() {
        _states[repo.id] = _RepoLoadState(
          loading: false,
          catalog: prev?.catalog,
          error: e.message,
          loadedWithProxy: repo.useProxy,
        );
      });
    } on FormatException catch (e) {
      if (!mounted || token.isCancelled) return;
      setState(() {
        _states[repo.id] = _RepoLoadState(
          loading: false,
          catalog: prev?.catalog,
          error: e.message,
          loadedWithProxy: repo.useProxy,
        );
      });
    } catch (_) {
      if (!mounted || token.isCancelled) return;
      setState(() {
        _states[repo.id] = _RepoLoadState(
          loading: false,
          catalog: prev?.catalog,
          error: '拉取仓库失败，请检查地址或网络设置',
          loadedWithProxy: repo.useProxy,
        );
      });
    } finally {
      if (identical(_catalogTokens[repo.id], token)) {
        _catalogTokens.remove(repo.id);
      }
    }
  }

  Future<void> _openRepositoryEditor({
    RuleRepository? editing,
    String? prefillUrl,
  }) async {
    final RuleRepository? saved = await showDialog<RuleRepository>(
      context: context,
      builder: (_) =>
          _RepositoryEditorDialog(editing: editing, prefillUrl: prefillUrl),
    );
    if (!mounted || saved == null) return;
    if (editing != null && editing.id != saved.id) {
      _catalogTokens.remove(editing.id)?.cancel();
      _states.remove(editing.id);
    }
    setState(() {
      _selectedRepoId = saved.id;
      _protocolFilter = _ProtocolFilter.all;
      _statusFilter = _StatusFilter.all;
      _showRejected = false;
    });
    showGemiToast(
      context,
      editing == null ? '已添加规则仓库「${saved.name}」' : '已更新规则仓库「${saved.name}」',
      icon: FLucideIcons.check,
    );
    unawaited(_loadCatalog(saved, force: true));
  }

  Future<void> _confirmDeleteRepository(RuleRepository repo) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('移除规则仓库？'),
        content: Text(
          '将移除「${repo.name}」。\n已安装到本机的片源和规则会继续保留，不受影响。',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _catalogTokens.remove(repo.id)?.cancel();
    _states.remove(repo.id);
    ref.read(ruleRepositoriesProvider.notifier).removeRepository(repo.id);
    final List<RuleRepository> remaining = ref.read(ruleRepositoriesProvider);
    if (remaining.isNotEmpty) {
      _selectAndEnsureLoaded(remaining.first);
    } else {
      setState(() => _selectedRepoId = null);
    }
    showGemiToast(context, '已移除规则仓库「${repo.name}」');
  }

  Future<void> _installSingleEntry(
    RuleRepository repo,
    RepoRuleEntry entry, {
    required RepoRuleInstallState stateBefore,
  }) async {
    if (_installingEntryIds.contains(entry.id) || _batchToken != null) return;
    setState(() => _installingEntryIds.add(entry.id));
    try {
      final RuleRepositoryClient client = ref.read(
        ruleRepositoryClientProvider(repo.useProxy),
      );
      final ParsedSourceSite site = await client.fetchEntrySite(entry);
      if (!mounted) return;
      ref.read(importedSourcesProvider.notifier).importSites(<ParsedSourceSite>[
        site,
      ]);
      final String verb = switch (stateBefore) {
        RepoRuleInstallState.notInstalled => '已安装',
        RepoRuleInstallState.updateAvailable => '已更新',
        RepoRuleInstallState.installed => '已重新拉取',
      };
      showGemiToast(
        context,
        '$verb「${site.name}」',
        description: entry.version.isEmpty ? null : '版本 ${entry.version}',
        icon: FLucideIcons.check,
      );
    } on NetworkFailure catch (e) {
      if (!mounted || e.cancelled) return;
      showGemiToast(
        context,
        '安装「${entry.name}」失败',
        description: e.message,
        destructive: true,
      );
    } on FormatException catch (e) {
      if (!mounted) return;
      showGemiToast(
        context,
        '校验「${entry.name}」失败',
        description: e.message,
        destructive: true,
      );
    } catch (_) {
      if (!mounted) return;
      showGemiToast(
        context,
        '安装「${entry.name}」失败',
        description: '请检查仓库网络或代理配置',
        destructive: true,
      );
    } finally {
      if (mounted) {
        setState(() => _installingEntryIds.remove(entry.id));
      }
    }
  }

  Future<void> _installBatch(
    RuleRepository repo,
    List<RepoRuleEntry> entries, {
    required String actionLabel,
  }) async {
    if (entries.isEmpty || _batchToken != null) return;
    // 全内联聚合订阅零网络开销，直接一次性合并写入。
    if (entries.every((RepoRuleEntry e) => e.inlineSite != null)) {
      final List<ParsedSourceSite> sites = <ParsedSourceSite>[
        for (final RepoRuleEntry e in entries) e.inlineSite!,
      ];
      ref.read(importedSourcesProvider.notifier).importSites(sites);
      showGemiToast(
        context,
        '已$actionLabel ${sites.length} 条规则',
        icon: FLucideIcons.check,
      );
      return;
    }

    final CancelToken token = CancelToken();
    setState(() {
      _batchToken = token;
      _batchDone = 0;
      _batchTotal = entries.length;
      _batchLabel = actionLabel;
    });
    try {
      final RuleRepositoryClient client = ref.read(
        ruleRepositoryClientProvider(repo.useProxy),
      );
      final RepoBatchFetchResult result = await client.fetchEntriesBatch(
        entries,
        cancelToken: token,
        onProgress: (int done, int total) {
          if (!mounted) return;
          setState(() {
            _batchDone = done;
            _batchTotal = total;
          });
        },
      );
      if (!mounted) return;
      if (result.sites.isNotEmpty) {
        ref.read(importedSourcesProvider.notifier).importSites(result.sites);
      }
      if (result.cancelled) {
        showGemiToast(
          context,
          '已取消批量$actionLabel',
          description: result.sites.isEmpty
              ? null
              : '此前已完成 ${result.sites.length} 条',
        );
      } else if (result.failures.isEmpty) {
        showGemiToast(
          context,
          '已$actionLabel ${result.sites.length} 条规则',
          icon: FLucideIcons.check,
        );
      } else {
        final String firstFail =
            '${result.failures.first.name}：${result.failures.first.reason}';
        showGemiToast(
          context,
          '$actionLabel完成：成功 ${result.sites.length} · 失败 ${result.failures.length}',
          description: firstFail,
          destructive: result.sites.isEmpty,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _batchToken = null;
          _batchDone = 0;
          _batchTotal = 0;
          _batchLabel = '';
        });
      }
    }
  }

  void _toggleRepoProxy(RuleRepository repo) {
    ref.read(ruleRepositoriesProvider.notifier).toggleUseProxy(repo.id);
    final RuleRepository? updated = ref
        .read(ruleRepositoriesProvider)
        .where((RuleRepository r) => r.id == repo.id)
        .firstOrNull;
    if (updated != null) {
      unawaited(_loadCatalog(updated, force: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final GemiNekoThemeConfig themeConfig = ref.watch(themeConfigProvider);
    final List<RuleRepository> repos = ref.watch(ruleRepositoriesProvider);
    final List<ManagedSource> managedSources = ref.watch(
      importedSourcesProvider,
    );
    final List<ParsedSourceSite> installedSites = <ParsedSourceSite>[
      for (final ManagedSource s in managedSources) s.site,
    ];
    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    final bool trafficLights = hasMacOsTrafficLights(ref);
    final RuleRepository? selected = _resolveSelected(repos);

    if (selected != null && _selectedRepoId != selected.id) {
      final String targetId = selected.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final RuleRepository? current = _resolveSelected(
          ref.read(ruleRepositoriesProvider),
        );
        if (current != null && current.id == targetId) {
          _selectAndEnsureLoaded(current);
        }
      });
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GemiAmbientBackground(
        config: themeConfig,
        child: Column(
          children: <Widget>[
            _buildTopBar(
              context,
              repoCount: repos.length,
              trafficLights: trafficLights,
            ),
            Divider(
              height: 1,
              thickness: 0.55,
              color: context.gemiColors.glassBorder,
            ),
            Expanded(
              child: repos.isEmpty
                  ? _buildEmptyState(context)
                  : wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        SizedBox(
                          width: 276,
                          child: _buildSidebar(
                            context,
                            repos: repos,
                            selected: selected!,
                            installedSites: installedSites,
                          ),
                        ),
                        VerticalDivider(
                          width: 1,
                          thickness: 0.55,
                          color: context.gemiColors.glassBorder,
                        ),
                        Expanded(
                          child: _buildCatalogPane(
                            context,
                            repo: selected,
                            installedSites: installedSites,
                            wide: true,
                          ),
                        ),
                      ],
                    )
                  : Column(
                      children: <Widget>[
                        _buildNarrowRepoStrip(
                          context,
                          repos: repos,
                          selected: selected!,
                        ),
                        Expanded(
                          child: _buildCatalogPane(
                            context,
                            repo: selected,
                            installedSites: installedSites,
                            wide: false,
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(
    BuildContext context, {
    required int repoCount,
    required bool trafficLights,
  }) {
    final double safeTop = MediaQuery.paddingOf(context).top;
    final bool showCountBadge =
        repoCount > 0 && MediaQuery.sizeOf(context).width >= 420;
    return MacOsWindowDragRegion(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          trafficLights ? kMacOsTrafficLightsLeftInset : 8,
          safeTop + 6,
          12,
          8,
        ),
        child: SizedBox(
          height: 44,
          child: Row(
            children: <Widget>[
              IconButton(
                tooltip: '返回',
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/settings');
                  }
                },
                icon: const Icon(FLucideIcons.arrowLeft, size: 20),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        '规则仓库',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                    if (showCountBadge) ...<Widget>[
                      const SizedBox(width: 8),
                      GemiMediaBadge('$repoCount 个仓库'),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: () => _openRepositoryEditor(),
                icon: const Icon(FLucideIcons.plus, size: 16),
                label: const Text('添加仓库'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final GemiNekoSemanticColors gemi = context.gemiColors;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: GemiSectionCard(
            padding: const EdgeInsets.all(24),
            children: <Widget>[
              Row(
                children: <Widget>[
                  const GemiIconBadge(FLucideIcons.store),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '自配规则仓库 · 零内置源',
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '粘贴任意 Kazumi 规则仓库（index.json）或聚合订阅链接，即可在线搜索规则、按需一键安装并自动比对版本更新。仓库地址保存在本机，并支持随备份与 WebDAV 跨端同步。',
                style: text.bodyMedium?.copyWith(
                  color: gemi.mutedText,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: const <Widget>[
                  GemiMediaBadge('Kazumi index.json'),
                  GemiMediaBadge('MoonTV / TVBox / LibreTV'),
                  GemiMediaBadge('声明式漫画规则'),
                  GemiMediaBadge('Base58 / Base64'),
                ],
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: <Widget>[
                  FilledButton.icon(
                    onPressed: () => _openRepositoryEditor(),
                    icon: const Icon(FLucideIcons.plus, size: 16),
                    label: const Text('添加规则仓库'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => showSourceImportSheet(context),
                    icon: const Icon(FLucideIcons.clipboardPaste, size: 16),
                    label: const Text('本地粘贴导入'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSidebar(
    BuildContext context, {
    required List<RuleRepository> repos,
    required RuleRepository selected,
    required List<ParsedSourceSite> installedSites,
  }) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final TextTheme text = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 24),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
          child: Text(
            '已配置仓库',
            style: text.labelLarge?.copyWith(color: gemi.mutedText),
          ),
        ),
        for (final RuleRepository repo in repos)
          _buildSidebarItem(
            context,
            repo: repo,
            isSelected: repo.id == selected.id,
            installedSites: installedSites,
          ),
      ],
    );
  }

  Widget _buildSidebarItem(
    BuildContext context, {
    required RuleRepository repo,
    required bool isSelected,
    required List<ParsedSourceSite> installedSites,
  }) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final _RepoLoadState? st = _states[repo.id];
    final int updates = st?.catalog == null
        ? 0
        : st!.catalog!.entries
              .where(
                (RepoRuleEntry e) =>
                    matchRepositoryEntry(e, installedSites).state ==
                    RepoRuleInstallState.updateAvailable,
              )
              .length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: isSelected
            ? gemi.subtleSurface
            : Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: isSelected
                ? gemi.readableAccent.withValues(alpha: 0.42)
                : Colors.transparent,
            width: 0.8,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _selectAndEnsureLoaded(repo),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              repo.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(
                                    fontWeight: isSelected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: isSelected
                                        ? gemi.readableAccent
                                        : null,
                                  ),
                            ),
                          ),
                          if (updates > 0) ...<Widget>[
                            const SizedBox(width: 6),
                            GemiMediaBadge('$updates 更新', accent: true),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${repo.useProxy ? '优先代理' : '直连'} · ${_compactUrl(repo.url)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 11.5,
                          color: gemi.mutedText,
                        ),
                      ),
                    ],
                  ),
                ),
                _buildRepoMenuButton(repo),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNarrowRepoStrip(
    BuildContext context, {
    required List<RuleRepository> repos,
    required RuleRepository selected,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: context.gemiColors.glassBorder,
            width: 0.55,
          ),
        ),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  for (int i = 0; i < repos.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(width: 8),
                    GemiFilterPill(
                      label: repos[i].name,
                      selected: repos[i].id == selected.id,
                      onTap: () => _selectAndEnsureLoaded(repos[i]),
                    ),
                  ],
                ],
              ),
            ),
          ),
          _buildRepoMenuButton(selected),
        ],
      ),
    );
  }

  Widget _buildRepoMenuButton(RuleRepository repo) {
    return PopupMenuButton<String>(
      tooltip: '仓库操作',
      icon: Icon(
        FLucideIcons.ellipsisVertical,
        size: 16,
        color: context.gemiColors.mutedText,
      ),
      onSelected: (String value) {
        switch (value) {
          case 'refresh':
            unawaited(_loadCatalog(repo, force: true));
          case 'edit':
            unawaited(_openRepositoryEditor(editing: repo));
          case 'proxy':
            _toggleRepoProxy(repo);
          case 'copy':
            unawaited(Clipboard.setData(ClipboardData(text: repo.url)));
            showGemiToast(context, '已复制仓库地址');
          case 'delete':
            unawaited(_confirmDeleteRepository(repo));
        }
      },
      itemBuilder: (_) => <PopupMenuEntry<String>>[
        const PopupMenuItem<String>(value: 'refresh', child: Text('刷新清单')),
        const PopupMenuItem<String>(value: 'edit', child: Text('编辑名称与地址')),
        PopupMenuItem<String>(
          value: 'proxy',
          child: Text(repo.useProxy ? '切换为直连拉取' : '切换为优先走元数据代理'),
        ),
        const PopupMenuItem<String>(value: 'copy', child: Text('复制仓库地址')),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(value: 'delete', child: Text('移除仓库')),
      ],
    );
  }

  Widget _buildCatalogPane(
    BuildContext context, {
    required RuleRepository repo,
    required List<ParsedSourceSite> installedSites,
    required bool wide,
  }) {
    final _RepoLoadState load = _states[repo.id] ?? const _RepoLoadState();
    final RepoCatalog? catalog = load.catalog;
    final TextTheme text = Theme.of(context).textTheme;
    final GemiNekoSemanticColors gemi = context.gemiColors;

    final List<({RepoRuleEntry entry, RepoRuleMatchStatus status})> allMatched =
        catalog == null
        ? const <({RepoRuleEntry entry, RepoRuleMatchStatus status})>[]
        : <({RepoRuleEntry entry, RepoRuleMatchStatus status})>[
            for (final RepoRuleEntry e in catalog.entries)
              (entry: e, status: matchRepositoryEntry(e, installedSites)),
          ];

    final List<RepoRuleEntry> updatableEntries = <RepoRuleEntry>[
      for (final item in allMatched)
        if (item.status.state == RepoRuleInstallState.updateAvailable)
          item.entry,
    ];
    final List<RepoRuleEntry> inlineUninstalled = <RepoRuleEntry>[
      for (final item in allMatched)
        if (item.entry.isInline &&
            item.status.state == RepoRuleInstallState.notInstalled)
          item.entry,
    ];

    final Set<String> availableProtocols = <String>{
      for (final item in allMatched) item.entry.protocol,
    };

    final String kw = _searchQuery.trim().toLowerCase();
    final List<({RepoRuleEntry entry, RepoRuleMatchStatus status})> filtered =
        allMatched.where((item) {
          if (_protocolFilter == _ProtocolFilter.kazumi &&
              !item.entry.isKazumi) {
            return false;
          }
          if (_protocolFilter == _ProtocolFilter.manga && !item.entry.isManga) {
            return false;
          }
          if (_protocolFilter == _ProtocolFilter.maccms &&
              !item.entry.isMacCms) {
            return false;
          }
          if (_statusFilter == _StatusFilter.updatable &&
              item.status.state != RepoRuleInstallState.updateAvailable) {
            return false;
          }
          if (_statusFilter == _StatusFilter.notInstalled &&
              item.status.state != RepoRuleInstallState.notInstalled) {
            return false;
          }
          if (kw.isNotEmpty) {
            final bool hit =
                item.entry.name.toLowerCase().contains(kw) ||
                item.entry.author.toLowerCase().contains(kw) ||
                item.entry.protocol.toLowerCase().contains(kw) ||
                item.entry.version.toLowerCase().contains(kw);
            if (!hit) return false;
          }
          return true;
        }).toList();

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1060),
        child: CustomScrollView(
          slivers: <Widget>[
            SliverPadding(
              padding: EdgeInsets.fromLTRB(wide ? 22 : 14, 16, wide ? 22 : 14, 12),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // 仓库概览头与全局动作
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: <Widget>[
                                Text(
                                  repo.name,
                                  style: text.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (catalog != null)
                                  GemiMediaBadge(_formatLabel(catalog.format)),
                                GemiMediaBadge(
                                  repo.useProxy ? '优先代理' : '直连',
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              repo.url,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodySmall?.copyWith(
                                color: gemi.mutedText,
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: <Widget>[
                            if (updatableEntries.isNotEmpty)
                              GemiActionButton(
                                icon: FLucideIcons.arrowUpCircle,
                                label: '全部更新 (${updatableEntries.length})',
                                active: true,
                                onPressed: _batchToken != null
                                    ? null
                                    : () => _installBatch(
                                        repo,
                                        updatableEntries,
                                        actionLabel: '更新',
                                      ),
                              ),
                            if (inlineUninstalled.isNotEmpty)
                              GemiActionButton(
                                icon: FLucideIcons.download,
                                label: '一键安装未装 (${inlineUninstalled.length})',
                                onPressed: _batchToken != null
                                    ? null
                                    : () => _installBatch(
                                        repo,
                                        inlineUninstalled,
                                        actionLabel: '安装',
                                      ),
                              ),
                            GemiActionButton(
                              icon: FLucideIcons.refreshCw,
                              label: load.loading ? '刷新中…' : '刷新',
                              onPressed: load.loading
                                  ? null
                                  : () => _loadCatalog(repo, force: true),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (_batchToken != null && _batchTotal > 0) ...<Widget>[
                      const SizedBox(height: 12),
                      GemiSectionCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  '正在批量$_batchLabel：$_batchDone / $_batchTotal',
                                  style: text.bodySmall?.copyWith(
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () => _batchToken?.cancel(),
                                child: const Text('取消'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: _batchDone / _batchTotal,
                              minHeight: 4,
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (catalog != null && load.error != null) ...<Widget>[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.errorContainer.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Theme.of(
                              context,
                            ).colorScheme.error.withValues(alpha: 0.35),
                            width: 0.6,
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              FLucideIcons.circleAlert,
                              size: 16,
                              color: Theme.of(context).colorScheme.error,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '刷新失败（已保留上次清单）：${load.error!}',
                                style: text.bodySmall,
                              ),
                            ),
                            TextButton(
                              onPressed: load.loading
                                  ? null
                                  : () => _loadCatalog(repo, force: true),
                              child: const Text('重试'),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (catalog != null) ...<Widget>[
                      const SizedBox(height: 14),
                      TextField(
                        controller: _searchController,
                        decoration: InputDecoration(
                          hintText: '搜索规则名称、作者或版本…',
                          prefixIcon: const Icon(FLucideIcons.search, size: 16),
                          isDense: true,
                          suffixIcon: _searchQuery.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: '清空搜索',
                                  icon: const Icon(FLucideIcons.x, size: 15),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                ),
                        ),
                        onChanged: (String v) =>
                            setState(() => _searchQuery = v),
                      ),
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: <Widget>[
                            if (availableProtocols.length > 1) ...<Widget>[
                              GemiFilterPill(
                                label: '全部 (${allMatched.length})',
                                selected:
                                    _protocolFilter == _ProtocolFilter.all,
                                onTap: () => setState(
                                  () => _protocolFilter = _ProtocolFilter.all,
                                ),
                              ),
                              if (availableProtocols.contains('kazumi')) ...<Widget>[
                                const SizedBox(width: 8),
                                GemiFilterPill(
                                  label: 'Kazumi',
                                  selected:
                                      _protocolFilter == _ProtocolFilter.kazumi,
                                  onTap: () => setState(
                                    () =>
                                        _protocolFilter = _ProtocolFilter.kazumi,
                                  ),
                                ),
                              ],
                              if (availableProtocols.contains('manga')) ...<Widget>[
                                const SizedBox(width: 8),
                                GemiFilterPill(
                                  label: '漫画源',
                                  selected:
                                      _protocolFilter == _ProtocolFilter.manga,
                                  onTap: () => setState(
                                    () =>
                                        _protocolFilter = _ProtocolFilter.manga,
                                  ),
                                ),
                              ],
                              if (availableProtocols.contains('maccms')) ...<Widget>[
                                const SizedBox(width: 8),
                                GemiFilterPill(
                                  label: 'MacCMS',
                                  selected:
                                      _protocolFilter == _ProtocolFilter.maccms,
                                  onTap: () => setState(
                                    () =>
                                        _protocolFilter = _ProtocolFilter.maccms,
                                  ),
                                ),
                              ],
                              const SizedBox(width: 12),
                            ],
                            GemiFilterPill(
                              label: '可更新 (${updatableEntries.length})',
                              selected:
                                  _statusFilter == _StatusFilter.updatable,
                              onTap: () => setState(
                                () => _statusFilter =
                                    _statusFilter == _StatusFilter.updatable
                                    ? _StatusFilter.all
                                    : _StatusFilter.updatable,
                              ),
                            ),
                            const SizedBox(width: 8),
                            GemiFilterPill(
                              label: '未安装',
                              selected:
                                  _statusFilter == _StatusFilter.notInstalled,
                              onTap: () => setState(
                                () => _statusFilter =
                                    _statusFilter == _StatusFilter.notInstalled
                                    ? _StatusFilter.all
                                    : _StatusFilter.notInstalled,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (catalog.rejected.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 10),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                '清单已跳过 ${catalog.rejected.length} 条格式无效或重复条目',
                                style: text.bodySmall?.copyWith(
                                  color: gemi.mutedText,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => setState(
                                () => _showRejected = !_showRejected,
                              ),
                              child: Text(_showRejected ? '收起' : '查看原因'),
                            ),
                          ],
                        ),
                        if (_showRejected)
                          Container(
                            margin: const EdgeInsets.only(top: 4),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: gemi.subtleSurface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: gemi.glassBorder,
                                width: 0.55,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                for (final RejectedSourceSite item
                                    in catalog.rejected.take(12))
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 3),
                                    child: Text(
                                      '• ${item.key}：${item.reason}',
                                      style: text.bodySmall,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            if (load.loading && catalog == null)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        CircularProgressIndicator(strokeWidth: 2.5),
                        SizedBox(height: 14),
                        Text('正在拉取规则仓库清单…'),
                      ],
                    ),
                  ),
                ),
              )
            else if (load.error != null && catalog == null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: GemiSectionCard(
                        padding: const EdgeInsets.all(20),
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Icon(
                                FLucideIcons.circleAlert,
                                size: 18,
                                color: Theme.of(context).colorScheme.error,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '无法加载仓库清单',
                                style: text.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            load.error!,
                            style: text.bodySmall?.copyWith(
                              color: gemi.mutedText,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: <Widget>[
                              FilledButton.icon(
                                onPressed: () => _loadCatalog(repo, force: true),
                                icon: const Icon(FLucideIcons.refreshCw, size: 15),
                                label: const Text('重试'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _toggleRepoProxy(repo),
                                icon: const Icon(FLucideIcons.globe, size: 15),
                                label: Text(
                                  repo.useProxy ? '改用直连重试' : '改用代理重试',
                                ),
                              ),
                              TextButton(
                                onPressed: () =>
                                    _openRepositoryEditor(editing: repo),
                                child: const Text('编辑地址'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else if (catalog != null && filtered.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      '当前筛选条件下暂无规则条目。',
                      style: text.bodyMedium?.copyWith(color: gemi.mutedText),
                    ),
                  ),
                ),
              )
            else if (catalog != null)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  wide ? 22 : 14,
                  4,
                  wide ? 22 : 14,
                  32,
                ),
                sliver: SliverList.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (BuildContext ctx, int index) {
                    final item = filtered[index];
                    return _RepoRuleCard(
                      entry: item.entry,
                      status: item.status,
                      busy: _installingEntryIds.contains(item.entry.id),
                      batchBusy: _batchToken != null,
                      onInstall: () => _installSingleEntry(
                        repo,
                        item.entry,
                        stateBefore: item.status.state,
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String _formatLabel(RepoCatalogFormat format) => switch (format) {
    RepoCatalogFormat.kazumiIndex => 'Kazumi 索引仓',
    RepoCatalogFormat.subscription => '聚合订阅',
    RepoCatalogFormat.mixed => '混合仓库',
  };

  static String _compactUrl(String url) {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return url;
    final String path = uri.path == '/' ? '' : uri.path;
    return '${uri.host}$path';
  }
}

class _RepoRuleCard extends StatelessWidget {
  const _RepoRuleCard({
    required this.entry,
    required this.status,
    required this.busy,
    required this.batchBusy,
    required this.onInstall,
  });

  final RepoRuleEntry entry;
  final RepoRuleMatchStatus status;
  final bool busy;
  final bool batchBusy;
  final VoidCallback onInstall;

  String _protocolLabel() => switch (entry.protocol) {
    'manga' => '漫画源',
    'kazumi' => 'Kazumi',
    _ => 'MacCMS',
  };

  String _formatDate(int ms) {
    final DateTime dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final String m = dt.month.toString().padLeft(2, '0');
    final String d = dt.day.toString().padLeft(2, '0');
    return '${dt.year}-$m-$d';
  }

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final TextTheme text = Theme.of(context).textTheme;
    final List<String> metaParts = <String>[
      if (entry.author.isNotEmpty) '作者 ${entry.author}',
      if (entry.lastUpdateMs != null) '更新 ${_formatDate(entry.lastUpdateMs!)}',
      if (status.state == RepoRuleInstallState.updateAvailable &&
          status.installedVersion.isNotEmpty &&
          entry.version.isNotEmpty)
        '本机 ${status.installedVersion} → 最新 ${entry.version}'
      else if (status.state == RepoRuleInstallState.updateAvailable)
        '检测到新版规则',
    ];

    return GemiSectionCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Wrap(
                    spacing: 6,
                    runSpacing: 5,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Text(
                        entry.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      GemiMediaBadge(_protocolLabel()),
                      if (entry.version.isNotEmpty)
                        GemiMediaBadge('v${entry.version.replaceFirst(RegExp(r'^[vV]+'), '')}'),
                      if (entry.useNativePlayer == true)
                        const GemiMediaBadge('原生播放'),
                      if (entry.useWebview == true)
                        const GemiMediaBadge('网页源'),
                    ],
                  ),
                  if (metaParts.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 5),
                    Text(
                      metaParts.join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(
                        fontSize: 12,
                        color:
                            status.state == RepoRuleInstallState.updateAvailable
                            ? gemi.readableAccent
                            : gemi.mutedText,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (busy)
              const SizedBox(
                width: 34,
                height: 34,
                child: Padding(
                  padding: EdgeInsets.all(7),
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              switch (status.state) {
                RepoRuleInstallState.notInstalled => FilledButton.tonalIcon(
                  onPressed: batchBusy ? null : onInstall,
                  icon: const Icon(FLucideIcons.download, size: 15),
                  label: const Text('安装'),
                ),
                RepoRuleInstallState.updateAvailable => FilledButton.icon(
                  onPressed: batchBusy ? null : onInstall,
                  icon: const Icon(FLucideIcons.arrowUpCircle, size: 15),
                  label: const Text('更新'),
                ),
                RepoRuleInstallState.installed => Tooltip(
                  message: '点击重新拉取并覆盖本机规则',
                  child: OutlinedButton.icon(
                    onPressed: batchBusy ? null : onInstall,
                    icon: Icon(
                      FLucideIcons.check,
                      size: 15,
                      color: gemi.adShieldSuccess,
                    ),
                    label: const Text('已安装'),
                  ),
                ),
              },
          ],
        ),
      ],
    );
  }
}

class _RepositoryEditorDialog extends ConsumerStatefulWidget {
  const _RepositoryEditorDialog({this.editing, this.prefillUrl});

  final RuleRepository? editing;
  final String? prefillUrl;

  @override
  ConsumerState<_RepositoryEditorDialog> createState() =>
      _RepositoryEditorDialogState();
}

class _RepositoryEditorDialogState
    extends ConsumerState<_RepositoryEditorDialog> {
  late final TextEditingController _urlController = TextEditingController(
    text: widget.editing?.url ?? widget.prefillUrl ?? '',
  );
  late final TextEditingController _nameController = TextEditingController(
    text: widget.editing?.name ?? '',
  );
  late bool _useProxy = widget.editing?.useProxy ?? true;
  String? _error;

  @override
  void dispose() {
    _urlController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pasteUrl() async {
    try {
      final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
      final String pasted = data?.text?.trim() ?? '';
      if (!mounted || pasted.isEmpty) return;
      setState(() {
        _urlController.text = pasted;
        _error = null;
      });
    } on PlatformException {
      if (mounted) {
        setState(() => _error = '无法读取剪贴板，请手动粘贴');
      }
    }
  }

  void _submit() {
    try {
      final RuleRepository saved = ref
          .read(ruleRepositoriesProvider.notifier)
          .saveRepository(
            url: _urlController.text,
            name: _nameController.text,
            useProxy: _useProxy,
            editingId: widget.editing?.id,
          );
      Navigator.pop(context, saved);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(widget.editing == null ? '添加规则仓库' : '编辑规则仓库'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              controller: _urlController,
              autofocus: widget.editing == null,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: '仓库地址（URL）',
                hintText: 'https://repo.example.com/rules/index.json',
                helperText: '支持 Kazumi index.json 仓库或各类远程订阅 JSON / Base58 链接',
                helperMaxLines: 2,
                errorText: _error,
                errorMaxLines: 3,
                suffixIcon: IconButton(
                  tooltip: '粘贴地址',
                  onPressed: _pasteUrl,
                  icon: const Icon(FLucideIcons.clipboardPaste, size: 17),
                ),
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: '显示名称（可选）',
                hintText: '留空自动从域名提取',
              ),
            ),
            const SizedBox(height: 10),
            GemiSwitchTile(
              icon: FLucideIcons.globe,
              title: '优先走元数据代理',
              subtitle: '未配置代理或关闭分流时自动直连',
              value: _useProxy,
              onChanged: (bool v) => setState(() => _useProxy = v),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.editing == null ? '添加并加载' : '保存'),
        ),
      ],
    );
  }
}
