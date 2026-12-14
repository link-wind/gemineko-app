/// 声明式漫画详情与章节选话页。
library;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../data/db/app_database.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../../protocols/maccms/subscription_parser.dart';
import '../../protocols/manga/manga_client.dart';
import '../../protocols/manga/manga_rule.dart';
import '../../shared/widgets/catalog.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../../shared/widgets/proxied_image.dart';
import 'manga_reader_page.dart';

final _mangaDetailProvider = FutureProvider.autoDispose
    .family<MangaDetail, (ParsedSourceSite, String)>((ref, key) {
      final CancelToken token = CancelToken();
      ref.onDispose(token.cancel);
      final MangaSourceRule rule = key.$1.mangaRule;
      final MangaClient client = MangaClient(
        dio: rule.useProxy
            ? ref.watch(metadataDioProvider)
            : ref.watch(macCmsClientProvider).transport,
        sourceKey: key.$1.sourceKey,
      );
      return client.fetchDetail(rule, key.$2, cancelToken: token);
    }, retry: (_, _) => null);

class MangaDetailPage extends ConsumerStatefulWidget {
  const MangaDetailPage({
    super.key,
    required this.sourceKey,
    required this.mangaId,
  });

  final String sourceKey;
  final String mangaId;

  @override
  ConsumerState<MangaDetailPage> createState() => _MangaDetailPageState();
}

class _MangaDetailPageState extends ConsumerState<MangaDetailPage> {
  bool _reversed = false;

  void _openReader(
    MangaDetail detail,
    MangaSourceRule rule,
    int chapterIndex, {
    int initialPage = 0,
  }) {
    context.push(
      '/manga/read',
      extra: MangaReaderLaunchArgs(
        detail: detail,
        rule: rule,
        chapterIndex: chapterIndex,
        initialPage: initialPage,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ParsedSourceSite? site = ref
        .watch(importedSourcesProvider)
        .where(
          (ManagedSource s) =>
              s.enabled &&
              s.site.isManga &&
              s.site.sourceKey == widget.sourceKey,
        )
        .firstOrNull
        ?.site;

    final provider = site == null
        ? null
        : _mangaDetailProvider((site, widget.mangaId));

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 940),
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    tooltip: '返回',
                    onPressed: () => context.canPop()
                        ? context.pop()
                        : context.go('/discover'),
                    icon: const Icon(Icons.arrow_back),
                  ),
                ),
                if (provider == null)
                  Recovery(
                    '漫画源不存在或已停用，请在设置中恢复',
                    retry: () => context.go('/settings'),
                    switchLabel: '管理源',
                  )
                else
                  ref
                      .watch(provider)
                      .when(
                        skipLoadingOnRefresh: false,
                        loading: () =>
                            const Center(child: CircularProgressIndicator()),
                        error: (e, _) => Recovery(
                          MacCmsClient.safeErrorSummary(e),
                          retry: () => ref.invalidate(provider),
                          switchLabel: '管理源',
                        ),
                        data: (MangaDetail detail) => _buildContent(
                          context,
                          detail,
                          site!.mangaRule,
                        ),
                      ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    MangaDetail detail,
    MangaSourceRule rule,
  ) {
    final bool saved = ref
        .watch(favoritesProvider)
        .any((Favorite f) => f.itemKey == detail.itemKey);
    final WatchProgressData? prev = ref
        .watch(watchHistoryProvider)
        .where((WatchProgressData h) => h.itemKey == detail.itemKey)
        .firstOrNull;
    final int resumeChapterIdx = prev == null || detail.chapters.isEmpty
        ? 0
        : (prev.episodeOrdinal - 1).clamp(0, detail.chapters.length - 1);
    final int resumePage = prev == null ? 0 : (prev.positionMs - 1).clamp(0, 999);
    final List<MangaChapter> ordered = _reversed
        ? detail.chapters.reversed.toList()
        : detail.chapters;
    final PlayerAndNetworkPrefs prefs = ref.watch(playerPrefsProvider);
    final Dio dio = detail.useProxy
        ? ref.watch(metadataDioProvider)
        : ref.watch(macCmsClientProvider).transport;
    final String proxyTag = detail.useProxy && prefs.proxySplitEnabled
        ? 'manga-cover-proxy-${prefs.metadataProxyUrl}'
        : 'manga-cover';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: (MediaQuery.sizeOf(context).width * 0.30).clamp(92, 200),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: detail.coverUrl.isEmpty
                      ? ColoredBox(
                          color: context.gemiColors.subtleSurface,
                          child: const Center(child: Icon(Icons.menu_book)),
                        )
                      : Image(
                          image: DioNetworkImage(
                            detail.coverUrl,
                            dio: dio,
                            proxyKey: proxyTag,
                            headers: detail.headers,
                          ),
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => ColoredBox(
                            color: context.gemiColors.subtleSurface,
                            child: const Center(child: Icon(Icons.menu_book)),
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    detail.title,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (detail.author.isNotEmpty) Text('作者：${detail.author}'),
                  Text(
                    '${detail.sourceName} · 共 ${detail.chapters.length} 话',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SquishPlayButton(
              prev != null ? '继续阅读' : '开始阅读',
              icon: Icons.auto_stories_rounded,
              onPressed: detail.chapters.isEmpty
                  ? null
                  : () => _openReader(
                      detail,
                      rule,
                      resumeChapterIdx,
                      initialPage: prev != null ? resumePage : 0,
                    ),
            ),
            MorphIconButton(
              active: saved,
              icon: saved ? Icons.bookmark : Icons.bookmark_border,
              tooltip: saved ? '取消收藏' : '收藏',
              onPressed: () =>
                  ref.read(favoritesProvider.notifier).toggleManga(detail),
            ),
          ],
        ),
        if (detail.summary.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(detail.summary),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Text(
                '章节列表',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            TextButton.icon(
              onPressed: () => setState(() => _reversed = !_reversed),
              icon: Icon(
                _reversed ? Icons.arrow_upward : Icons.arrow_downward,
                size: 16,
              ),
              label: Text(_reversed ? '倒序' : '正序'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (detail.chapters.isEmpty)
          const Text('该漫画暂未提取到章节，请检查漫画规则。')
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final MangaChapter ch in ordered)
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _openReader(detail, rule, ch.ordinal - 1),
                  child: AnimatedContainer(
                    duration: GemiNekoMotion.fast,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: prev?.episodeOrdinal == ch.ordinal
                          ? context.gemiColors.accentSoft
                          : context.gemiColors.subtleSurface,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(ch.title),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
