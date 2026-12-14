import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../protocols/maccms/subscription_parser.dart';
import 'expressive_buttons.dart';

Future<void> showSourceImportSheet(BuildContext context) async {
  final String? report = await showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    sheetAnimationStyle: const AnimationStyle(
      duration: GemiNekoMotion.medium,
      reverseDuration: GemiNekoMotion.fast,
    ),
    builder: (context) => const _SourceSheet(),
  );
  if (context.mounted && report != null) {
    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已载入 · $report'),
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(16, 0, 16, wide ? 24 : 110),
        ),
      );
  }
}

class _SourceSheet extends ConsumerStatefulWidget {
  const _SourceSheet();
  @override
  ConsumerState<_SourceSheet> createState() => _SourceSheetState();
}

class _SourceSheetState extends ConsumerState<_SourceSheet>
    with SingleTickerProviderStateMixin {
  final TextEditingController input = TextEditingController();
  late final AnimationController entrance = AnimationController.unbounded(
    vsync: this,
  )..animateWith(SpringSimulation(GemiNekoMotion.defaultSpatial, 0, 1, 0));
  SubscriptionParseResult? result;
  String? error;

  bool showRejectedDetails = false;

  @override
  void dispose() {
    entrance.dispose();
    input.dispose();
    super.dispose();
  }

  void parse(String value) {
    setState(() {
      error = null;
      result = null;
      try {
        final SubscriptionParseResult parsed = SubscriptionParser.parseRaw(
          value,
        );
        result = parsed;
        if (parsed.sites.isEmpty) {
          error = parsed.rejected.isEmpty
              ? '没有可用片源，请检查订阅内容。'
              : '$report · 全部条目均未通过校验，请查看下方原因。';
          showRejectedDetails = parsed.rejected.isNotEmpty;
        }
      } on FormatException catch (e) {
        error = e.message;
        showRejectedDetails = false;
      }
    });
  }

  String get report =>
      '有效 ${result!.sites.length} · 忽略 ${result!.rejected.length}';

  Future<void> paste() async {
    try {
      final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted) return;
      input.text = data?.text ?? '';
      parse(input.text);
    } on PlatformException {
      if (mounted) {
        setState(() {
          error = '无法读取剪贴板，请手动粘贴。';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => SlideTransition(
    position: Tween<Offset>(
      begin: const Offset(0, 0.25),
      end: Offset.zero,
    ).animate(entrance),
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        22,
        0,
        22,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('导入订阅', style: Theme.of(context).textTheme.headlineSmall),
                TextButton.icon(
                  onPressed: paste,
                  icon: const Icon(Icons.content_paste_rounded),
                  label: const Text('从剪贴板粘贴'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '支持 MoonTV、TVBox、LibreTV、Kazumi 规则、声明式漫画规则及 Base58 / Base64。\n相同地址会更新并保留启停状态，重名标识自动区分，保存在本机。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: input,
              minLines: 4,
              maxLines: 7,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: parse,
              decoration: const InputDecoration(hintText: '粘贴订阅文本或 JSON'),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            error ??
                                (result == null ? '仅在本机解析，不发送网络请求。' : report),
                            style: TextStyle(
                              color: error == null
                                  ? null
                                  : Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                      if (result != null && result!.rejected.isNotEmpty)
                        TextButton(
                          onPressed: () => setState(
                            () => showRejectedDetails = !showRejectedDetails,
                          ),
                          child: Text(
                            showRejectedDetails ? '收起忽略原因' : '查看忽略原因',
                          ),
                        ),
                    ],
                  ),
                  if (result != null && result!.sites.isNotEmpty)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 108),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: result!.sites.length,
                        itemBuilder: (_, i) {
                          final site = result!.sites[i];
                          return Row(
                            children: [
                              Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  site.isManga
                                      ? '漫画源'
                                      : site.isKazumi
                                      ? 'Kazumi'
                                      : 'MacCMS',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  site.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  if (showRejectedDetails &&
                      result != null &&
                      result!.rejected.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.all(10),
                      constraints: const BoxConstraints(maxHeight: 120),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        color: Theme.of(context).colorScheme.errorContainer
                            .withValues(alpha: 0.35),
                      ),
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final RejectedSourceSite item
                                in result!.rejected)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  '• ${item.key}：${item.reason}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SquishPlayButton(
              '解析并载入',
              icon: Icons.add_rounded,
              onPressed: result == null || error != null
                  ? null
                  : () {
                      ref
                          .read(importedSourcesProvider.notifier)
                          .importSites(result!.sites);
                      Navigator.pop(context, report);
                    },
            ),
          ],
        ),
      ),
    ),
  );
}
