/// 纯 Dart 漫画阅读模式枚举（纳入本地偏好、JSON 备份与 WebDAV 同步）。
library;

enum MangaReadingMode {
  webtoon('条漫长滑'),
  single('单页翻页'),
  doubleLtr('双页 · 左到右'),
  doubleRtl('双页 · 日漫右到左');

  const MangaReadingMode(this.label);
  final String label;

  bool get isDouble => this == doubleLtr || this == doubleRtl;
  bool get isRtl => this == doubleRtl;
}
