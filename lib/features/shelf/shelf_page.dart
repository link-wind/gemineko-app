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

  /// 会话内跨状态分段保持的媒体筛选（0: 全部，1: 影视，2: 漫画）。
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

  void _goDiscover({GemiNekoChannel? targetChannel}) {
    if (targetChannel != null) {
      ref.read(activeChannelProvider.notifier).setChannel(targetChannel);
    }
    context.go('/discover');
  }

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    bool matches(bool manga) => filter == 0 || manga == (filter == 2);

    // 按当前分段按需订阅对应数据源，避免无关变更触发全量重算。
    int allCount = 0;
    int videoCount = 0;
    int mangaCount = 0;
    List<Favorite> visibleFavorites = const <Favorite>[];
    Map<String, WatchProgressData> progress =
        const <String, WatchProgressData>{};
    List<WatchProgressData> visibleHistory = const <WatchProgressData>[];
    List<OfflineEpisodeTask> offlineTasks = const <OfflineEpisodeTask>[];

    if (index == 3) {
      offlineTasks = ref.watch(offlineDownloadsProvider);
      allCount = offlineTasks.length;
      videoCount = offlineTasks.length;
      mangaCount = 0;
    } else if (index == 2) {
      final List<WatchProgressData> history = ref.watch(watchHistoryProvider);
      final List<({WatchProgressData row, bool isManga})> tagged =
          <({WatchProgressData row, bool isManga})>[
            for (final WatchProgressData row in history)
              (row: row, isManga: row.isMangaProgress(ref)),
          ];
      allCount = tagged.length;
      mangaCount = tagged.where((e) => e.isManga).length;
      videoCount = allCount - mangaCount;
      visibleHistory = <WatchProgressData>[
        for (final entry in tagged)
          if (matches(entry.isManga)) entry.row,
      ];
    } else {
      final String status = index == 0 ? 'WATCHING' : 'COMPLETED';
      final List<Favorite> favorites = ref
          .watch(favoritesProvider)
          .where((Favorite f) => f.status == status)
          .toList();
      allCount = favorites.length;
      mangaCount = favorites.where((Favorite f) => f.channel == 'manga').length;
      videoCount = allCount - mangaCount;
      visibleFavorites = favorites
          .where((Favorite f) => matches(f.channel == 'manga'))
          .toList();
      if (index == 0) {
        // 本地历史以 itemKey 为主键，每部作品只保留最新进度。
        final List<WatchProgressData> history = ref.watch(watchHistoryProvider);
        progress = <String, WatchProgressData>{
          for (final WatchProgressData row in history) row.itemKey: row,
        };
      }
    }

    final bool mangaFilter = filter == 2;
    final List<String> segmentLabels = mangaFilter
        ? const <String>['在读', '读完', '历史', '离线']
        : const <String>['在追', '看完', '历史', '离线'];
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
                16,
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
                        labels: segmentLabels,
                        index: index,
                        onChanged: (i) => setState(() => index = i),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final (
                            int idx,
                            String label,
                            IconData? icon,
                            int count,
                          ) in <(int, String, IconData?, int)>[
                            (0, '全部', null, allCount),
                            (1, '影视', FLucideIcons.clapperboard, videoCount),
                            (2, '漫画', FLucideIcons.bookOpen, mangaCount),
                          ])
                            Padding(
                              padding: EdgeInsets.only(right: idx < 2 ? 6 : 0),
                              child: GemiFilterPill(
                                key: Key('shelf-filter-$idx'),
                                label: label,
                                selected: filter == idx,
                                leading: icon == null
                                    ? null
                                    : Padding(
                                        padding: const EdgeInsets.only(
                                          right: 5,
                                        ),
                                        child: Icon(icon),
                                      ),
                                trailing: count > 0
                                    ? Padding(
                                        padding: const EdgeInsets.only(left: 5),
                                        child: Text('$count'),
                                      )
                                    : null,
                                onTap: () => setState(() => filter = idx),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, wide ? 32 : 120),
              sliver: index == 3
                  ? _offline(wide, offlineTasks)
                  : index == 2
                  ? _history(wide, visibleHistory)
                  : visibleFavorites.isEmpty
                  ? _emptyFavorite()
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

  Widget _emptyFavorite() {
    final bool watching = index == 0;
    final (
      IconData icon,
      String title,
      String subtitle,
      String action,
      GemiNekoChannel? targetChannel,
    ) = switch ((watching, filter)) {
      (true, 2) => (
        FLucideIcons.bookOpen,
        '还没有在读的漫画',
        '在漫画详情页点击收藏按钮即可加入追踪。',
        '去发现漫画',
        GemiNekoChannel.manga,
      ),
      (true, 1) => (
        FLucideIcons.bookmark,
        '还没有在追的影视',
        '在影片详情页点击收藏按钮即可加入追踪。',
        '去发现影视',
        GemiNekoChannel.cinema,
      ),
      (true, _) => (
        FLucideIcons.bookmark,
        '还没有在追的作品',
        '在影视或漫画详情页点击收藏按钮即可加入我的收藏。',
        '去发现逛逛',
        null,
      ),
      (false, 2) => (
        FLucideIcons.circleCheck,
        '还没有读完的漫画',
        '可在在读列表中将漫画标为读完。',
        '去发现漫画',
        GemiNekoChannel.manga,
      ),
      (false, 1) => (
        FLucideIcons.circleCheck,
        '还没有看完的影视',
        '可在在追列表中将影片标为看完。',
        '去发现影视',
        GemiNekoChannel.cinema,
      ),
      (false, _) => (
        FLucideIcons.circleCheck,
        '还没有看完的作品',
        '可在作品卡片更多菜单中标为看完或读完。',
        '去发现逛逛',
        null,
      ),
    };
    return _empty(
      icon,
      title,
      subtitle,
      actionLabel: action,
      onAction: () => _goDiscover(targetChannel: targetChannel),
    );
  }

  Widget _empty(
    IconData icon,
    String title,
    String subtitle, {
    String actionLabel = '去发现逛逛',
    VoidCallback? onAction,
  }) => SliverToBoxAdapter(
    child: _EmptyShelfState(
      icon: icon,
      title: title,
      subtitle: subtitle,
      actionLabel: actionLabel,
      onAction: onAction ?? () => _goDiscover(),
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
      final (
        String title,
        String subtitle,
        String action,
        GemiNekoChannel? targetChannel,
      ) = switch (filter) {
        2 => (
          '还没有漫画阅读记录',
          '阅读漫画后，章节与页码进度会自动保存在本机便于续读。',
          '去发现漫画',
          GemiNekoChannel.manga,
        ),
        1 => (
          '还没有影视观看记录',
          '观看影视或番剧后，播放进度会自动保存在本机便于续看。',
          '去发现影视',
          GemiNekoChannel.cinema,
        ),
        _ => (
          '还没有观看或阅读记录',
          '观看影视或阅读漫画后，进度会自动保存在本机便于续看。',
          '去发现逛逛',
          null,
        ),
      };
      return _empty(
        FLucideIcons.history,
        title,
        subtitle,
        actionLabel: action,
        onAction: () => _goDiscover(targetChannel: targetChannel),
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

  Widget _offline(bool wide, List<OfflineEpisodeTask> offlineTasks) {
    if (filter == 2) {
      final int completedCount = offlineTasks
          .where((OfflineEpisodeTask t) => t.isCompleted)
          .length;
      final String subtitle = completedCount > 0
          ? '当前有 $completedCount 个已缓存可播剧集（共 ${offlineTasks.length} 个离线任务），切回全部即可离线播放。'
          : offlineTasks.isNotEmpty
          ? '当前有 ${offlineTasks.length} 个进行中或暂停的影视缓存任务，切回全部即可管理。'
          : '当前仅支持影视剧集离线缓存，漫画本地离线包将在后续版本支持。';
      return _empty(
        FLucideIcons.bookOpen,
        '漫画离线缓存规划中',
        subtitle,
        actionLabel: '查看全部离线缓存',
        onAction: () => setState(() => filter = 0),
      );
    }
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
      _FavoriteAction.changeStatus: manga
          ? (watching ? '标为读完' : '移回在读')
          : (watching ? '标为看完' : '移回在追'),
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
                    child: GemiMediaBadge(
                      h?.episode(manga) ?? '漫画',
                      icon: manga ? FLucideIcons.bookOpen : null,
                    ),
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
