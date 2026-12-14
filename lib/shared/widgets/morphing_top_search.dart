import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../protocols/maccms/cinema_aggregator.dart';
import 'catalog.dart';
import 'floating_glass_dock.dart';
import 'source_import_sheet.dart';

class MorphingTopSearchController extends ValueNotifier<bool> {
  MorphingTopSearchController() : super(false);
  String keyword = '';
  bool autoSearch = false;
  void open() => openWithQuery('', autoSearch: false);
  void openWithQuery(String keyword, {bool autoSearch = true}) {
    this.keyword = keyword.trim();
    this.autoSearch = autoSearch;
    if (value) {
      notifyListeners();
    } else {
      value = true;
    }
  }

  void close() => value = false;
}

class MorphingTopSearchOverlay extends ConsumerStatefulWidget {
  const MorphingTopSearchOverlay({super.key, required this.controller});
  final MorphingTopSearchController controller;
  @override
  ConsumerState<MorphingTopSearchOverlay> createState() =>
      _MorphingTopSearchOverlayState();
}

class _MorphingTopSearchOverlayState
    extends ConsumerState<MorphingTopSearchOverlay> {
  final input = TextEditingController();
  final FocusNode overlayFocus = FocusNode();
  final FocusNode inputFocus = FocusNode();
  String query = '';
  final hits = <SearchHit>[];
  int failures = 0;
  int done = 0, total = 0;
  StreamSubscription<SourceSearchEvent>? subscription;
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_visibility);
  }

  void _visibility() {
    clear();
    if (!widget.controller.value) {
      if (overlayFocus.hasFocus) overlayFocus.unfocus();
      if (inputFocus.hasFocus) inputFocus.unfocus();
      return;
    }
    query = widget.controller.keyword;
    input.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    if (widget.controller.autoSearch) {
      // 日历自动搜片时聚焦覆盖层本身，既不弹移动端软键盘，又能确保桌面 Esc 立即关闭。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.controller.value) overlayFocus.requestFocus();
      });
      search();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.controller.value) inputFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_visibility);
    input.dispose();
    overlayFocus.dispose();
    inputFocus.dispose();
    clear();
    super.dispose();
  }

  void clear() {
    subscription?.cancel();
    subscription = null;
    done = total = 0;
    hits.clear();
    failures = 0;
  }

  void search() {
    final sources = ref
        .read(importedSourcesProvider)
        .where((s) => s.enabled)
        .map((s) => s.site)
        .toList();
    if (query.isEmpty || sources.isEmpty) return;
    if (inputFocus.hasFocus) inputFocus.unfocus();
    overlayFocus.requestFocus();
    setState(() {
      clear();
      total = sources.length;
    });
    subscription = ref
        .read(cinemaAggregatorProvider)
        .searchStream(sources, query)
        .listen((event) {
          if (!mounted) return;
          setState(() {
            done++;
            hits.addAll(event.hits);
            if (event.status.status != 'OK') failures++;
          });
        });
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: widget.controller,
    builder: (context, open, child) {
      return PopScope(
        canPop: !open,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) widget.controller.close();
        },
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape):
                widget.controller.close,
          },
          child: Focus(
            focusNode: overlayFocus,
            canRequestFocus: open,
            child: LayoutBuilder(
              builder: (context, box) {
              final double width = (box.maxWidth - 36).clamp(48, 680);
              return Stack(
                children: [
                  Positioned.fill(
                    key: const ValueKey<String>('search-backdrop'),
                    child: IgnorePointer(
                      ignoring: !open,
                      child: AnimatedOpacity(
                        duration: GemiNekoMotion.fast,
                        curve: GemiNekoMotion.smoothOut,
                        opacity: open ? 1 : 0,
                        child: GestureDetector(
                          onTap: widget.controller.close,
                          child: const ColoredBox(color: Colors.black38),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    key: const ValueKey<String>('search-bar'),
                    right: 18,
                    top: 12,
                    child: AnimatedContainer(
                      key: const ValueKey<String>('morphing-search-container'),
                      width: open ? width : 48,
                      height: 48,
                      duration: GemiNekoMotion.medium,
                      curve: GemiNekoMotion.smoothOut,
                      child: GlassPanel(
                        radius: 24,
                        blurSigma: 14,
                        elevated: true,
                        child: open
                            ? OverflowBox(
                                alignment: Alignment.centerRight,
                                minWidth: width,
                                maxWidth: width,
                                child: TextField(
                                  controller: input,
                                  focusNode: inputFocus,
                                  autofocus: !widget.controller.autoSearch,
                                  textInputAction: TextInputAction.search,
                                  onSubmitted: (_) => search(),
                                  onChanged: (String text) => setState(() {
                                    clear();
                                    query = text.trim();
                                  }),
                                  decoration: InputDecoration(
                                    hintText: '搜片或匹配片源标识',
                                    border: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    prefixIcon: const Icon(
                                      Icons.search_rounded,
                                    ),
                                    suffixIcon: IconButton(
                                      tooltip: '关闭搜索',
                                      onPressed: widget.controller.close,
                                      icon: const Icon(Icons.close_rounded),
                                    ),
                                  ),
                                ),
                              )
                            : IconButton(
                                tooltip: '搜索',
                                icon: const Icon(Icons.search_rounded),
                                onPressed: () {
                                  query = '';
                                  widget.controller.open();
                                },
                              ),
                      ),
                    ),
                  ),
                  if (open && box.maxHeight > 84)
                    Positioned(
                      key: const ValueKey<String>('search-results'),
                      top: 70,
                      right: 18,
                      width: width,
                      child: TweenAnimationBuilder<double>(
                        duration: GemiNekoMotion.fast,
                        curve: GemiNekoMotion.smoothOut,
                        tween: Tween(begin: 0, end: 1),
                        builder: (context, t, child) => Opacity(
                          opacity: t,
                          child: Transform.translate(
                            offset: Offset(0, 12 * (1 - t)),
                            child: child,
                          ),
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: box.maxHeight - 84,
                          ),
                          child: GlassPanel(
                            radius: 24,
                            blurSigma: 16,
                            elevated: true,
                            child: Consumer(
                              builder: (context, ref, _) => matches(ref),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        ),
      );
    },
  );

  Widget matches(WidgetRef ref) {
    final List<ManagedSource> sites = ref.watch(importedSourcesProvider);
    final keyword = query.toLowerCase();
    final filtered = sites.where(
      (s) =>
          s.site.name.toLowerCase().contains(keyword) ||
          s.site.sourceKey.toLowerCase().contains(keyword),
    );
    final clusters = ref.watch(cinemaAggregatorProvider).clusterHits(hits);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(18),
      children: [
        if (sites.isEmpty) ...[
          const Text('尚未导入外部片源'),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () {
              widget.controller.close();
              showSourceImportSheet(context);
            },
            icon: const Icon(Icons.add),
            label: const Text('导入外部片源'),
          ),
        ] else ...[
          if (total > 0) ...[
            Text('$done / $total 源'),
            LinearProgressIndicator(value: done / total),
            if (done == total && hits.isEmpty)
              if (failures == total) ...[
                const Text('片源暂时无响应，请稍后重试'),
                TextButton(onPressed: search, child: const Text('重试')),
              ] else
                const Text('没有找到匹配作品'),
            for (final cluster in clusters)
              Card(
                child: ListTile(
                  title: Text(
                    cluster.primary.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      cluster.primary.year,
                      cluster.primary.typeName,
                      cluster.primary.remarks,
                    ].where((s) => s.isNotEmpty).join(' · '),
                  ),
                  trailing: Chip(label: Text('${cluster.hits.length} 源')),
                  onTap: () {
                    widget.controller.close();
                    openDetail(
                      context,
                      cluster.primary.sourceKey,
                      cluster.primary.vodId,
                      alternatives: cluster.hits,
                    );
                  },
                ),
              ),
          ] else ...[
            if (sites.any((s) => s.enabled))
              FilledButton.icon(
                onPressed: query.isEmpty ? null : search,
                icon: const Icon(Icons.search),
                label: const Text('全源并发搜片'),
              ),
            const SizedBox(height: 12),
            const Text('本地片源'),
            if (filtered.isEmpty) const ListTile(title: Text('未找到匹配片源')),
            for (final ManagedSource source in filtered)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(source.site.name),
                subtitle: Text(source.site.sourceKey),
                trailing: Text(source.enabled ? '已启用' : '已停用'),
              ),
          ],
        ],
      ],
    );
  }
}
