/// 发现页「漫画」频道专属视图（零内置漫画源，支持 JSON 漫画源搜索与本地矢量演示阅读）。
library;

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../protocols/maccms/cinema_aggregator.dart';
import '../../protocols/maccms/subscription_parser.dart';
import '../../protocols/manga/manga_client.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../../shared/widgets/proxied_image.dart';
import '../../shared/widgets/source_import_sheet.dart';
import 'manga_reader_page.dart';

class MangaDiscoverSection extends ConsumerStatefulWidget {
  const MangaDiscoverSection({super.key});

  @override
  ConsumerState<MangaDiscoverSection> createState() =>
      _MangaDiscoverSectionState();
}

class _MangaDiscoverSectionState extends ConsumerState<MangaDiscoverSection> {
  final TextEditingController _controller = TextEditingController();
  StreamSubscription<List<MangaSummary>?>? _subscription;
  final List<MangaSummary> _results = <MangaSummary>[];
  bool _searching = false;
  bool _allFailed = false;
  bool _hasSearched = false;

  @override
  void dispose() {
    _subscription?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _search(List<ParsedSourceSite> mangaSources) {
    final String keyword = _controller.text.trim();
    if (keyword.isEmpty || mangaSources.isEmpty) return;
    _subscription?.cancel();
    setState(() {
      _results.clear();
      _searching = true;
      _allFailed = true;
      _hasSearched = true;
    });
    final Dio dio = ref.read(macCmsClientProvider).transport;
    final Set<String> seen = <String>{};
    _subscription =
        concurrentSources<List<MangaSummary>?>(mangaSources, (
          ParsedSourceSite site,
          CancelToken token,
        ) async {
          try {
            return await MangaClient(
              dio: dio,
              sourceKey: site.sourceKey,
            ).search(site.mangaRule, keyword, cancelToken: token);
          } catch (_) {
            // 与影视/番剧保持一致：前台静默跳过单个失效源，逐源诊断留在设置页。
            return null;
          }
        }, maxConcurrency: 4).listen(
          (List<MangaSummary>? batch) {
            if (!mounted || batch == null) return;
            setState(() {
              _allFailed = false;
              for (final MangaSummary item in batch) {
                if (seen.add(item.itemKey)) {
                  _results.add(item);
                }
              }
            });
          },
          onDone: () {
            if (mounted) setState(() => _searching = false);
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    final List<ParsedSourceSite> mangaSources = ref
        .watch(importedSourcesProvider)
        .where((ManagedSource s) => s.enabled && s.site.isManga)
        .map((ManagedSource s) => s.site)
        .toList();
    final TextTheme text = Theme.of(context).textTheme;
    final Dio dio = ref.watch(macCmsClientProvider).transport;

    if (mangaSources.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 8),
        child: Column(
          children: [
            Icon(
              Icons.auto_stories_outlined,
              size: 56,
              color: context.gemiColors.readableAccent,
            ),
            const SizedBox(height: 14),
            Text(
              '漫画阅读器',
              style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              '零内置漫画源 · 支持导入声明式 JSON / Base58 漫画规则，阅读条漫、单页与日漫双页 RTL。',
              textAlign: TextAlign.center,
              style: text.bodyMedium,
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                SquishPlayButton(
                  '导入漫画规则源',
                  icon: Icons.add_rounded,
                  onPressed: () => showSourceImportSheet(context),
                ),
                OutlinedButton.icon(
                  onPressed: () => context.push(
                    '/manga/read',
                    extra: const MangaReaderLaunchArgs.demo(),
                  ),
                  icon: const Icon(Icons.menu_book_rounded),
                  label: const Text('体验漫画阅读器'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '漫画书库（${mangaSources.length} 个已启用漫画源）',
                style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            TextButton.icon(
              onPressed: () => context.push(
                '/manga/read',
                extra: const MangaReaderLaunchArgs.demo(),
              ),
              icon: const Icon(Icons.menu_book_outlined, size: 18),
              label: const Text('演示阅读器'),
            ),
            IconButton(
              tooltip: '导入漫画源',
              onPressed: () => showSourceImportSheet(context),
              icon: const Icon(Icons.add_circle_outline),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(mangaSources),
                decoration: const InputDecoration(
                  hintText: '搜索漫画名称…',
                  prefixIcon: Icon(Icons.search_rounded),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _searching ? null : () => _search(mangaSources),
              child: const Text('搜漫画'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_searching) const LinearProgressIndicator(),
        if (_hasSearched && !_searching && _results.isEmpty)
          _allFailed
              ? Row(
                  children: [
                    const Expanded(child: Text('漫画源暂时无响应，请稍后重试')),
                    TextButton(
                      onPressed: () => _search(mangaSources),
                      child: const Text('重试'),
                    ),
                  ],
                )
              : const Text('未找到匹配漫画，换个关键词试试。'),
        if (_results.isNotEmpty) ...[
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, box) {
              final int cols = (box.maxWidth / 155).round().clamp(2, 6);
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 14,
                  childAspectRatio: 0.56,
                ),
                itemCount: _results.length,
                itemBuilder: (context, i) {
                  final MangaSummary item = _results[i];
                  return InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => context.push(
                      Uri(
                        pathSegments: [
                          '',
                          'manga',
                          'detail',
                          item.sourceKey,
                          item.mangaId,
                        ],
                      ).toString(),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(18),
                            child: item.coverUrl.isEmpty
                                ? ColoredBox(
                                    color: context.gemiColors.subtleSurface,
                                    child: const Center(
                                      child: Icon(Icons.menu_book_outlined),
                                    ),
                                  )
                                : Image(
                                    image: DioNetworkImage(
                                      item.coverUrl,
                                      dio: dio,
                                      proxyKey: 'manga-cover',
                                      headers: item.headers,
                                    ),
                                    fit: BoxFit.cover,
                                    width: double.infinity,
                                    errorBuilder: (_, _, _) => ColoredBox(
                                      color: context.gemiColors.subtleSurface,
                                      child: const Center(
                                        child: Icon(Icons.menu_book_outlined),
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          item.author.isEmpty ? item.sourceName : item.author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ],
      ],
    );
  }
}
