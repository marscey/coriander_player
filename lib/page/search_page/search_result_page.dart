import 'package:coriander_player/app_paths.dart' as app_paths;
import 'package:coriander_player/app_preference.dart';
import 'package:coriander_player/component/album_tile.dart';
import 'package:coriander_player/component/artist_tile.dart';
import 'package:coriander_player/component/audio_tile.dart';
import 'package:coriander_player/glass_theme/glass_presets.dart';
import 'package:coriander_player/library/audio_library.dart';
import 'package:coriander_player/page/cloud_service/cloud_file_browser.dart';
import 'package:coriander_player/page/search_page/search_bottom_bar.dart';
import 'package:coriander_player/page/search_page/search_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ─── 搜索历史管理器（与 glass_app_shell.dart 保持一致）───
class _SearchHistoryManager {
  static const _kKey = 'search_history';
  static const _kMaxCount = 10;

  _SearchHistoryManager._();
  static final _SearchHistoryManager instance = _SearchHistoryManager._();

  Future<void> add(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = List<String>.from(prefs.getStringList(_kKey) ?? []);
      list.remove(trimmed);
      list.insert(0, trimmed);
      if (list.length > _kMaxCount) {
        list.removeRange(_kMaxCount, list.length);
      }
      await prefs.setStringList(_kKey, list);
    } catch (_) {}
  }
}

class SearchResultPage extends StatefulWidget {
  const SearchResultPage({super.key, required this.searchResult});

  final UnionSearchResult searchResult;

  @override
  State<SearchResultPage> createState() => _SearchResultPageState();
}

class _SearchResultPageState extends State<SearchResultPage> {
  late final searchResult = ValueNotifier(widget.searchResult);
  late final searchBarController = TextEditingController(
    text: widget.searchResult.query,
  );

  @override
  void didUpdateWidget(covariant SearchResultPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searchResult.query != oldWidget.searchResult.query) {
      searchResult.value = widget.searchResult;
      searchBarController.text = widget.searchResult.query;
    }
  }

  @override
  void dispose() {
    searchBarController.dispose();
    super.dispose();
  }

  /// 在本页内执行搜索，直接更新本地状态，不走 GoRouter 导航
  void _performLocalSearch(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;

    _SearchHistoryManager.instance.add(trimmed);

    if (searchBarController.text != trimmed) {
      searchBarController.text = trimmed;
    }
    searchResult.value = UnionSearchResult.search(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final useGlass = AppPreference.instance.glassActive &&
        (Theme.of(context).platform == TargetPlatform.iOS ||
            Theme.of(context).platform == TargetPlatform.android);

    if (useGlass) {
      return _GlassSearchResultPage(
        searchResult: searchResult,
        searchBarController: searchBarController,
        onSubmitted: _performLocalSearch,
      );
    }
    return _MaterialSearchResultPage(
      searchResult: searchResult,
      searchBarController: searchBarController,
    );
  }
}

// ────────────────────────────────────────────────────
// Material 风格（桌面）
// ────────────────────────────────────────────────────

class _MaterialSearchResultPage extends StatelessWidget {
  const _MaterialSearchResultPage({
    required this.searchResult,
    required this.searchBarController,
  });

