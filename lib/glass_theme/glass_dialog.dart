import 'package:flutter/cupertino.dart';
import 'package:coriander_player/app_preference.dart';
import 'package:coriander_player/glass_theme/glass_controls.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'glass_presets.dart';

/// Glass 弹窗遮罩：玻璃是透出身后画面的，遮罩压太黑面板就会发灰发闷。
/// Glass 模式只压 12%，与底部表单保持一致；非 Glass 模式返回 null 走默认遮罩。
Color? glassDialogBarrierColor() => AppPreference.instance.glassActive
    ? Colors.black.withValues(alpha: 0.12)
    : null;

/// Glass 风格弹窗容器
///
/// 替代 Material 的 [Dialog] / [AlertDialog]，将内容包裹在 [GlassContainer] 中，
/// 配合 [sheetSettings] 玻璃预设，提供统一的液态玻璃弹窗外观。
///
/// 用法：
/// ```dart
/// showDialog(
///   context: context,
///   barrierColor: Colors.black54,
///   builder: (context) => GlassDialog(
///     title: '标题',
///     actions: [...],
///     child: ...,
///   ),
/// );
/// ```
class GlassDialog extends StatelessWidget {
  const GlassDialog({
    super.key,
    this.title,
    this.titleWidget,
    required this.child,
    this.actions = const [],
    this.width,
    this.height,
    this.padding = const EdgeInsets.all(20.0),
    this.showCloseButton = false,
    this.onClose,
  });

  final String? title;
  final Widget? titleWidget;
  final Widget child;
  final List<Widget> actions;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry padding;
  final bool showCloseButton;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isMobile = MediaQuery.of(context).size.width < 600;
    // 键盘避让：弹窗整体上移，并缩减最大高度避免顶部被截断
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;

    return AnimatedPadding(
      padding: EdgeInsets.only(bottom: viewInsetsBottom),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      child: Center(
        child: GlassContainer(
          useOwnLayer: true,
          // 与底部表单一致用 standard：premium 走全管线着色器抓纹理，模态弹窗在
          // 部分真机上会触发 performance budget exceeded，面板发暗发灰。
          quality: GlassQuality.standard,
          shape: const LiquidRoundedSuperellipse(borderRadius: 24),
          settings: dialogSettings(glassIsDark(context)),
          child: ColoredBox(
            color: scheme.surface.withValues(alpha: 0.28),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: width ?? (isMobile ? double.infinity : 480),
                maxHeight:
                    (height ?? MediaQuery.of(context).size.height * 0.85) -
                        viewInsetsBottom,
              ),
              child: Padding(
                padding: padding,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (titleWidget != null)
                      titleWidget!
                    else if (title != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16.0),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                title!,
                                style: TextStyle(
                                  color: scheme.onSurface,
                                  fontSize: 18.0,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (showCloseButton)
                              GlassButton(
                                icon: const Icon(
                                    fill: 1, CupertinoIcons.xmark, size: 18),
                                iconSize: 18,
                                width: 36,
                                height: 36,
                                useOwnLayer: true,
                                onTap: onClose ?? () => Navigator.pop(context),
                              ),
                          ],
                        ),
                      ),
                    // 玻璃容器不是 Material，TextField / InkWell / Dropdown 等
                    // 需要一个 Material 祖先才能正常绘制与响应，这里透明包一层。
                    Flexible(
                      child: Material(
                        type: MaterialType.transparency,
                        child: child,
                      ),
                    ),
                    if (actions.isNotEmpty) ...[
                      const SizedBox(height: 16.0),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: actions.expand((w) sync* {
                          yield w;
                          yield const SizedBox(width: 8.0);
                        }).toList()
                          ..removeLast(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Glass 风格的文本按钮（弹窗操作按钮）
///
/// 使用 [GlassButton.custom] 承载图标 + 文字组合内容。
class GlassDialogButton extends StatelessWidget {
  const GlassDialogButton({
    super.key,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.destructive = false,
    this.icon,
    this.isLoading = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool primary;
  final bool destructive;
  final IconData? icon;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDisabled = onTap == null;
    final Color baseColor = destructive
        ? scheme.error
        : (primary ? scheme.primary : scheme.onSurface);
    final textColor =
        isDisabled ? scheme.onSurface.withValues(alpha: 0.4) : baseColor;

    final children = <Widget>[
      if (isLoading)
        SizedBox(
          width: 16,
          height: 16,
          child: AppSpinner(strokeWidth: 2, color: textColor),
        )
      else if (icon != null)
        Icon(fill: 1, icon, size: 18, color: textColor),
      if (isLoading || icon != null) const SizedBox(width: 6),
      Text(
        label,
        style: TextStyle(
          color: textColor,
          fontWeight:
              (primary || destructive) ? FontWeight.w600 : FontWeight.normal,
        ),
      ),
    ];

    return GlassButton.custom(
      onTap: onTap ?? () {},
      enabled: !isDisabled,
      style: (primary || destructive)
          ? GlassButtonStyle.prominent
          : GlassButtonStyle.filled,
      glowColor: destructive
          ? scheme.error.withValues(alpha: 0.25)
          : (primary ? scheme.primary.withValues(alpha: 0.2) : null),
      shape: const LiquidRoundedSuperellipse(borderRadius: 12),
      height: 40,
      useOwnLayer: true,
      stretch: 0.15,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16.0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      ),
    );
  }
}
