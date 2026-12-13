import 'package:material_ui/material_ui.dart';

import '../../shared/widgets/expressive_buttons.dart';

class ShelfPage extends StatefulWidget {
  const ShelfPage({super.key});
  @override
  State<ShelfPage> createState() => _ShelfPageState();
}

class _ShelfPageState extends State<ShelfPage> {
  int index = 0;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
        children: [
          SpringSegments(
            labels: const ['在看', '已看', '历史'],
            index: index,
            onChanged: (i) => setState(() => index = i),
          ),
          const SizedBox(height: 72),
          Icon(
            [Icons.bookmark_border, Icons.task_alt, Icons.history][index],
            size: 56,
          ),
          const SizedBox(height: 20),
          Text(
            const ['还没有在看的影片', '还没有已看完的影片', '还没有观看记录'][index],
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          const Text(
            'M1 将用本地 SQLite 保存收藏和观看进度。\nJSON 备份将在 M2 开放。',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 22),
          const Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            children: [
              OutlinedButton(onPressed: null, child: Text('导入备份')),
              OutlinedButton(onPressed: null, child: Text('导出备份')),
            ],
          ),
        ],
      ),
    ),
  );
}
