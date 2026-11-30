import 'package:flutter/material.dart';

/// 页面标题下方一排等宽操作按钮的统一外观。
///
/// 与云目录浏览器头部的「搜索 / 顺序播放 / 随机播放」按钮保持同一套样式，
/// 音乐库等页面复用，避免每页各写一份 Material + InkWell。
class HeaderActionButton extends StatelessWidget {
  const HeaderActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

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
          height: 45,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(fill: 1, icon, size: 22, color: scheme.primary),
            ],
          ),
        ),
      ),
    );
  }
}