  final ValueNotifier<UnionSearchResult> searchResult;
  final TextEditingController searchBarController;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surface,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: DefaultTabController(
          length: 4,
          child: Column(
            children: [
              Row(
                children: [
                  if (context.canPop())
                    IconButton(
                      tooltip: "返回",
                      onPressed: () => context.pop(),
                      icon: const Icon(CupertinoIcons.back, fill: 1),
                    ),
                  Expanded(
                    child: TextField(
                      controller: searchBarController,
                      decoration: InputDecoration(
                        suffixIcon: const Padding(
                          padding: EdgeInsets.only(right: 12.0),
                          child: Icon(CupertinoIcons.search, fill: 1),
                        ),
                        hintText: "搜索歌曲、艺术家、专辑",
                        border: const OutlineInputBorder(),
                      ),
                      onSubmitted: (String query) {
                        searchResult.value = UnionSearchResult.search(query);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8.0),
              Material(
                type: MaterialType.transparency,
                child: TabBar(
                  tabs: _SearchResultFilter.values
                      .map((filter) => Tab(text: filter.name))
                      .toList(),
                ),
              ),
              Expanded(
                child: Material(
                  type: MaterialType.transparency,
                  child: ValueListenableBuilder(
                    valueListenable: searchResult,
                    builder: (context, value, _) => TabBarView(
                      children: _buildContent(value),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildContent(UnionSearchResult result) => [
        _SearchResultPageBody(
          result: result,
          filter: _SearchResultFilter.all,
          useGlass: false,
        ),
        _SearchResultPageBody(
          result: result,
          filter: _SearchResultFilter.music,
          useGlass: false,
        ),
        _SearchResultPageBody(
          result: result,
          filter: _SearchResultFilter.artist,
          useGlass: false,
        ),
        _SearchResultPageBody(
          result: result,
          filter: _SearchResultFilter.album,
          useGlass: false,
        ),
      ];
}

// ────────────────────────────────────────────────────
// Glass 风格（移动端）
// ────────────────────────────────────────────────────

class _GlassSearchResultPage extends StatelessWidget {
  const _GlassSearchResultPage({
    required this.searchResult,
    required this.searchBarController,
    required this.onSubmitted,
  });

  final ValueNotifier<UnionSearchResult> searchResult;
  final TextEditingController searchBarController;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sysBottom = (Theme.of(context).platform == TargetPlatform.iOS ||
            Theme.of(context).platform == TargetPlatform.macOS)
        ? 0.0
        : MediaQuery.viewPaddingOf(context).bottom;
    const searchBarHeight = 50.0;
    final searchBarTotal = searchBarHeight + sysBottom + 12.0;
    // body 铺在透明导航栏下层，首屏标题需要自己留出状态栏 + 导航栏高度
    final topPad = MediaQuery.paddingOf(context).top + 56 + 12;

    return ValueListenableBuilder<UnionSearchResult>(
      valueListenable: searchResult,
      builder: (context, result, _) {
        final totalCount =
            result.audios.length + result.artists.length + result.album.length;

        return DefaultTabController(
          length: 4,
          child: GlassScaffold(
            // 子页面路由是 opaque:false（返回不闪白），下层页面会一直参与绘制，
            // 所以每个子页面必须自己铺背景；透明会把来源页（如类别页）透出来叠在一起。
            background: buildGlassBackground(scheme),
            edgeFade: false,
            appBarHeight: 56.0,
            bottomBarHeight: searchBarTotal,
            resizeToAvoidBottomInset: true,
            appBar: GlassAppBar(
              buttonSettings: navButtonSettings(glassIsDark(context)),
              preferredSize: const Size.fromHeight(56.0),
              padding:
                  const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
              centerTitle: false,
              leading: GlassButton(
                icon: const Icon(CupertinoIcons.back, fill: 1, size: 20),
                iconSize: 20,
                width: 44,
                height: 44,
                useOwnLayer: true,
                onTap: () {
                  if (GoRouter.of(context).canPop()) {
                    context.pop();
                  }
                },
              ),
              // 分类标签和返回按钮同级，直接排在导航栏返回键右侧，
              // 不再悬浮在 body 顶部跟导航栏叠在一起
              title: _ResultFilterTabBar(scheme: scheme),
            ),
            bottomBar: Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, sysBottom + 12),
              child: SearchBottomBar(
                controller: searchBarController,
                onSubmitted: onSubmitted,
              ),
            ),
            body: Column(
              // stretch 让标题块铺满整行，否则内层 Column 按内容宽度被外层居中
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(20, topPad, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "“${result.query}”",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: scheme.onSurface,
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        "共 $totalCount 条结果",
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _SearchResultPageBody(
                        result: result,
                        filter: _SearchResultFilter.all,
                        useGlass: true,
                      ),
                      _SearchResultPageBody(
                        result: result,
                        filter: _SearchResultFilter.music,
                        useGlass: true,
                      ),
                      _SearchResultPageBody(
                        result: result,
                        filter: _SearchResultFilter.artist,
                        useGlass: true,
                      ),
                      _SearchResultPageBody(
                        result: result,
                        filter: _SearchResultFilter.album,
                        useGlass: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 导航栏内的分类切换条：与返回按钮同处 GlassAppBar 一行
class _ResultFilterTabBar extends StatelessWidget {
  const _ResultFilterTabBar({required this.scheme});

  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: SizedBox(
        height: 40,
        child: TabBar(
          labelColor: scheme.onSurface,
          unselectedLabelColor: scheme.onSurfaceVariant,
          labelStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
          unselectedLabelStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w400,
          ),
          indicator: BoxDecoration(
            color: scheme.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          indicatorSize: TabBarIndicatorSize.tab,
          dividerColor: Colors.transparent,
          labelPadding: const EdgeInsets.symmetric(vertical: 2),
          tabs: _SearchResultFilter.values
              .map((filter) => Tab(text: filter.name))
              .toList(),
        ),
      ),
    );
  }
}

// ────────────────────────────────────────────────────
// 过滤类型
// ────────────────────────────────────────────────────

enum _SearchResultFilter {
  all("所有"),
  music("音乐"),
  artist("艺术家"),
  album("专辑");

  const _SearchResultFilter(this.name);
  final String name;
}

// ────────────────────────────────────────────────────
// 结果页 Body
// ────────────────────────────────────────────────────

class _SearchResultPageBody extends StatelessWidget {
  const _SearchResultPageBody({
    required this.result,
    required this.filter,
    required this.useGlass,
  });

  final UnionSearchResult result;
  final _SearchResultFilter filter;
  final bool useGlass;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    List<Widget> slivers = [];
    switch (filter) {
      case _SearchResultFilter.all:
        if (result.audios.isNotEmpty) {
          slivers.addAll(_buildMusicSection(scheme));
        }
        if (result.artists.isNotEmpty) {
          slivers.addAll(_buildArtistSection(scheme));
        }
        if (result.album.isNotEmpty) {
          slivers.addAll(_buildAlbumSection(scheme));
        }
        break;
      case _SearchResultFilter.music:
        slivers.addAll(_buildMusicSection(scheme));
        break;
      case _SearchResultFilter.artist:
        slivers.addAll(_buildArtistSection(scheme));
        break;
      case _SearchResultFilter.album:
        slivers.addAll(_buildAlbumSection(scheme));
        break;
    }
    if (slivers.isEmpty) {
      slivers.add(_buildEmptyState(scheme));
    }
    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 200)));
    return CustomScrollView(slivers: slivers);
  }

  Widget _buildEmptyState(ColorScheme scheme) {
    return SliverFillRemaining(
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              fill: 1,
              CupertinoIcons.search,
              size: 48,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              "没有找到相关结果",
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }

  SliverToBoxAdapter _buildSectionHeader(
      ColorScheme scheme, String title, int count) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Text(
          "$title（$count）",
          style: TextStyle(
            color: scheme.onSurface,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  List<Widget> _buildMusicSection(ColorScheme scheme) {
    return [
      _buildSectionHeader(scheme, "歌曲", result.audios.length),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        sliver: SliverList.builder(
          itemCount: result.audios.length,
          itemBuilder: (context, i) {
            final item = result.audios[i];
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: AudioTile(
                audioIndex: 0,
                playlist: [item],
                action: IconButton(
                  tooltip: '定位',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: () => _locateAudio(context, item),
                  icon: Icon(
                    fill: 1,
                    CupertinoIcons.scope,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ];
  }

  /// 定位按钮：网盘歌曲一律定位到云连接里它所在的目录（和详情页"在云服务中显示"、
  /// 云连接页"定位正在播放"同一套），本地歌曲仍定位到音乐库。
  /// 之前统一跳音乐库，网盘歌没入库时根本定位不到。
  static void _locateAudio(BuildContext context, Audio item) {
    if (item.isCloudAudio) {
      final cid = item.connectionId;
      if (cid == null) return;
      final p = item.path;
      final dir = p.contains('/') ? p.substring(0, p.lastIndexOf('/')) : '';
      context.push('${app_paths.CLOUD_BROWSER_PAGE}/$cid',
          extra: CloudBrowserArgs(dir, p));
      return;
    }
    context.push(app_paths.AUDIOS_PAGE, extra: item);
  }

  List<Widget> _buildArtistSection(ColorScheme scheme) {
    return [
      _buildSectionHeader(scheme, "艺术家", result.artists.length),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.builder(
          itemCount: result.artists.length,
          itemBuilder: (context, i) => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: ArtistTile(artist: result.artists[i]),
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildAlbumSection(ColorScheme scheme) {
    return [
      _buildSectionHeader(scheme, "专辑", result.album.length),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.builder(
          itemCount: result.album.length,
          itemBuilder: (context, i) => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: AlbumTile(album: result.album[i]),
          ),
        ),
      ),
    ];
  }
}
