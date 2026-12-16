/// GemiNeko 统一设计底座组件：分组容器卡、标题头、桌面悬停+按压缩放交互容器与磨砂角标。
library;

import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';

/// 克制的 Forui / shadcn 风格分组表面卡片（14px 同心圆角 + 0.5px 发丝微边 + 浅色弥散微影）。
class GemiSectionCard extends StatelessWidget {
  const GemiSectionCard({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    this.showDividers = false,
    this.dividerIndent = 0,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final bool showDividers;
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final List<Widget> items = showDividers
        ? <Widget>[
            for (int i = 0; i < children.length; i++) ...[
              children[i],
              if (i < children.length - 1)
                Divider(
                  height: 1,
                  thickness: 0.55,
                  indent: dividerIndent,
                  color: gemi.glassBorder,
                ),
            ],
          ]
        : children;
    return Material(
      color: gemi.elevatedSurface,
      surfaceTintColor: Colors.transparent,
      elevation: isDark ? 0 : 1,
      shadowColor: const Color(0x0D09090B),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: gemi.glassBorder, width: 0.6),
      ),
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: items,
        ),
      ),
    );
  }
}

/// 章节级分区标题（Semibold 克制字重 + 充裕顶部呼吸留白）。
class GemiSectionHeader extends StatelessWidget {
  const GemiSectionHeader(
    this.title, {
    super.key,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(2, 26, 2, 10),
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.15,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: text.bodySmall),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// 海报与内容卡片统一交互容器：移动端按压缩放 + macOS/桌面端悬停微浮起与边框高光。
class GemiInteractiveSurface extends StatefulWidget {
  const GemiInteractiveSurface({
    super.key,
    required this.child,
    this.onTap,
    this.borderRadius = 18,
    this.enableHoverLift = true,
    this.haptic = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double borderRadius;
  final bool enableHoverLift;
  final bool haptic;

  @override
  State<GemiInteractiveSurface> createState() => _GemiInteractiveSurfaceState();
}

class _GemiInteractiveSurfaceState extends State<GemiInteractiveSurface> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bool reduced = MediaQuery.disableAnimationsOf(context);
    final double scale = reduced
        ? 1.0
        : _pressed
        ? 0.968
        : (_hovered && widget.enableHoverLift ? 1.018 : 1.0);
    final BorderRadius radius = BorderRadius.circular(widget.borderRadius);

    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: AnimatedScale(
        scale: scale,
        duration: reduced ? Duration.zero : GemiNekoMotion.fast,
        curve: _pressed ? GemiNekoMotion.smoothOut : GemiNekoMotion.springOvershoot,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onTap: widget.onTap == null
                ? null
                : () {
                    if (widget.haptic) HapticFeedback.selectionClick();
                    widget.onTap!();
                  },
            onHighlightChanged: (bool v) {
              if (_pressed != v) setState(() => _pressed = v);
            },
            child: AnimatedContainer(
              duration: reduced ? Duration.zero : GemiNekoMotion.fast,
              curve: GemiNekoMotion.smoothOut,
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: _hovered && widget.enableHoverLift
                    ? <BoxShadow>[
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.16),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ]
                    : null,
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// 海报右上/左上统一半透明深底微标（评分 / 集数 / 协议 / 清晰度）。
class GemiMediaBadge extends StatelessWidget {
  const GemiMediaBadge(
    this.label, {
    super.key,
    this.icon,
    this.accent = false,
  });

  final String label;
  final IconData? icon;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final Color bg = accent ? gemi.accent : const Color(0xE009090B);
    final Color fg = accent
        ? GemiNekoTheme.contrastForeground(bg)
        : Colors.white;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: Colors.white.withValues(alpha: accent ? 0.20 : 0.12),
          width: 0.5,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 11, color: fg),
              const SizedBox(width: 3),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: fg,
                  fontSize: 10.5,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 轻盈高对比 Forui / shadcn 筛选胶囊（实色背板抗氛围光穿透，选中态反色醒目且保留键盘焦点环）。
class GemiFilterPill extends StatefulWidget {
  const GemiFilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.leading,
    this.trailing,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;
  final Widget? trailing;

  @override
  State<GemiFilterPill> createState() => _GemiFilterPillState();
}

class _GemiFilterPillState extends State<GemiFilterPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final Color bg = widget.selected
        ? gemi.controlAccent
        : gemi.elevatedSurface;
    final Color fg = widget.selected
        ? GemiNekoTheme.contrastForeground(bg)
        : gemi.mutedText;
    final BorderRadius radius = BorderRadius.circular(9);
    final Color onSurface = Theme.of(context).colorScheme.onSurface;
    final Color focusRingColor = widget.selected
        ? (GemiNekoTheme.contrastRatio(onSurface, bg) >= 3.0 ? onSurface : fg)
        : gemi.readableAccent;
    final BorderSide border = _focused
        ? BorderSide(color: focusRingColor, width: 1.8)
        : widget.selected
        ? BorderSide.none
        : BorderSide(color: gemi.glassBorder, width: 0.65);
    // 选中态悬停朝远离前景色的方向微移背景亮度（深字提亮、浅字压暗），保证对比度只增不减；
    // 焦点态仅使用 1.8px 高对比描边，避免双层半透明叠加拉低对比度。
    final Color hoverTint = widget.selected
        ? (fg.computeLuminance() < 0.5
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.08))
        : fg.withValues(alpha: 0.05);
    return Semantics(
      button: true,
      selected: widget.selected,
      child: Material(
        color: bg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: radius, side: border),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: radius,
          focusColor: Colors.transparent,
          hoverColor: hoverTint,
          onFocusChange: (bool value) {
            if (value != _focused) setState(() => _focused = value);
          },
          onTap: () {
            HapticFeedback.selectionClick();
            widget.onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 34),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              child: IconTheme.merge(
                data: IconThemeData(color: fg, size: 14),
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.2,
                    fontWeight: FontWeight.w500,
                    color: fg,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      ?widget.leading,
                      Flexible(
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.2,
                            fontWeight: widget.selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: fg,
                          ),
                        ),
                      ),
                      ?widget.trailing,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 详情页统一等高次级操作键（42px 高度、10px 圆角、发丝微边，含禁用样式、键盘焦点环与去重语义）。
class GemiActionButton extends StatefulWidget {
  const GemiActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.active = false,
    this.tooltip,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool active;
  final String? tooltip;

  @override
  State<GemiActionButton> createState() => _GemiActionButtonState();
}

class _GemiActionButtonState extends State<GemiActionButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool enabled = widget.onPressed != null;
    final Color fg = !enabled
        ? gemi.mutedText.withValues(alpha: 0.55)
        : widget.active
        ? gemi.readableAccent
        : Theme.of(context).colorScheme.onSurface;
    final Color bg = enabled
        ? gemi.subtleSurface
        : gemi.subtleSurface.withValues(alpha: 0.55);
    final BorderRadius radius = BorderRadius.circular(10);
    final BorderSide side = _focused && enabled
        ? BorderSide(color: gemi.readableAccent, width: 1.8)
        : BorderSide(
            color: !enabled
                ? gemi.glassBorder.withValues(alpha: 0.40)
                : widget.active
                ? gemi.readableAccent.withValues(alpha: 0.45)
                : gemi.glassBorder,
            width: 0.7,
          );
    final Widget button = Semantics(
      button: true,
      enabled: enabled,
      selected: widget.active,
      label: widget.tooltip ?? widget.label,
      child: Material(
        color: bg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: radius, side: side),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: radius,
          focusColor: fg.withValues(alpha: 0.16),
          hoverColor: fg.withValues(alpha: 0.08),
          onFocusChange: (bool value) {
            if (value != _focused) setState(() => _focused = value);
          },
          onTap: !enabled
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  widget.onPressed!();
                },
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 42),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 10,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(widget.icon, size: 16, color: fg),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.2,
                          fontWeight: FontWeight.w500,
                          color: fg,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return widget.tooltip == null
        ? button
        : Tooltip(message: widget.tooltip!, child: button);
  }
}

/// Apple Settings / Forui 风格 28×28 圆角图标徽章（OLED 纯黑下使用实色次级表面与发丝边）。
class GemiIconBadge extends StatelessWidget {
  const GemiIconBadge(this.icon, {super.key, this.color});

  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color tint = color ?? gemi.readableAccent;
    final Color bg = gemi.isOled
        ? gemi.subtleSurface
        : tint.withValues(alpha: isDark ? 0.16 : 0.11);
    final Color worstBg = GemiNekoTheme.alphaComposite(bg, gemi.elevatedSurface);
    final Color iconFg = GemiNekoTheme.contrastRatio(tint, worstBg) >= 4.5
        ? tint
        : GemiNekoTheme.contrastForeground(worstBg);
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(7.5),
        border: Border.all(
          color: gemi.isOled
              ? gemi.glassBorder
              : tint.withValues(alpha: isDark ? 0.24 : 0.16),
          width: 0.55,
        ),
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: 15, color: iconFg),
    );
  }
}

