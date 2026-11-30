import 'package:coriander_player/app_preference.dart';
import 'package:coriander_player/glass_theme/glass_controls.dart';
import 'package:coriander_player/component/audio_tile.dart';
import 'package:coriander_player/component/header_action_button.dart';
import 'package:coriander_player/component/page_search_field.dart';
import 'package:coriander_player/glass_theme/glass_presets.dart';
import 'package:coriander_player/library/audio_library.dart';
import 'package:coriander_player/page/glass_page_scaffold.dart';
import 'package:coriander_player/page/uni_page.dart';
import 'package:coriander_player/page/uni_page_components.dart';
import 'package:coriander_player/play_service/play_service.dart';
import 'package:coriander_player/utils.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// 专辑详情页 — iOS 26 Liquid Glass 风格（Mode 6: Fade Header）
///
/// 参考 ArtistDetailPageV3 实现：
/// - 沉浸式背景：专辑封面 blur + 渐变暗化
/// - GlassPageScaffold 提供导航栏 + 滚动驱动标题
/// - GlassCard 信息区 + GlassButtonGroup 播放按钮
/// - 下滑关闭手势
class AlbumDetailPageNew extends StatefulWidget {
  const AlbumDetailPageNew({super.key, required this.album});

  final Album album;

  @override
  State<AlbumDetailPageNew> createState() => _AlbumDetailPageNewState();
}

