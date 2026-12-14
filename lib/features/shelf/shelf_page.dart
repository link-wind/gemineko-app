import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/offline_state.dart';
import '../../data/db/app_database.dart';
import '../../shared/widgets/backup_actions.dart';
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
    final List<Favorite> favorites = ref
        .watch(favoritesProvider)
        .where((f) => f.status == (index == 0 ? 'WATCHING' : 'COMPLETED'))
        .toList();
    final FavoritesController controller = ref.read(favoritesProvider.notifier);
    final List<WatchProgressData> history = ref.watch(watchHistoryProvider);
    final List<OfflineEpisodeTask> offlineTasks = ref.watch(
      offlineDownloadsProvider,
    );
    final OfflineDownloadsController offlineController = ref.read(
      offlineDownloadsProvider.notifier,
    );

    final int totalOfflineBytes = offlineTasks.fold<int>(
      0,
      (int sum, OfflineEpisodeTask t) => sum + t.downloadedBytes,
    );
    final int completedOfflineCount = offlineTasks
        .where((OfflineEpisodeTask t) => t.isCompleted)
        .length;

    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: wide ? 1120 : 720),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            20,
            kGemiNekoHeaderHeight + 12,
            20,
            wide ? 32 : 120,
          ),
          children: [
            Align(
              alignment: wide ? Alignment.centerLeft : Alignment.center,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: SpringSegments(
                  labels: const ['在看', '已看', '历史', '离线'],
                  index: index,
                  onChanged: (i) => setState(() => index = i),
                ),
              ),
            ),
            const SizedBox(height: 18),
            AnimatedSwitcher(
              duration: GemiNekoMotion.fast,
              switchInCurve: GemiNekoMotion.smoothOut,
              child: KeyedSubtree(
                key: ValueKey<int>(index),
                child: _buildTabContent(
                  context,
                  wide: wide,
                  favorites: favorites,
                  controller: controller,
                  history: history,
                  offlineTasks: offlineTasks,
                  offlineController: offlineController,
                  completedOfflineCount: completedOfflineCount,
                  totalOfflineBytes: totalOfflineBytes,
                ),
              ),
            ),
            const SizedBox(height: 28),
            const GemiSectionCard(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              children: [BackupActions()],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabContent(
    BuildContext context, {
    required bool wide,
    required List<Favorite> favorites,
    required FavoritesController controller,
    required List<WatchProgressData> history,
    required List<OfflineEpisodeTask> offlineTasks,
    required OfflineDownloadsController offlineController,
    required int completedOfflineCount,
    required int totalOfflineBytes,
  }) {
    if (index == 3) {
      if (offlineTasks.isEmpty) {
        return _EmptyShelfState(
          icon: Icons.download_for_offline_outlined,
          title: '还没有离线缓存的剧集',
          subtitle: '进入影片详情页点击「离线缓存」，下载完成后断网也可本地播放。',
          actionLabel: '去发现逛逛',
          onAction: () => context.go('/discover'),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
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
          const SizedBox(height: 10),
          for (final OfflineEpisodeTask task in offlineTasks)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: ListTile(
                  leading: SizedBox(
                    width: 42,
                    child: Cover(task.coverUrl, radius: 10),
                  ),
                  title: Text(
                    '${task.title} · ${task.episodeLabel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _offlineSubtitle(task),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (task.status == OfflineDownloadStatus.downloading ||
                          task.status == OfflineDownloadStatus.paused) ...[
                        const SizedBox(height: 6),
                        LinearProgressIndicator(value: task.progress),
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
                          icon: const Icon(Icons.play_arrow_rounded),
                          onPressed: () => context.push(
                            '/player',
                            extra: PlayerLaunchArgs.fromOfflineTask(task),
                          ),
                        )
                      else if (task.isActive)
                        IconButton(
                          tooltip: '暂停缓存',
                          icon: const Icon(Icons.pause_rounded),
                          onPressed: () => offlineController.pause(task.taskId),
                        )
                      else
                        IconButton(
                          tooltip: '继续缓存',
                          icon: const Icon(Icons.refresh_rounded),
                          onPressed: () =>
                              offlineController.resume(task.taskId),
                        ),
                      IconButton(
                        tooltip: '删除缓存',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () =>
                            unawaited(offlineController.remove(task.taskId)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    }

    if (index == 2) {
      if (history.isEmpty) {
        return _EmptyShelfState(
          icon: Icons.history,
          title: '还没有观看记录',
          subtitle: '观看影视或阅读漫画后，进度会自动保存在本机便于续看。',
          actionLabel: '去发现逛逛',
          onAction: () => context.go('/discover'),
        );
      }
      return Column(
        children: [
          for (final WatchProgressData h in history)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ResumeTile(
                h,
                onDelete: () =>
                    ref.read(watchHistoryProvider.notifier).remove(h.itemKey),
              ),
            ),
        ],
      );
    }

    if (favorites.isEmpty) {
      return _EmptyShelfState(
        icon: index == 0 ? Icons.bookmark_border : Icons.task_alt,
        title: index == 0 ? '还没有在看的影片' : '还没有已看完的影片',
        subtitle: '在作品详情页点击收藏按钮即可加入片架追踪。',
        actionLabel: '去发现逛逛',
        onAction: () => context.go('/discover'),
      );
    }

    if (wide) {
      return LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) {
          final int cols = (box.maxWidth / 172).round().clamp(3, 6);
          return GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              crossAxisSpacing: 14,
              mainAxisSpacing: 16,
              childAspectRatio: 0.56,
            ),
            itemCount: favorites.length,
            itemBuilder: (BuildContext context, int i) {
              final Favorite f = favorites[i];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: MediaPosterCard(
                      title: f.title,
                      coverUrl: f.coverUrl,
                      badge: f.channel == 'manga' ? '漫画' : '',
                      placeholderIcon: f.channel == 'manga'
                          ? Icons.menu_book_outlined
                          : Icons.movie_filter_outlined,
                      onTap: () => _openFavorite(context, f),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: index == 0 ? '标为已看' : '移回在看',
                        onPressed: () => controller.setStatus(
                          f.itemKey,
                          index == 0 ? 'COMPLETED' : 'WATCHING',
                        ),
                        icon: Icon(
                          index == 0 ? Icons.task_alt : Icons.replay,
                          size: 18,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: '取消收藏',
                        onPressed: () => controller.remove(f.itemKey),
                        icon: const Icon(
                          Icons.bookmark_remove_outlined,
                          size: 18,
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          );
        },
      );
    }

    return GemiSectionCard(
      showDividers: true,
      children: [
        for (final Favorite f in favorites)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(vertical: 4),
            leading: SizedBox(
              width: 44,
              child: Cover(
                f.coverUrl,
                radius: 10,
                placeholderIcon: f.channel == 'manga'
                    ? Icons.menu_book_outlined
                    : Icons.movie_filter_outlined,
              ),
            ),
            title: Text(
              f.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: f.channel == 'manga' ? const Text('漫画') : null,
            onTap: () => _openFavorite(context, f),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: index == 0 ? '标为已看' : '移回在看',
                  onPressed: () => controller.setStatus(
                    f.itemKey,
                    index == 0 ? 'COMPLETED' : 'WATCHING',
                  ),
                  icon: Icon(index == 0 ? Icons.task_alt : Icons.replay),
                ),
                IconButton(
                  tooltip: '取消收藏',
                  onPressed: () => controller.remove(f.itemKey),
                  icon: const Icon(Icons.bookmark_remove_outlined),
                ),
              ],
            ),
          ),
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
