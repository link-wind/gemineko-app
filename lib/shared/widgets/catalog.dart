import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../data/db/app_database.dart';
import '../../protocols/maccms/cinema_aggregator.dart';
import '../../protocols/maccms/maccms_client.dart';

void openDetail(
  BuildContext context,
  String sourceKey,
  String vodId, {
  List<VodSummary>? alternatives,
  bool resume = false,
}) {
  context.push(
    Uri(
      pathSegments: ['', 'detail', sourceKey, vodId],
      queryParameters: resume ? {'resume': '1'} : null,
    ).toString(),
    extra: alternatives,
  );
}

class Cover extends StatelessWidget {
  const Cover(this.url, {super.key});
  final String url;
  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      color: context.gemiColors.subtleSurface,
      child: Center(
        child: Icon(
          Icons.movie_filter_outlined,
          size: 36,
          color: context.gemiColors.readableAccent,
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: AspectRatio(
        aspectRatio: 2 / 3,
        child: MacCmsClient.sanitizeHttpUrl(url).isEmpty
            ? placeholder
            : Image.network(
                url,
                fit: BoxFit.cover,
                cacheWidth: 480,
                frameBuilder: (_, child, frame, sync) =>
                    sync || frame != null ? child : placeholder,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

/// 懒加载 Sliver 海报网格（用于 CustomScrollView，避免 shrinkWrap 全量构建）。
class SliverPosterGrid extends StatelessWidget {
  const SliverPosterGrid(this.items, {super.key, this.allItems});
  final List<VodSummary> items;
  final List<VodSummary>? allItems;

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final double extent = constraints.crossAxisExtent;
        final int columns = (extent / 155).round().clamp(2, 8);
        final double width = (extent - (columns - 1) * 12) / columns;
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 12,
            mainAxisSpacing: 16,
            mainAxisExtent: width * 1.5 + 54,
          ),
          itemCount: items.length,
          itemBuilder: (context, i) =>
              _PosterGridTile(item: items[i], allItems: allItems),
        );
      },
    );
  }
}

class _PosterGridTile extends StatelessWidget {
  const _PosterGridTile({required this.item, required this.allItems});
  final VodSummary item;
  final List<VodSummary>? allItems;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () {
        final String title = CinemaAggregator.normalizeTitleForMatch(
          item.title,
        );
        final List<VodSummary>? alternatives = allItems
            ?.where(
              (s) => CinemaAggregator.normalizeTitleForMatch(s.title) == title,
            )
            .toList();
        openDetail(
          context,
          item.sourceKey,
          item.vodId,
          alternatives: alternatives,
        );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Cover(item.cover),
          const SizedBox(height: 6),
          Flexible(
            child: Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Flexible(
            child: Text(
              item.remarks.isEmpty ? item.typeName : item.remarks,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class Recovery extends StatelessWidget {
  const Recovery(
    this.reason, {
    super.key,
    required this.retry,
    this.switchSource,
    this.switchLabel = '切换片源',
  });
  final String reason, switchLabel;
  final VoidCallback retry;
  final VoidCallback? switchSource;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Column(
      children: [
        Text(
          reason,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
        Wrap(
          children: [
            TextButton(onPressed: retry, child: const Text('重试')),
            TextButton(
              onPressed: switchSource ?? () => context.go('/settings'),
              child: Text(switchLabel),
            ),
          ],
        ),
      ],
    ),
  );
}

class ResumeTile extends StatelessWidget {
  const ResumeTile(this.row, {super.key, this.onDelete});
  final WatchProgressData row;
  final VoidCallback? onDelete;
  @override
  Widget build(BuildContext context) => ListTile(
    onTap: () => openDetail(context, row.sourceKey, row.vodId, resume: true),
    leading: Cover(row.coverUrl),
    title: Text(row.title, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${row.episodeLabel.isEmpty ? '第${row.episodeOrdinal}集' : row.episodeLabel} · ${row.positionMs ~/ 60000}:${(row.positionMs ~/ 1000 % 60).toString().padLeft(2, '0')}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 5),
        LinearProgressIndicator(
          value: row.durationMs > 0 ? row.positionMs / row.durationMs : 0,
        ),
      ],
    ),
    trailing: onDelete == null
        ? null
        : IconButton(
            tooltip: '删除记录',
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline),
          ),
  );
}
