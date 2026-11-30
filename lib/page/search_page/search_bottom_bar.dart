import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../glass_theme/glass_presets.dart';

/// 搜索页底部搜索输入框：与 GlassSearchableBottomBar 的 SearchPill 完全一致。
/// 搜索浏览页（autofocus）和搜索结果页（不自动聚焦）共用。
class SearchBottomBar extends StatelessWidget {
  const SearchBottomBar({
    super.key,
    required this.controller,
    required this.onSubmitted,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final ValueChanged<String> onSubmitted;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final iconColor = scheme.onSurfaceVariant;
    final textColor = scheme.onSurface;

    return GlassContainer(
      useOwnLayer: true,
      settings: searchPillSettings(glassIsDark(context)),
      shape: const LiquidRoundedSuperellipse(borderRadius: 32.0),
      width: double.infinity,
      height: 50,
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) {
          final hasText = value.text.isNotEmpty;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(
                    fill: 1, CupertinoIcons.search, color: iconColor, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: CupertinoTextField(
                    controller: controller,
                    autofocus: autofocus,
                    textInputAction: TextInputAction.search,
                    onSubmitted: onSubmitted,
                    style: TextStyle(
                      color: textColor,
                      fontSize: 17,
                      fontWeight: FontWeight.w400,
                    ),
                    placeholder: '搜索歌曲、艺术家、专辑',
                    placeholderStyle: TextStyle(
                      color: iconColor,
                      fontSize: 17,
                      fontWeight: FontWeight.w400,
                    ),
                    padding: EdgeInsets.zero,
                    decoration: null,
                  ),
                ),
                const SizedBox(width: 8),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(scale: animation, child: child),
                  ),
                  child: hasText
                      ? GestureDetector(
                          key: const ValueKey('clear'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => controller.clear(),
                          child: Icon(
                            fill: 1,
                            CupertinoIcons.clear_circled_solid,
                            color: iconColor,
                            size: 18,
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