class _AlbumDetailPageNewState extends State<AlbumDetailPageNew>
    with TickerProviderStateMixin {
  // ─── 状态 ───────────────────────────────────────────

  ImageProvider? _resolvedCover;
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<double> _scrollNotifier = ValueNotifier(0.0);

  // 下滑关闭手势
  double _dragOffsetY = 0.0;
  AnimationController? _dismissAnimCtrl;

  // 排序与视图
  late List<SortMethodDesc<Audio>> sortMethods;
  late SortMethodDesc<Audio>? currSortMethod;
  late SortOrder currSortOrder;
  late ContentView currContentView;
  late List<Audio> sortedAudios;
  late MultiSelectController<Audio> multiSelectController;

  // 页内搜索：过滤当前专辑曲目
  bool _isSearching = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  // ─── 生命周期 ───────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _searchFocusNode.addListener(_onSearchFocusChanged);
    _initSortAndView();
    _loadCover();

    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
    ));
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _scrollNotifier.dispose();
    _dismissAnimCtrl?.dispose();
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

  bool _matches(Audio a, String q) =>
      a.title.toLowerCase().contains(q) ||
      a.artist.toLowerCase().contains(q) ||
      a.album.toLowerCase().contains(q);

  List<Audio> get _displayAudios {
    final q = _searchQuery.trim().toLowerCase();
    if (!_isSearching || q.isEmpty) return sortedAudios;
    return sortedAudios.where((a) => _matches(a, q)).toList();
  }

  void _onScroll() {
    _scrollNotifier.value =
        _scrollController.hasClients ? _scrollController.offset : 0.0;
  }

  Future<void> _loadCover() async {
    if (widget.album.works.isEmpty) return;
    final cover = await widget.album.works.first.cover;
    if (mounted && cover != null) {
      setState(() => _resolvedCover = cover);
    }
  }

  void _initSortAndView() {
    sortMethods = [
      SortMethodDesc(
        icon: CupertinoIcons.number_circle_fill,
        name: "音轨",
        method: (list, order) {
          switch (order) {
            case SortOrder.ascending:
              list.sort((a, b) => a.track.compareTo(b.track));
            case SortOrder.decending:
              list.sort((a, b) => b.track.compareTo(a.track));
          }
        },
      ),
      SortMethodDesc(
        icon: CupertinoIcons.textformat,
        name: "标题",
        method: (list, order) {
          switch (order) {
            case SortOrder.ascending:
              list.sort((a, b) => a.title.localeCompareTo(b.title));
            case SortOrder.decending:
              list.sort((a, b) => b.title.localeCompareTo(a.title));
          }
        },
      ),
      SortMethodDesc(
        icon: CupertinoIcons.person_2_fill,
        name: "艺术家",
        method: (list, order) {
          switch (order) {
            case SortOrder.ascending:
              list.sort((a, b) => a.artist.localeCompareTo(b.artist));
            case SortOrder.decending:
              list.sort((a, b) => b.artist.localeCompareTo(a.artist));
          }
        },
      ),
    ];

    sortedAudios = List<Audio>.from(widget.album.works);
    multiSelectController = MultiSelectController<Audio>();

    final pref = AppPreference.instance.albumDetailPagePref;
    currSortMethod = sortMethods[pref.sortMethod];
    currSortOrder = pref.sortOrder;
    currContentView = pref.contentView;
    currSortMethod?.method(sortedAudios, currSortOrder);
  }

  void setSortMethod(SortMethodDesc<Audio> sortMethod) {
    setState(() {
      currSortMethod = sortMethod;
      AppPreference.instance.albumDetailPagePref.sortMethod =
          sortMethods.indexOf(sortMethod);
    });
    currSortMethod?.method(sortedAudios, currSortOrder);
  }

  void setSortOrder(SortOrder sortOrder) {
    setState(() {
      currSortOrder = sortOrder;
      AppPreference.instance.albumDetailPagePref.sortOrder = sortOrder;
    });
    currSortMethod?.method(sortedAudios, currSortOrder);
  }

  void setContentView(ContentView contentView) {
    setState(() {
      currContentView = contentView;
      AppPreference.instance.albumDetailPagePref.contentView = contentView;
    });
  }

  // ─── 下滑关闭手势 ───────────────────────────────────

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (!_scrollController.hasClients) return;
    if (_scrollController.offset <= 0 && details.delta.dy > 0) {
      setState(() => _dragOffsetY += details.delta.dy);
    }
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (_dragOffsetY > 150 ||
        (details.velocity.pixelsPerSecond.dy > 500 && _dragOffsetY > 0)) {
      context.pop();
    } else if (_dragOffsetY > 0) {
      _dismissAnimCtrl?.dispose();
      _dismissAnimCtrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 250),
      )..addListener(() {
          setState(() {
            _dragOffsetY = _dragOffsetY * (1.0 - _dismissAnimCtrl!.value);
          });
        });
      _dismissAnimCtrl!.forward(from: 0.0);
    }
  }

  // ─── GlassMenu 菜单项 ───────────────────────────────

  List<Widget> get _menuItems => [
        GlassMenuLabel(
          title: '排序方式',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.8,
          ),
        ),
        ...sortMethods.map((sm) => GlassMenuItem(
              title: sm.name,
              icon: Icon(fill: 1, sm.icon, size: 20),
              trailing: sm.name == currSortMethod?.name
                  ? const Icon(fill: 1, CupertinoIcons.checkmark_alt, size: 16)
                  : null,
              onTap: () => setSortMethod(sm),
            )),
        GlassMenuDivider(
            color: Theme.of(context)
                .colorScheme
                .onSurface
                .withValues(alpha: 0.12)),
        GlassMenuItem(
          title: currSortOrder == SortOrder.ascending ? '升序' : '降序',
          icon: Icon(
            fill: 1,
            currSortOrder == SortOrder.ascending
                ? CupertinoIcons.arrow_up_circle_fill
                : CupertinoIcons.arrow_down_circle_fill,
            size: 20,
          ),
          onTap: () => setSortOrder(
            currSortOrder == SortOrder.ascending
                ? SortOrder.decending
                : SortOrder.ascending,
          ),
        ),
        GlassMenuDivider(
            color: Theme.of(context)
                .colorScheme
                .onSurface
                .withValues(alpha: 0.12)),
        GlassMenuItem(
          title: currContentView == ContentView.list ? '列表视图' : '表格视图',
          icon: Icon(
            fill: 1,
            currContentView == ContentView.list
                ? CupertinoIcons.square_list_fill
                : CupertinoIcons.square_grid_2x2_fill,
            size: 20,
          ),
          onTap: () => setContentView(
            currContentView == ContentView.list
                ? ContentView.table
                : ContentView.list,
          ),
        ),
      ];

  // ─── 构建 ───────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return GlassPageScaffold(
      title: widget.album.name,
      showBackButton: true,
      menuItems: _menuItems,
      customBackground: _buildBackground(),
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragUpdate: _onVerticalDragUpdate,
        onVerticalDragEnd: _onVerticalDragEnd,
        child: _buildScrollContent(),
      ),
    );
  }

  // ─── ① 沉浸式背景 ──────────────────────────────────

  Widget _buildBackground() {
    final scheme = Theme.of(context).colorScheme;

    // 封面深模糊背景：采样后拉伸铺满，不放全屏 BackdropFilter，
    // 否则返回转场会抽掉一帧（表现为经过一页纯色）
    if (_resolvedCover != null) {
      return buildCoverBlurBackground(
        scheme: scheme,
        cover: _resolvedCover!,
      );
    }

    return buildGlassBackground(scheme);
  }

  // ─── ② 滚动内容 ────────────────────────────────────

  Widget _buildScrollContent() {
    final scheme = Theme.of(context).colorScheme;
    final statusBarHeight = MediaQuery.of(context).padding.top;
    const navBarHeight = 56.0;

    return Transform.translate(
      offset: Offset(0, _dragOffsetY),
      child: CustomScrollView(
        controller: _scrollController,
        slivers: [
          // 顶部留白
          SliverToBoxAdapter(
            child: SizedBox(height: statusBarHeight + navBarHeight + 4.0),
          ),

          // 大标题（快速淡出：offset 0→70）
          SliverToBoxAdapter(
            child: ValueListenableBuilder<double>(
              valueListenable: _scrollNotifier,
              builder: (context, offset, _) {
                final progress = (offset / 70.0).clamp(0.0, 1.0);
                return Opacity(
                  opacity: 1.0 - progress,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16.0, 4.0, 16.0, 12.0),
                    child: Text(
                      widget.album.name,
                      style: TextStyle(
                        fontSize: 28.0,
                        fontWeight: FontWeight.bold,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          // 专辑信息区（GlassCard）
          SliverToBoxAdapter(child: _buildAlbumInfo(scheme)),

          // 头部操作按钮（搜索 / 顺序播放 / 随机播放），与音乐库同一套 UI
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16.0, 14.0, 16.0, 14.0),
              child: _isSearching
                  ? PageSearchField(
                      controller: _searchController,
                      focusNode: _searchFocusNode,
                      hintText: '搜索当前专辑...',
                      onChanged: (v) => setState(() => _searchQuery = v),
                      onClear: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                        _searchFocusNode.requestFocus();
                      },
                      onExit: _exitSearch,
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: HeaderActionButton(
                            icon: CupertinoIcons.search,
                            label: '搜索',
                            onTap: _startSearch,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: HeaderActionButton(
                            icon: CupertinoIcons.list_number,
                            label: '顺序播放',
                            onTap: () => PlayService.instance.playbackService
                                .play(0, _displayAudios),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: HeaderActionButton(
                            icon: CupertinoIcons.shuffle_thick,
                            label: '随机播放',
                            onTap: () => PlayService.instance.playbackService
                                .shuffleAndPlay(_displayAudios),
                          ),
                        ),
                      ],
                    ),
            ),
          ),

          // 曲目列表
          switch (currContentView) {
            ContentView.list => SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 12.0),
                sliver: SliverList.separated(
                  itemCount: _displayAudios.length,
                  separatorBuilder: (context, i) => const SizedBox(height: 6.0),
                  itemBuilder: (context, i) =>
                      multiSelectController.enableMultiSelectView
                          ? _buildMultiSelectTile(i, scheme)
                          : AudioTile(
                              audioIndex: i,
                              playlist: _displayAudios,
                              multiSelectController: multiSelectController,
                            ),
                ),
              ),
            ContentView.table => SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 12.0),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisExtent: 72.0,
                    crossAxisSpacing: 8.0,
                    mainAxisSpacing: 4.0,
                  ),
                  itemCount: _displayAudios.length,
                  itemBuilder: (context, i) =>
                      multiSelectController.enableMultiSelectView
                          ? _buildMultiSelectTile(i, scheme)
                          : AudioTile(
                              audioIndex: i,
                              playlist: _displayAudios,
                              multiSelectController: multiSelectController,
                            ),
                ),
              ),
          },

          // 底部间距（留给 Shell 的底部导航栏 + 播放条）
          const SliverPadding(padding: EdgeInsets.only(bottom: 140.0)),
        ],
      ),
    );
  }

  // ─── 专辑信息区（GlassCard，与 Artist V3 风格一致）───

  Widget _buildAlbumInfo(ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: GlassCard(
        padding: const EdgeInsets.all(16.0),
        shape: const LiquidRoundedSuperellipse(borderRadius: 20),
        settings: navButtonSettings(glassIsDark(context)),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // 专辑封面
                SizedBox(
                  width: 96.0,
                  height: 96.0,
                  child: FutureBuilder<ImageProvider?>(
                    future: widget.album.works.isEmpty
                        ? Future.value(null)
                        : widget.album.works.first.cover,
                    builder: (context, snapshot) {
                      final placeholder = Icon(
                        fill: 1,
                        CupertinoIcons.music_albums_fill,
                        size: 48.0,
                        color: scheme.onSurface,
                      );
                      return switch (snapshot.connectionState) {
                        ConnectionState.done => snapshot.data == null
                            ? Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12.0),
                                  color: scheme.surfaceContainerHighest,
                                ),
                                child: placeholder,
                              )
                            : ClipRRect(
                                borderRadius: BorderRadius.circular(12.0),
                                child: Image(
                                  image: snapshot.data!,
                                  width: 96.0,
                                  height: 96.0,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12.0),
                                      color: scheme.surfaceContainerHighest,
                                    ),
                                    child: placeholder,
                                  ),
                                ),
                              ),
                        _ => Center(
                            child: AppSpinner(
                              strokeWidth: 2.0,
                              color: scheme.onSurface,
                            ),
                          ),
                      };
                    },
                  ),
                ),
                const SizedBox(width: 16.0),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.album.name,
                        style: TextStyle(
                          fontSize: 15.0,
                          color: scheme.onSurface.withValues(alpha: 0.9),
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 6.0),
                      Text(
                        '${widget.album.works.length} 首作品',
                        style: TextStyle(
                          fontSize: 13.0,
                          color: scheme.onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (multiSelectController.enableMultiSelectView)
              Padding(
                padding: const EdgeInsets.only(top: 14.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AddAllToPlaylist(
                        multiSelectController: multiSelectController),
                    const SizedBox(width: 10.0),
                    MultiSelectSelectOrClearAll(
                      multiSelectController: multiSelectController,
                      contentList: sortedAudios,
                    ),
                    const SizedBox(width: 10.0),
                    MultiSelectExit(
                        multiSelectController: multiSelectController),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ─── 多选模式 AudioTile ─────────────────────────────

  Widget _buildMultiSelectTile(int i, ColorScheme scheme) {
    final audio = _displayAudios[i];
    final isSelected = multiSelectController.selected.contains(audio);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.0),
      child: InkWell(
        onTap: () {
          if (isSelected) {
            multiSelectController.unselect(audio);
          } else {
            multiSelectController.selectAtIndex(audio, i);
          }
        },
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        child: Container(
          decoration: BoxDecoration(
            color: scheme.surface.withValues(alpha: 0.4),
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            border: Border.all(
              color: scheme.onSurface.withValues(alpha: 0.06),
              width: 0.5,
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 6.0),
          child: Row(
            children: [
              AppCheckbox(
                value: isSelected,
                onChanged: (val) {
                  if (val == true) {
                    multiSelectController.selectAtIndex(audio, i);
                  } else {
                    multiSelectController.unselect(audio);
                  }
                },
              ),
              const SizedBox(width: 4.0),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      audio.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2.0),
                    Text(
                      audio.subtitleText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.0,
                        color: scheme.onSurface.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
