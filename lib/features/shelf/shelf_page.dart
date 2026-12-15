import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../app/offline_state.dart';
import '../../app/theme.dart';
import '../../data/db/app_database.dart';
import '../../shared/widgets/catalog.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../../shared/widgets/gemi_surfaces.dart';
import '../player/player_launch_args.dart';

class ShelfPage extends ConsumerStatefulWidget {
  const ShelfPage({super.key});
  @override
  ConsumerState<ShelfPage> createState() => _ShelfPageState();
}

class _ShelfPageState extends ConsumerState<ShelfPage> {
  int index = 0;
  int filter = 0;

  Future<void> _confirmClearOffline(
    BuildContext context,
    OfflineDownloadsController offlineController,
    int count,
  ) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('清空全部离线缓存？'),
        content: Text('将永久删除本机已缓存的 $count 个离线剧集文件，释放磁盘空间。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认清空'),
          ),
        ],
      ),
    );
    if (ok == true) {
      unawaited(offlineController.clearAll());
    }
  }

  void _openFavorite(BuildContext context, Favorite f) {
    if (f.channel == 'manga') {
      context.push(
        Uri(pathSegments: ['', 'manga', 'detail', f.sourceKey, f.vodId])
            .toString(),
      );
    } else {
      openDetail(context, f.sourceKey, f.vodId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    final favorites = ref
        .watch(favoritesProvider)
        .where((f) => f.status == (index == 0 ? 'WATCHING' : 'COMPLETED'))
        .toList();
    final history = ref.watch(watchHistoryProvider);
    // 本地历史以 itemKey 为主键，每部作品只保留最新进度。
    final progress = {for (final row in history) row.itemKey: row};
    bool mangaHistory(WatchProgressData row) => row.isMangaProgress(ref);
    final kinds = index == 2
        ? history.map(mangaHistory).toSet()
        : favorites.map((f) => f.channel == 'manga').toSet();
    final mixed = index != 3 && kinds.length > 1;
    bool matches(bool manga) => !mixed || filter == 0 || manga == (filter == 2);
    final visibleFavorites = favorites
        .where((f) => matches(f.channel == 'manga'))
        .toList();
    final visibleHistory = history
        .where((h) => matches(mangaHistory(h)))
        .toList();
    final double textHeight = MediaQuery.textScalerOf(context).scale(14);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: wide ? 1120 : 720),
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                16,
                kGemiNekoHeaderHeight + 12,
                16,
                18,
              ),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: wide
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: SpringSegments(
                        labels: const ['在看', '已看', '历史', '离线'],
                        index: index,
                        onChanged: (i) => setState(() {
                          index = i;
                          filter = 0;
                        }),
                      ),
                    ),
                    if (mixed) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final entry in const ['全部', '影视', '漫画'].indexed)
                            GemiFilterPill(
                              label: entry.$2,
                              selected: filter == entry.$1,
                              onTap: () => setState(() => filter = entry.$1),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, wide ? 32 : 120),
              sliver: index == 3
                  ? _offline(wide)
                  : index == 2
                  ? _history(wide, visibleHistory)
                  : visibleFavorites.isEmpty
                  ? _empty(
                      index == 0
                          ? FLucideIcons.bookmark
                          : FLucideIcons.circleCheck,
                      index == 0 ? '还没有在看的影片' : '还没有已看完的影片',
                      '在作品详情页点击收藏按钮即可加入片架追踪。',
                    )
                  : SliverLayoutBuilder(
                      builder: (_, constraints) {
                        final extent = constraints.crossAxisExtent;
                        final cols = wide
                            ? (extent / 172).round().clamp(4, 6)
                            : 3;
                        final width = (extent - (cols - 1) * 10) / cols;
                        return SliverGrid.builder(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: cols,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 12,
                                mainAxisExtent:
                                    width * 1.5 + 12 + textHeight * 2.6,
                              ),
                          itemCount: visibleFavorites.length,
                          itemBuilder: (context, i) {
                            final f = visibleFavorites[i];
                            return _FavoritePoster(
                              key: ValueKey(f.itemKey),
                              favorite: f,
                              progress: index == 0 ? progress[f.itemKey] : null,
                              onTap: () => _openFavorite(context, f),
                            );
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _empty(IconData icon, String title, String subtitle) =>
      SliverToBoxAdapter(
        child: _EmptyShelfState(
          icon: icon,
          title: title,
          subtitle: subtitle,
          actionLabel: '去发现逛逛',
          onAction: () => context.go('/discover'),
        ),
      );

  Widget _rows(bool wide, int count, IndexedWidgetBuilder builder) {
    if (!wide) {
      return SliverList.separated(
        itemCount: count,
        itemBuilder: builder,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
      );
    }
    return SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 12,
        mainAxisSpacing: 10,
        mainAxisExtent: 68 + MediaQuery.textScalerOf(context).scale(36),
      ),
      itemCount: count,
      itemBuilder: builder,
    );
  }

  Widget _history(bool wide, List<WatchProgressData> history) {
    if (history.isEmpty) {
      return _empty(
        FLucideIcons.history,
        '还没有观看记录',
        '观看影视或阅读漫画后，进度会自动保存在本机便于续看。',
      );
    }
    return _rows(wide, history.length, (context, i) {
      final h = history[i];
      void remove() =>
          ref.read(watchHistoryProvider.notifier).remove(h.itemKey);
      final tile = ResumeTile(h, onDelete: remove);
      if (wide) return tile;
      return Dismissible(
        key: ValueKey(h.itemKey),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          decoration: BoxDecoration(
            color: Colors.red.shade700,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(FLucideIcons.trash2, size: 18, color: Colors.white),
        ),
        onDismissed: (_) {
          HapticFeedback.mediumImpact();
          remove();
        },
        child: tile,
      );
    });
  }

  Widget _offline(bool wide) {
    final offlineTasks = ref.watch(offlineDownloadsProvider);
    final offlineController = ref.read(offlineDownloadsProvider.notifier);
    if (offlineTasks.isEmpty) {
      return _empty(
        FLucideIcons.download,
        '还没有离线缓存的剧集',
        '进入影片详情页点击「离线缓存」，下载完成后断网也可本地播放。',
      );
    }
    final totalOfflineBytes = offlineTasks.fold<int>(
      0,
      (sum, t) => sum + t.downloadedBytes,
    );
    final completedOfflineCount = offlineTasks
        .where((t) => t.isCompleted)
        .length;
    final GemiNekoSemanticColors gemi = context.gemiColors;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '已缓存 $completedOfflineCount / ${offlineTasks.length} 集 · ${OfflineEpisodeTask.formatBytes(totalOfflineBytes)}',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _confirmClearOffline(
                    context,
                    offlineController,
                    offlineTasks.length,
                  ),
                  child: const Text('清空缓存'),
                ),
              ],
            ),
          ),
        ),
        _rows(wide, offlineTasks.length, (context, i) {
          final task = offlineTasks[i];
          return Material(
            color: gemi.elevatedSurface,
            surfaceTintColor: Colors.transparent,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: gemi.glassBorder, width: 0.55),
            ),
            child: ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 2,
              ),
              leading: SizedBox(
                width: 42,
                child: Cover(task.coverUrl, radius: 8),
              ),
              title: Text(
                '${task.title} · ${task.episodeLabel}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _offlineSubtitle(task),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (task.status == OfflineDownloadStatus.downloading ||
                      task.status == OfflineDownloadStatus.paused) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: task.progress,
                        minHeight: 3,
                        backgroundColor: gemi.subtleSurface,
                        color: gemi.readableAccent,
                      ),
                    ),
                  ],
                ],
              ),
              onTap: task.isCompleted
                  ? () => context.push(
                      '/player',
                      extra: PlayerLaunchArgs.fromOfflineTask(task),
                    )
                  : null,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (task.isCompleted)
                    IconButton(
                      tooltip: '离线播放',
                      icon: const Icon(FLucideIcons.play, size: 16),
                      onPressed: () => context.push(
                        '/player',
                        extra: PlayerLaunchArgs.fromOfflineTask(task),
                      ),
                    )
                  else if (task.isActive)
                    IconButton(
                      tooltip: '暂停缓存',
                      icon: const Icon(FLucideIcons.pause, size: 16),
                      onPressed: () => offlineController.pause(task.taskId),
                    )
                  else
                    IconButton(
                      tooltip: '继续缓存',
                      icon: const Icon(FLucideIcons.refreshCw, size: 15),
                      onPressed: () => offlineController.resume(task.taskId),
                    ),
                  IconButton(
                    tooltip: '删除缓存',
                    icon: Icon(
                      FLucideIcons.trash2,
                      size: 16,
                      color: gemi.mutedText,
                    ),
                    onPressed: () =>
                        unawaited(offlineController.remove(task.taskId)),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  String _offlineSubtitle(OfflineEpisodeTask task) {
    final String size = OfflineEpisodeTask.formatBytes(task.downloadedBytes);
    return switch (task.status) {
      OfflineDownloadStatus.completed =>
        '已缓存 · $size${task.totalSegments > 0 ? ' · ${task.totalSegments} 片' : ''}',
      OfflineDownloadStatus.downloading =>
        task.totalSegments > 0
            ? '下载中 ${task.completedSegments}/${task.totalSegments} 片 · $size'
            : '下载中 · $size',
      OfflineDownloadStatus.failed => '失败：${task.errorMessage}',
      _ => '${task.status.label} · $size',
    };
  }
}

