enum Anime4kPreset {
  off('关闭', []),
  modeA('模式 A · 轻量清晰', [_sharp]),
  modeB('模式 B · 动漫降噪', [_clamp, _restore]),
  modeC('模式 C · 高清锐化', [_clamp, _restore, _sharp]);

  const Anime4kPreset(this.label, this.files);
  final String label;
  final List<String> files;
  static const _clamp = 'anime4k_clamp_highlights.glsl',
      _restore = 'anime4k_restore_lines.glsl',
      _sharp = 'anime4k_upscale_sharp.glsl';
}
