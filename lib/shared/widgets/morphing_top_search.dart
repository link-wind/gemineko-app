import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import 'floating_glass_dock.dart';
import 'source_import_sheet.dart';

class MorphingTopSearchController extends ValueNotifier<bool> {
  MorphingTopSearchController() : super(false);
  void open() => value = true;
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
  String query = '';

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
                        child: open
                            ? OverflowBox(
                                alignment: Alignment.centerRight,
                                minWidth: width,
                                maxWidth: width,
                                child: TextField(
                                  autofocus: true,
                                  onChanged: (String text) => setState(
                                    () => query = text.trim().toLowerCase(),
                                  ),
                                  decoration: InputDecoration(
                                    hintText: '搜索片源名称或标识',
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
      );
    },
  );

  Widget matches(WidgetRef ref) {
    final List<ManagedSource> sites = ref.watch(importedSourcesProvider);
    final List<ManagedSource> filtered = sites
        .where(
          (s) =>
              s.site.name.toLowerCase().contains(query) ||
              s.site.sourceKey.toLowerCase().contains(query),
        )
        .toList();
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
          const Text('当前仅匹配本地片源，M1 将接入并发流式检索。'),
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
    );
  }
}