/// Apple Settings / Forui 风格分组设置行（28×28 图标徽章 + 清晰右侧当前值与指示箭头）。
class GemiSettingsTile extends StatelessWidget {
  const GemiSettingsTile({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconColor,
    this.leading,
    this.detail,
    this.trailing,
    this.onTap,
    this.enabled = true,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;
  final Widget? leading;
  final String? detail;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final TextTheme text = Theme.of(context).textTheme;
    final bool interactive = enabled && onTap != null;
    final bool isControl = onTap != null || !enabled;
    final Widget? prefix =
        leading ?? (icon == null ? null : GemiIconBadge(icon!, color: iconColor));
    final Widget? suffix =
        trailing ??
        (interactive
            ? Icon(FLucideIcons.chevronRight, size: 16, color: gemi.mutedText)
            : null);
    final double detailMaxWidth = (MediaQuery.sizeOf(context).width * 0.32)
        .clamp(84.0, 132.0);

    final Widget content = Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: interactive ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (prefix != null) ...[prefix, const SizedBox(width: 12)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: text.titleSmall?.copyWith(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        color: enabled
                            ? Theme.of(context).colorScheme.onSurface
                            : gemi.mutedText,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: text.bodySmall?.copyWith(
                          fontSize: 12.5,
                          color: gemi.mutedText,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (detail != null && detail!.isNotEmpty) ...[
                const SizedBox(width: 8),
                Flexible(
                  flex: 0,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: detailMaxWidth),
                    child: Text(
                      detail!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: text.bodySmall?.copyWith(
                        fontSize: 13,
                        color: gemi.mutedText,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              if (suffix != null) ...[const SizedBox(width: 6), suffix],
            ],
          ),
        ),
      ),
    );
    if (!isControl) return content;
    return Semantics(button: true, enabled: enabled, child: content);
  }
}

/// Forui 原生 [FSwitch] 分组开关行（单一语义与单一键盘焦点，保留开关拖动与整行点击）。
class GemiSwitchTile extends StatelessWidget {
  const GemiSwitchTile({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconColor,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final TextTheme text = Theme.of(context).textTheme;
    final bool enabled = onChanged != null;
    final FSwitchStyle calibratedStyle = GemiNekoTheme.buildSwitchStyle(
      gemi,
      isDark: isDark,
    );
    return Semantics(
      container: true,
      toggled: value,
      enabled: enabled,
      label: title,
      hint: subtitle,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: enabled ? () => onChanged!(!value) : null,
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    GemiIconBadge(icon!, color: iconColor),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: text.titleSmall?.copyWith(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                            color: enabled
                                ? Theme.of(context).colorScheme.onSurface
                                : gemi.mutedText,
                          ),
                        ),
                        if (subtitle != null && subtitle!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            style: text.bodySmall?.copyWith(
                              fontSize: 12.5,
                              color: gemi.mutedText,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  ExcludeFocus(
                    child: IgnorePointer(
                      ignoring: !enabled,
                      child: FSwitch(
                        style: calibratedStyle,
                        value: value,
                        enabled: enabled,
                        onChange: onChanged,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
