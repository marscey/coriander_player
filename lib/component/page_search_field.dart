import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// 页内搜索输入框：替换页面标题区，只过滤当前列表，不跳全局搜索。
///
/// 状态（控制器 / 焦点节点）由页面持有并在 dispose 中释放；
/// 输入变化、清空、退出搜索分别回调给页面。
class PageSearchField extends StatelessWidget {
  const PageSearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onClear,
    required this.onExit,
    this.hintText = '搜索当前列表...',
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final VoidCallback onExit;
  final String hintText;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 40,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Icon(CupertinoIcons.search,
                    size: 18, color: scheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: controller,
                    focusNode: focusNode,
                    style: TextStyle(fontSize: 14, color: scheme.onSurface),
                    cursorColor: scheme.primary,
                    decoration: InputDecoration(
                      hintText: hintText,
                      hintStyle: TextStyle(
                          fontSize: 14, color: scheme.onSurfaceVariant),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                    onChanged: onChanged,
                  ),
                ),
                if (controller.text.isNotEmpty)
                  GestureDetector(
                    onTap: onClear,
                    child: Icon(CupertinoIcons.xmark,
                        size: 16, color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        GestureDetector(
          onTap: onExit,
          child:
              Text('取消', style: TextStyle(fontSize: 15, color: scheme.primary)),
        ),
      ],
    );
  }
}
