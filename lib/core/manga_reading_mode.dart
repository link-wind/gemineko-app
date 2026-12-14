/// 纯 Dart 漫画阅读模式枚举（纳入本地偏好、JSON 备份与 WebDAV 同步）。
library;

enum MangaReadingMode {
  webtoon('条漫长滑'),
  single('单页 · 左到右'),
  singleRtl('单页 · 日漫右到左'),
  doubleLtr('双页 · 左到右'),
  doubleRtl('双页 · 日漫右到左'),
  doubleCoverLtr('双页首页单排 · 左到右'),
  doubleCoverRtl('双页首页单排 · 日漫右到左');

  const MangaReadingMode(this.label);
  final String label;

  bool get isWebtoon => this == webtoon;
  bool get isSingle => this == single || this == singleRtl;
  bool get isDouble =>
      this == doubleLtr ||
      this == doubleRtl ||
      this == doubleCoverLtr ||
      this == doubleCoverRtl;
  bool get hasSingleCover =>
      this == doubleCoverLtr || this == doubleCoverRtl;
  bool get isRtl =>
      this == singleRtl || this == doubleRtl || this == doubleCoverRtl;

  /// 在保持当前排版的前提下切换翻页方向（条漫保持不变）。
  MangaReadingMode withRtl(bool rtl) => switch (this) {
    webtoon => webtoon,
    single || singleRtl => rtl ? singleRtl : single,
    doubleLtr || doubleRtl => rtl ? doubleRtl : doubleLtr,
    doubleCoverLtr || doubleCoverRtl => rtl ? doubleCoverRtl : doubleCoverLtr,
  };
}
