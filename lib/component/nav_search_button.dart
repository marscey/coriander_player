import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// 收进大标题行右侧的搜索图标按钮。
///
/// 外观与标题下方三按钮组（搜索 / 顺序播放 / 随机播放）保持同一套
/// Material 浅色圆角样式，不使用玻璃质感；点击进入页内搜索，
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
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.primary.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        splashColor: scheme.primary.withValues(alpha: 0.3),
        highlightColor: scheme.primary.withValues(alpha: 0.15),
        child: SizedBox(
          width: 44.0,
          height: 44.0,
          child: Icon(
            fill: 1,
            isActive ? CupertinoIcons.xmark : CupertinoIcons.search,
            size: 22.0,
            color: scheme.primary,
          ),
        ),
      ),
    );
  }
}
