import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../shared/widgets/backup_actions.dart';
import '../../shared/widgets/catalog.dart';
import '../../shared/widgets/expressive_buttons.dart';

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
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            20,
            kGemiNekoHeaderHeight + 12,
            20,
            120,
          ),
          children: [
            SpringSegments(
              labels: const ['在看', '已看', '历史'],
              index: index,
              onChanged: (i) => setState(() => index = i),
            ),
            const SizedBox(height: 16),
            if (index == 2 ? history.isEmpty : favorites.isEmpty) ...[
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
                ResumeTile(
                  h,
                  onDelete: () =>
                      ref.read(watchHistoryProvider.notifier).remove(h.itemKey),
                ),
            ] else ...[
              for (final f in favorites)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Cover(f.coverUrl),
                  title: Text(
                    f.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => openDetail(context, f.sourceKey, f.vodId),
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
}
