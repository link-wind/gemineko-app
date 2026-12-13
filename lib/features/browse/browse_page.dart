import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../../shared/widgets/source_import_sheet.dart';

class BrowsePage extends ConsumerStatefulWidget {
  const BrowsePage({super.key});
  @override
  ConsumerState<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends ConsumerState<BrowsePage> {
  int category = 0;
  String? selected;
  String? _lastAppliedExtra;
  static const labels = ['全部', '电影', '剧集', '番剧'];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Object? extra = GoRouterState.of(context).extra;
    if (extra is String && extra != _lastAppliedExtra) {
      _lastAppliedExtra = extra;
      selected = extra;
    } else if (extra == null) {
      _lastAppliedExtra = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<ManagedSource> sites = ref.watch(importedSourcesProvider);
    final List<ManagedSource> enabled = sites.where((s) => s.enabled).toList();
    final String? current = enabled.any((s) => s.site.sourceKey == selected)
        ? selected
        : null;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
          children: [
            SpringSegments(
              labels: labels,
              index: category,
              onChanged: (i) => setState(() => category = i),
            ),
            const SizedBox(height: 32),
            Text('可用片源', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 14),
            if (enabled.isEmpty) ...[
              Text(sites.isEmpty ? '尚未导入外部片源' : '所有片源均已停用，请在设置中启用。'),
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerLeft,
                child: SquishPlayButton(
                  sites.isEmpty ? '导入外部片源' : '管理片源',
                  icon: sites.isEmpty ? Icons.add : Icons.tune,
                  onPressed: () => sites.isEmpty
                      ? showSourceImportSheet(context)
                      : context.go('/settings'),
                ),
              ),
            ] else ...[
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final ManagedSource s in enabled)
                    FilterChip(
                      label: Text(s.site.name, overflow: TextOverflow.ellipsis),
                      selected: s.site.sourceKey == current,
                      onSelected: (bool active) => setState(
                        () => selected = active ? s.site.sourceKey : null,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                '${labels[category]} · 已选 ${current == null ? enabled.length : 1} 个片源。M1 将接入 MacCMS 并发拉取。',
              ),
            ],
          ],
        ),
      ),
    );
  }
}
