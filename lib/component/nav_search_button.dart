import 'package:coriander_player/glass_theme/glass_presets.dart';
import 'package:flutter/cupertino.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// 收进顶部标题栏右侧的搜索图标按钮。
///
/// 与导航栏「⋯」更多按钮使用同一套玻璃质感；点击进入页内搜索，
/// 输入框仍出现在标题下方（与按钮组同一槽位），不在标题上方另起一行。
class NavSearchButton extends StatelessWidget {
  const NavSearchButton({
    super.key,
    required this.onTap,
    this.isActive = false,
  });

  final VoidCallback onTap;

  /// 是否处于搜索状态：搜索态切换为关闭图标，便于一键退出。
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    return GlassButton(
      onTap: onTap,
      icon: Icon(
        fill: 1,
        isActive ? CupertinoIcons.xmark : CupertinoIcons.search,
        size: 20,
      ),
      iconSize: 20,
      width: 44,
      height: 44,
      useOwnLayer: true,
      quality: navButtonQuality,
      settings: navButtonSettings(glassIsDark(context)),
    );
  }
}
