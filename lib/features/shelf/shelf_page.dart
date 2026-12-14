import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../app/offline_state.dart';
import '../../shared/widgets/backup_actions.dart';
import '../../shared/widgets/catalog.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../player/player_launch_args.dart';

class ShelfPage extends ConsumerStatefulWidget {
  const ShelfPage({super.key});
  @override
  ConsumerState<ShelfPage> createState() => _ShelfPageState();
}

class _ShelfPageState extends ConsumerState<ShelfPage> {
  int index = 0;

  @override
  Widget build(BuildContext context) {
    final favorites = ref
        .watch(favoritesProvider)
        .where((f) => f.status == (index == 0 ? 'WATCHING' : 'COMPLETED'));
    final controller = ref.read(favoritesProvider.notifier);
    final history = ref.watch(watchHistoryProvider);
    final offlineTasks = ref.watch(offlineDownloadsProvider);
    final offlineController = ref.read(offlineDownloadsProvider.notifier);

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
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            20,
            kGemiNekoHeaderHeight + 12,
            20,
            wide ? 32 : 120,
          ),
          children: [
            SpringSegments(
              labels: const ['在看', '已看', '历史', '离线'],
              index: index,
              onChanged: (i) => setState(() => index = i),
            ),
            const SizedBox(height: 16),
            if (index == 3) ...[
              if (offlineTasks.isEmpty) ...[
                const Icon(Icons.download_for_offline_outlined, size: 56),
                const SizedBox(height: 16),
                Text(
                  '还没有离线缓存的剧集',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  '进入影片详情页点击「离线缓存」，下载完成后断网也可本地播放。',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ] else ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '已缓存 $completedOfflineCount / ${offlineTasks.length} 集 · ${OfflineEpisodeTask.formatBytes(totalOfflineBytes)}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    TextButton(
                      onPressed: () => unawaited(offlineController.clearAll()),
                      child: const Text('清空缓存'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final OfflineEpisodeTask task in offlineTasks)
                  Card(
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
                              onPressed: () =>
                                  offlineController.pause(task.taskId),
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
              ],
            ] else if (index == 2 ? history.isEmpty : favorites.isEmpty) ...[
              Icon(
                [Icons.bookmark_border, Icons.task_alt, Icons.history][index],
                size: 56,
              ),
              const SizedBox(height: 16),
              Text(
                const ['还没有在看的影片', '还没有已看完的影片', '还没有观看记录'][index],
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ] else if (index == 2) ...[
              for (final h in history)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ResumeTile(
                    h,
                    onDelete: () => ref
                        .read(watchHistoryProvider.notifier)
                        .remove(h.itemKey),
                  ),
                ),
            ] else ...[
              for (final f in favorites)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: SizedBox(
                    width: 42,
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
                  onTap: () => f.channel == 'manga'
                      ? context.push(
                          Uri(
                            pathSegments: [
                              '',
                              'manga',
                              'detail',
                              f.sourceKey,
                              f.vodId,
                            ],
                          ).toString(),
                        )
                      : openDetail(context, f.sourceKey, f.vodId),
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
            const SizedBox(height: 28),
            const BackupActions(),
          ],
        ),
      ),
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
