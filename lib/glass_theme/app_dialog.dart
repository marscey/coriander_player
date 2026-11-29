import 'package:coriander_player/app_preference.dart';
import 'package:coriander_player/glass_theme/glass_dialog.dart';
import 'package:coriander_player/glass_theme/glass_presets.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    hide GlassDialog;

/// 弹窗统一入口：Glass 模式自动套用提亮后的玻璃遮罩（12% 黑），
/// 非 Glass 模式走系统默认遮罩。新弹窗一律用这个方法打开，不要再手写 barrierColor。
///
/// 命名避开 Flutter Material 自带的 `showAdaptiveDialog`。
Future<T?> showGlassAwareDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  bool useRootNavigator = false,
  RouteSettings? routeSettings,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierColor: barrierColor ?? glassDialogBarrierColor(),
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
    builder: builder,
  );
}

/// 统一的自适应对话框：Glass 模式用玻璃弹窗，其余平台/关闭开关时用 Material。
///
/// 用法与 [AlertDialog] 基本一致：
/// ```dart
/// showAdaptiveDialog<bool>(
///   context: context,
///   builder: (ctx) => AdaptiveDialog(
///     title: const Text('删除歌单'),
///     content: const Text('确定要删除吗？'),
///     actions: [...],
///   ),
/// );
/// ```
class AdaptiveDialog extends StatelessWidget {
  const AdaptiveDialog({
    super.key,
    this.title,
    this.content,
    this.actions,
    this.actionsPadding,
    this.scrollable,
    this.insetPadding,
  });

  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;

  /// 仅 Material 分支使用，Glass 分支忽略
  final EdgeInsetsGeometry? actionsPadding;
  final bool? scrollable;
  final EdgeInsets? insetPadding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final actionWidgets = actions ?? const <Widget>[];

    if (!AppPreference.instance.glassActive) {
      return AlertDialog(
        title: title,
        content: content,
        actions: actionWidgets,
        actionsPadding: actionsPadding,
        scrollable: scrollable ?? false,
        insetPadding: insetPadding,
      );
    }

    return GlassDialog(
      titleWidget: title,
      child: content ?? const SizedBox.shrink(),
      actions: [
        for (int i = 0; i < actionWidgets.length; i++)
          _adaptAction(context, scheme, actionWidgets[i],
              primary: i == actionWidgets.length - 1),
      ],
    );
  }

  /// 把 Material 的 TextButton 转成玻璃按钮；遇到复杂组件则原样保留。
  /// 文字为错误色（破坏性操作）时映射成红色破坏性按钮。
  Widget _adaptAction(
      BuildContext context, ColorScheme scheme, Widget action,
      {required bool primary}) {
    if (action is TextButton) {
      final label = _textOf(action.child);
      if (label != null) {
        final destructive = _isDestructive(action.child, scheme);
        return GlassDialogButton(
          label: label,
          primary: primary && !destructive,
          destructive: destructive,
          onTap: action.onPressed,
        );
      }
    }
    return action;
  }

  bool _isDestructive(Widget? child, ColorScheme scheme) {
    if (child is Text) {
      final color = child.style?.color;
      if (color == scheme.error) return true;
    }
    return false;
  }

  String? _textOf(Widget? child) {
    if (child is Text) return child.data;
    return null;
  }
}

/// 统一的二次确认弹窗：取消 + 确认/删除。
///
/// Glass 模式用玻璃弹窗，破坏性操作（[destructive]）确认按钮走错误红色；
/// 非 Glass 模式用 Material [AlertDialog]。用 [showAdaptiveDialog] 打开。
class AdaptiveConfirmDialog extends StatelessWidget {
  const AdaptiveConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    this.confirmLabel = '确定',
    this.cancelLabel = '取消',
    this.destructive = false,
    this.onConfirm,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final bool destructive;
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    if (!AppPreference.instance.glassActive) {
      return AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(cancelLabel),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context, true);
              onConfirm?.call();
            },
            child: Text(
              confirmLabel,
              style: TextStyle(
                  color: destructive ? scheme.error : scheme.onSurface),
            ),
          ),
        ],
      );
    }

    return GlassDialog(
      title: title,
      child: Text(
        message,
        style: TextStyle(
          color: scheme.onSurface,
          fontSize: 15,
          height: 1.5,
        ),
      ),
      actions: [
        GlassDialogButton(
          label: cancelLabel,
          onTap: () => Navigator.pop(context, false),
        ),
        GlassDialogButton(
          label: confirmLabel,
          destructive: destructive,
          primary: !destructive,
          onTap: () {
            Navigator.pop(context, true);
            onConfirm?.call();
          },
        ),
      ],
    );
  }
}

/// 自适应底部表单：Glass 模式套一层玻璃容器，其余走原生 Material BottomSheet。
Future<T?> showAdaptiveSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool isDismissible = true,
  bool enableDrag = true,
  bool useSafeArea = false,
  bool useRootNavigator = false,
  Color? backgroundColor,
  Color? barrierColor,
  ShapeBorder? shape,
  BoxConstraints? constraints,
  RouteSettings? routeSettings,
  Clip? clipBehavior,
}) {
  final glass = AppPreference.instance.glassActive;

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    useSafeArea: useSafeArea,
    backgroundColor: glass ? Colors.transparent : backgroundColor,
    useRootNavigator: useRootNavigator,
    // 玻璃底表不要压太暗：玻璃是把「身后的画面」模糊后再透出来，
    // barrier 一黑（原来的 black45），玻璃里的一切都会发灰发闷，
    // 和同一页面里 ⋯ 菜单（无遮罩）的亮度差出一大截。留 12% 只做轻微压暗。
    barrierColor: glass ? Colors.black.withValues(alpha: 0.12) : (barrierColor),
    constraints: constraints,
    routeSettings: routeSettings,
    clipBehavior: clipBehavior,
    shape: glass ? null : shape,
    builder: (ctx) =>
        glass ? GlassBottomSheetBody(child: builder(ctx)) : builder(ctx),
  );
}

/// 玻璃底部表单的容器
///
/// 这里是**唯一**一层玻璃容器：调用方的 `builder` 只返回内容（Column / ListView /
/// DraggableScrollableSheet），不要再自己套 `GlassContainer`。两层 `useOwnLayer`
/// 的玻璃叠在一起（外面的 sheet 一层 + 内容一层）在 iOS Impeller 上会画不出底边、
/// 并且滚动时容易直接崩掉进程。
class GlassBottomSheetBody extends StatelessWidget {
  const GlassBottomSheetBody({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.of(context).size.height * 0.85;

    return AnimatedPadding(
      padding: EdgeInsets.only(bottom: viewInsetsBottom),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      // 左右和底部留出 12 的空隙，玻璃圆角才能“收住”，不会贴着屏幕边缘漏一截
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: GlassContainer(
              useOwnLayer: true,
              // 这里必须是 standard：premium 走的是「先抓纹理再跑全管线着色器」，
              // 官方注释写明只适用于**静态布局**。底部菜单里的列表要滚动，
              // 用 premium 会在滚动时抓纹理失败，iOS 上直接把进程带走（闪退）。
              quality: GlassQuality.standard,
              shape: const LiquidRoundedSuperellipse(borderRadius: 24),
              settings: sheetSettings(glassIsDark(context)),
              // 玻璃层之上再压一层半透明底色，进一步遮住下层列表透上来的
              // 封面/文字色块，避免底表内部看起来发花、有马赛克感
              child: ColoredBox(
                color: scheme.surface.withValues(alpha: 0.28),
                child: Material(
                  type: MaterialType.transparency,
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