enum _FavoriteAction { changeStatus, remove }

class _FavoritePoster extends ConsumerWidget {
  const _FavoritePoster({
    super.key,
    required this.favorite,
    required this.progress,
    required this.onTap,
  });
  final Favorite favorite;
  final WatchProgressData? progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = favorite;
    final h = progress;
    final manga = f.channel == 'manga';
    final watching = f.status == 'WATCHING';
    final actions = {
      _FavoriteAction.changeStatus: watching ? '标为已看' : '移回在看',
      _FavoriteAction.remove: '取消收藏',
    };
    void apply(_FavoriteAction action) {
      final controller = ref.read(favoritesProvider.notifier);
      if (action == _FavoriteAction.remove) {
        controller.remove(f.itemKey);
      } else {
        controller.setStatus(f.itemKey, watching ? 'COMPLETED' : 'WATCHING');
      }
    }

    Future<void> showActions() async {
      final action = await showModalBottomSheet<_FavoriteAction>(
        context: context,
        useRootNavigator: true,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final entry in actions.entries)
                ListTile(
                  title: Text(entry.value),
                  onTap: () => Navigator.pop(context, entry.key),
                ),
            ],
          ),
        ),
      );
      if (context.mounted && action != null) apply(action);
    }

    final coverNet = manga
        ? resolveMangaCoverTransport(ref, f.sourceKey)
        : (dio: null, proxyKey: null, headers: const <String, String>{});

    final GemiNekoSemanticColors gemi = context.gemiColors;
    final Color trackBg = gemi.isOled
        ? const Color(0xFF000000)
        : const Color(0xE609090B);
    final Color worstTrack = GemiNekoTheme.alphaComposite(trackBg, Colors.white);
    final Color barFill =
        GemiNekoTheme.contrastRatio(gemi.accent, worstTrack) >= 3.5
        ? gemi.accent
        : Colors.white;

    return GestureDetector(
      onLongPress: showActions,
      child: MediaPosterCard(
        title: f.title,
        coverUrl: f.coverUrl,
        onTap: onTap,
        dio: coverNet.dio,
        proxyKey: coverNet.proxyKey,
        headers: coverNet.headers,
        placeholderIcon: manga ? FLucideIcons.bookOpen : FLucideIcons.film,
        coverOverlay: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(
            children: [
              Positioned(
                right: 0,
                top: 0,
                child: PopupMenuButton<_FavoriteAction>(
                  useRootNavigator: true,
                  tooltip: '更多操作',
                  onSelected: apply,
                  itemBuilder: (_) => [
                    for (final entry in actions.entries)
                      PopupMenuItem(value: entry.key, child: Text(entry.value)),
                  ],
                  icon: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: gemi.isOled
                          ? const Color(0xEB000000)
                          : const Color(0xA809090B),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.16),
                        width: 0.5,
                      ),
                    ),
                    child: const Icon(
                      FLucideIcons.ellipsis,
                      size: 15,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              if (h != null || manga)
                Positioned(
                  left: 6,
                  right: 6,
                  bottom: 8,
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: GemiMediaBadge(h?.episode(manga) ?? '漫画'),
                  ),
                ),
              if (h != null)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: LinearProgressIndicator(
                    value: h.fraction,
                    minHeight: 3,
                    backgroundColor: trackBg,
                    color: barFill,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyShelfState extends StatelessWidget {
  const _EmptyShelfState({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 52, color: Theme.of(context).colorScheme.outline),
        const SizedBox(height: 14),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        FilledButton.tonal(onPressed: onAction, child: Text(actionLabel)),
      ],
    ),
  );
}
