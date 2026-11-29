import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app_paths.dart' as app_paths;
import '../../component/glass_app_shell.dart';
import '../../glass_theme/glass_presets.dart';
import '../../library/audio_library.dart';
import '../../library/genre_service.dart';
import 'search_bottom_bar.dart';
import 'search_page.dart';

/// 搜索浏览页（点底部搜索药丸进入）。
///
/// 之前它是壳层（GlassAppShell）里替换 body 的一个覆盖层：不是真正的路由，
/// 所以没有 iOS 侧滑返回，返回按钮也只能自己画一个，样式和别的二级页不一致。
/// 现在改成和搜索结果页一样的独立路由页：GlassAppBar 返回键 + 侧滑返回 +
/// 自己的底部搜索框（自动聚焦）。
class SearchBrowsePage extends StatefulWidget {
  const SearchBrowsePage({super.key});

  @override
  State<SearchBrowsePage> createState() => _SearchBrowsePageState();
}

class _SearchBrowsePageState extends State<SearchBrowsePage> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    SearchHistoryManager.instance.add(trimmed);
    context.push(
      app_paths.SEARCH_RESULT_PAGE,
      extra: UnionSearchResult.search(trimmed),
    );
  }

  void _openCategory(String category) {
    FocusManager.instance.primaryFocus?.unfocus();
    final target = switch (category) {
      '艺术家' => app_paths.ARTISTS_PAGE,
      '专辑' => app_paths.ALBUMS_PAGE,
      '流派' => app_paths.GENRES_PAGE,
      _ => app_paths.AUDIOS_PAGE,
    };
    // 目标页是 shell 里的 tab，用 go 切过去
    context.go(target);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final platform = Theme.of(context).platform;
    final isIOS = platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
    final sysBottom = isIOS ? 0.0 : MediaQuery.viewPaddingOf(context).bottom;
    final topPadding = MediaQuery.paddingOf(context).top + 56 + 12;

    return GlassScaffold(
      background: buildGlassBackground(scheme),
      edgeFade: false,
      appBarHeight: 56.0,
      bottomBarHeight: 50 + sysBottom + 12,
      resizeToAvoidBottomInset: true,
      appBar: GlassAppBar(
        buttonSettings: navButtonSettings(glassIsDark(context)),
        preferredSize: const Size.fromHeight(56.0),
        padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
        leading: GlassButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 20),
          iconSize: 20,
          width: 44,
          height: 44,
          useOwnLayer: true,
          onTap: () {
            if (GoRouter.of(context).canPop()) context.pop();
          },
        ),
        title: const Text(
          '搜索',
          style: TextStyle(fontSize: 17.0, fontWeight: FontWeight.w600),
        ),
      ),
      bottomBar: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, sysBottom + 12),
        child: SearchBottomBar(
          controller: _controller,
          autofocus: true,
          onSubmitted: _submit,
        ),
      ),
      body: ValueListenableBuilder<List<String>>(
        valueListenable: SearchHistoryManager.instance.history,
        builder: (context, history, _) {
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, topPadding, 16, 12),
                  child: Text(
                    '搜索',
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontSize: 34,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                    ),
                  ),
                ),
              ),
              // 最近搜索：标签流（Wrap），一条搜索一个 chip，不再一条占一行
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 16, 12),
                  child: Row(
                    children: [
                      Text(
                        '最近搜索',
                        style: TextStyle(
                          color: scheme.onSurface,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      if (history.isNotEmpty)
                        GestureDetector(
                          onTap: () => SearchHistoryManager.instance.clear(),
                          child: Text(
                            '清除',
                            style: TextStyle(
                              color: scheme.primary,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (history.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    child: Text(
                      '输入关键词开始搜索；搜过的词会显示在这里',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 14,
                      ),
                    ),
                  ),
                )
              else
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < history.length; i++)
                          _HistoryChip(
                            query: history[i],
                            onTap: () => _submit(history[i]),
                            onRemove: () =>
                                SearchHistoryManager.instance.removeAt(i),
                          ),
                      ],
                    ),
                  ),
                ),
              // 搜索分类
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 16, 12),
                  child: Text(
                    '搜索分类',
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 200),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 1.65,
                  ),
                  delegate: SliverChildListDelegate([
                    _SearchCategory(
                      name: '歌曲',
                      icon: Symbols.music_note,
                      count: AudioLibrary.instance.audioCollection.length,
                      color: scheme.primary,
                      onTap: () => _openCategory('歌曲'),
                    ),
                    _SearchCategory(
                      name: '艺术家',
                      icon: Symbols.artist,
                      count: AudioLibrary.instance.artistCollection.length,
                      color: scheme.tertiary,
                      onTap: () => _openCategory('艺术家'),
                    ),
                    _SearchCategory(
                      name: '专辑',
                      icon: Symbols.album,
                      count: AudioLibrary.instance.albumCollection.length,
                      color: scheme.secondary,
                      onTap: () => _openCategory('专辑'),
                    ),
                    _SearchCategory(
                      name: '流派',
                      icon: Symbols.category,
                      count: GenreService.instance.genres.length,
                      color: scheme.primaryContainer,
                      onTap: () => _openCategory('流派'),
                    ),
                  ]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 最近搜索标签：时钟图标 + 关键词 + 删除
class _HistoryChip extends StatelessWidget {
  const _HistoryChip({
    required this.query,
    required this.onTap,
    required this.onRemove,
  });

  final String query;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.onSurface.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.only(left: 10, right: 6, top: 8, bottom: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(CupertinoIcons.clock, size: 14, color: scheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Text(
                query,
                style: TextStyle(color: scheme.onSurface, fontSize: 14),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(width: 4),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onRemove,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    CupertinoIcons.xmark,
                    size: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchCategory extends StatelessWidget {
  const _SearchCategory({
    required this.name,
    required this.color,
    required this.icon,
    required this.count,
    required this.onTap,
  });

  final String name;
  final Color color;
  final IconData icon;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Material(
        color: color,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(icon, size: 22, color: scheme.onSurface),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        style: TextStyle(
                          color: scheme.onSurface,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$count 项',
                        style: TextStyle(
                          color: scheme.onSurface.withValues(alpha: 0.75),
                          fontSize: 12,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
