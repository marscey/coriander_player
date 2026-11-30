import 'package:coriander_player/app_paths.dart' as app_paths;
import 'package:coriander_player/app_preference.dart';
import 'package:coriander_player/component/nav_search_button.dart';
import 'package:coriander_player/component/page_search_field.dart';
import 'package:coriander_player/component/unified_list_tile.dart';
import 'package:coriander_player/library/audio_library.dart';
import 'package:coriander_player/page/page_scaffold.dart';
import 'package:coriander_player/page/glass_page_scaffold.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

class CategoriesPage extends StatefulWidget {
  const CategoriesPage({super.key});

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  // 页内搜索：过滤类别条目（按名称）
  bool _isSearching = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _searchFocusNode.addListener(_onSearchFocusChanged);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _onSearchFocusChanged() {
    if (!_searchFocusNode.hasFocus &&
        _searchController.text.isEmpty &&
        _isSearching) {
      setState(() => _isSearching = false);
    }
  }

  void _startSearch() {
    setState(() => _isSearching = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _searchFocusNode.requestFocus();
    });
  }

  void _exitSearch() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _isSearching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final artistCount = AudioLibrary.instance.artistCollection.length;
    final albumCount = AudioLibrary.instance.albumCollection.length;
    // 流派数量直接读音乐库源数据：GenreService 缓存可能在音乐库重建后未及时刷新
    final genreCount = AudioLibrary.instance.genreCollection.length;

    final tileList = [
      UnifiedListTile(
        icon: Symbols.artist_rounded,
        title: "艺术家",
        subtitle: "$artistCount 位艺术家",
        onTap: () => context.push(app_paths.ARTISTS_PAGE),
      ),
      UnifiedListTile(
        icon: Symbols.album_rounded,
        title: "专辑",
        subtitle: "$albumCount 张专辑",
        onTap: () => context.push(app_paths.ALBUMS_PAGE),
      ),
      UnifiedListTile(
        icon: Symbols.category_rounded,
        title: "流派",
        subtitle: "$genreCount 个流派",
        onTap: () => context.push(app_paths.GENRES_PAGE),
      ),
    ];

    final query = _searchQuery.trim().toLowerCase();
    final searching = _isSearching && query.isNotEmpty;
    final filtered = searching
        ? tileList
            .where((t) => t.title.toLowerCase().contains(query))
            .toList()
        : tileList;

    // 副标题只统计类别本身（艺术家/专辑/流派三个列表项），不聚合各分类下的条目数
    final subtitle = searching
        ? "匹配 ${filtered.length} 个类别"
        : "${tileList.length} 个类别";

    final useGlass = AppPreference.instance.glassActive;

    if (useGlass) {
      return GlassPageScaffold(
        title: "类别",
        subtitle: subtitle,
        menuItems: const [],
        showBackButton: false,
        showSettingsButton: true,
        body: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: GlassPageHeader(
                title: "类别",
                subtitle: subtitle,
                trailing: NavSearchButton(
                  isActive: _isSearching,
                  onTap: _isSearching ? _exitSearch : _startSearch,
                ),
                searchField: _isSearching
                    ? PageSearchField(
                        controller: _searchController,
                        focusNode: _searchFocusNode,
                        hintText: '搜索类别...',
                        onChanged: (v) => setState(() => _searchQuery = v),
                        onClear: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                          _searchFocusNode.requestFocus();
                        },
                        onExit: _exitSearch,
                      )
                    : null,
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12.0, 0.0, 12.0, 140.0),
              sliver: SliverList.separated(
                itemCount: filtered.length,
                itemBuilder: (context, i) => filtered[i],
                separatorBuilder: (context, i) => const SizedBox(height: 8.0),
              ),
            ),
          ],
        ),
      );
    }

    // 普通模式
    return PageScaffold(
      title: "类别",
      subtitle: subtitle,
      actions: const [],
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12.0, 0.0, 12.0, 96.0),
        itemCount: filtered.length,
        itemExtent: 64,
        itemBuilder: (context, i) => filtered[i],
      ),
    );
  }
}
