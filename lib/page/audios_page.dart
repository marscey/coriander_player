import 'package:coriander_player/app_preference.dart';
import 'package:coriander_player/component/audio_tile.dart';
import 'package:coriander_player/component/header_action_button.dart';
import 'package:coriander_player/component/playing_indicator.dart';
import 'package:coriander_player/utils.dart';
import 'package:coriander_player/library/audio_library.dart';
import 'package:coriander_player/page/uni_page.dart';
import 'package:coriander_player/page/uni_page_components.dart';
import 'package:coriander_player/play_service/play_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

class AudiosPage extends StatefulWidget {
  final Audio? locateTo;
  const AudiosPage({super.key, this.locateTo});

  @override
  State<AudiosPage> createState() => _AudiosPageState();
}

class _AudiosPageState extends State<AudiosPage> {
  final MultiSelectController<Audio> _multiSelectController =
      MultiSelectController<Audio>();

  // 页内搜索：只过滤当前音乐库列表，不跳全局搜索
  bool _isSearching = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    PlayService.instance.playbackService.addListener(_onPlaybackChanged);
    _searchFocusNode.addListener(_onSearchFocusChanged);
  }

  @override
  void dispose() {
    PlayService.instance.playbackService.removeListener(_onPlaybackChanged);
    _multiSelectController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _onSearchFocusChanged() {
    // 失焦且输入为空时退出搜索模式（与云目录浏览器一致）
    if (!_searchFocusNode.hasFocus &&
        _searchController.text.isEmpty &&
        _isSearching) {
      setState(() => _isSearching = false);
    }
  }

  void _onPlaybackChanged() {
    if (mounted) setState(() {});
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

  bool _matchesQuery(Audio audio, String query) {
    return audio.title.toLowerCase().contains(query) ||
        audio.artist.toLowerCase().contains(query) ||
        audio.album.toLowerCase().contains(query);
  }

  bool get _hasPlayingAudioInLibrary {
    final nowPlaying = PlayService.instance.playbackService.nowPlaying;
    if (nowPlaying == null) return false;
    // 只有当播放的音频在音乐库中时才显示定位按钮
    return AudioLibrary.instance.audioCollection
        .any((a) => a.path == nowPlaying.path);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AudioLibrary.instance,
      builder: (context, _) {
        final all = AudioLibrary.instance.audioCollection;
        final query = _searchQuery.trim().toLowerCase();
        final contentList = (_isSearching && query.isNotEmpty)
            ? all.where((a) => _matchesQuery(a, query)).toList()
            : List<Audio>.from(all);
        return UniPage<Audio>(
          pref: AppPreference.instance.audiosPagePref,
          title: "音乐库",
          subtitle: _isSearching
              ? "匹配 ${contentList.length} 首乐曲"
              : "${contentList.length} 首乐曲",
          contentList: contentList,
          headerSearchField: _isSearching ? _buildSearchField() : null,
          contentBuilder: (context, item, i, multiSelectController) =>
              AudioTile(
            audioIndex: i,
            playlist: contentList,
            // locateTo 只用于滚动定位，不再当高亮：之前定位过的项会一直保持主题色，
            // 切歌后看起来像"两首都在播放"。正在播放的高亮由 _isNowPlaying 负责。
            multiSelectController: multiSelectController,
          ),
          enableShufflePlay: true,
          enableSortMethod: true,
          enableSortOrder: true,
          enableContentViewSwitch: true,
          locateTo: widget.locateTo,
          multiSelectController: _multiSelectController,
          showBackButton: false,
          showSettingsButton: true,
          emptyStateBuilder: (context) => Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(CupertinoIcons.music_house_fill, fill: 1,
                    size: 64, color: Theme.of(context).colorScheme.outline),
                const SizedBox(height: 16),
                Text('音乐库为空',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(height: 8),
                Text('从云服务扫描音频或添加本地文件夹',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 13)),
              ],
            ),
          ),
          multiSelectViewActions: [
            BatchScrapeMetadata(multiSelectController: _multiSelectController),
            AddAllToPlaylist(multiSelectController: _multiSelectController),
            RemoveFromLibrary(multiSelectController: _multiSelectController),
            MultiSelectSelectOrClearAll(
              multiSelectController: _multiSelectController,
              contentList: contentList,
            ),
            MultiSelectExit(multiSelectController: _multiSelectController),
          ],
          primaryAction: ListenableBuilder(
            listenable: PlayService.instance.playbackService,
            builder: (context, _) => LocatePlayingButton(
              hasPlayingAudio: _hasPlayingAudioInLibrary,
              onLocate: () {
                final nowPlaying =
                    PlayService.instance.playbackService.nowPlaying;
                if (nowPlaying == null) return;
                // 通过 push 带上 locateTo 参数，让 UniPage 自动滚动
                context.push('/audios', extra: nowPlaying);
              },
            ),
          ),
          glassMenuItems: [
            if (_hasPlayingAudioInLibrary)
              GlassMenuItem(
                title: '定位播放文件',
                icon: const Icon(CupertinoIcons.scope, fill: 1, size: 20),
                onTap: () {
                  final nowPlaying =
                      PlayService.instance.playbackService.nowPlaying;
                  if (nowPlaying == null) return;
                  context.push('/audios', extra: nowPlaying);
                },
              ),
          ],
          headerActionButtons: _isSearching
              ? null
              : [
                  HeaderActionButton(
                    icon: CupertinoIcons.search,
                    label: '搜索',
                    onTap: _startSearch,
                  ),
                  HeaderActionButton(
                    icon: CupertinoIcons.list_number,
                    label: '顺序播放',
                    onTap: () => PlayService.instance.playbackService.play(
                      0,
                      contentList,
                    ),
                  ),
                  HeaderActionButton(
                    icon: CupertinoIcons.shuffle_thick,
                    label: '随机播放',
                    onTap: () => PlayService.instance.playbackService
                        .shuffleAndPlay(contentList),
                  ),
                ],
          sortMethods: [
            SortMethodDesc(
              icon: CupertinoIcons.textformat,
              name: "标题",
              method: (list, order) {
                switch (order) {
                  case SortOrder.ascending:
                    list.sort((a, b) => a.title.localeCompareTo(b.title));
                    break;
                  case SortOrder.decending:
                    list.sort((a, b) => b.title.localeCompareTo(a.title));
                    break;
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
                    break;
                  case SortOrder.decending:
                    list.sort((a, b) => b.artist.localeCompareTo(a.artist));
                    break;
                }
              },
            ),
            SortMethodDesc(
              icon: CupertinoIcons.music_albums_fill,
              name: "专辑",
              method: (list, order) {
                switch (order) {
                  case SortOrder.ascending:
                    list.sort((a, b) => a.album.localeCompareTo(b.album));
                    break;
                  case SortOrder.decending:
                    list.sort((a, b) => b.album.localeCompareTo(b.album));
                    break;
                }
              },
            ),
            SortMethodDesc(
              icon: CupertinoIcons.clock_fill,
              name: "创建时间",
              method: (list, order) {
                switch (order) {
                  case SortOrder.ascending:
                    list.sort((a, b) => a.created.compareTo(b.created));
                    break;
                  case SortOrder.decending:
                    list.sort((a, b) => a.created.compareTo(b.created));
                    break;
                }
              },
            ),
            SortMethodDesc(
              icon: CupertinoIcons.pencil_circle_fill,
              name: "修改时间",
              method: (list, order) {
                switch (order) {
                  case SortOrder.ascending:
                    list.sort((a, b) => a.modified.compareTo(b.modified));
                    break;
                  case SortOrder.decending:
                    list.sort((a, b) => b.modified.compareTo(b.modified));
                    break;
                }
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildSearchField() {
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
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    style:
                        TextStyle(fontSize: 14, color: scheme.onSurface),
                    cursorColor: scheme.primary,
                    decoration: InputDecoration(
                      hintText: '搜索当前音乐库...',
                      hintStyle: TextStyle(
                          fontSize: 14, color: scheme.onSurfaceVariant),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                    onChanged: (value) =>
                        setState(() => _searchQuery = value),
                  ),
                ),
                if (_searchController.text.isNotEmpty)
                  GestureDetector(
                    onTap: () {
                      _searchController.clear();
                      setState(() => _searchQuery = '');
                      _searchFocusNode.requestFocus();
                    },
                    child: Icon(CupertinoIcons.xmark,
                        size: 16, color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        GestureDetector(
          onTap: _exitSearch,
          child: Text('取消',
              style: TextStyle(fontSize: 15, color: scheme.primary)),
        ),
      ],
    );
  }
}
