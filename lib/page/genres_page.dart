import 'package:coriander_player/app_preference.dart';
import 'package:coriander_player/component/audio_tile.dart';
import 'package:coriander_player/component/header_action_button.dart';
import 'package:coriander_player/component/nav_search_button.dart';
import 'package:coriander_player/component/page_search_field.dart';
import 'package:coriander_player/app_paths.dart' as app_paths;
import 'package:coriander_player/library/audio_library.dart';
import 'package:coriander_player/library/genre_service.dart';
import 'package:coriander_player/page/uni_page_components.dart';
import 'package:coriander_player/utils.dart';
import 'package:coriander_player/page/uni_page.dart';
import 'package:coriander_player/play_service/play_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:go_router/go_router.dart';

class GenresPage extends StatefulWidget {
  const GenresPage({super.key});

  @override
  State<GenresPage> createState() => _GenresPageState();
}

class _GenresPageState extends State<GenresPage> {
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
    return ListenableBuilder(
      listenable: GenreService.instance,
      builder: (context, _) {
        final all = GenreService.instance.genres;
        final query = _searchQuery.trim().toLowerCase();
        final searching = _isSearching && query.isNotEmpty;
        final contentList = searching
            ? all.where((g) => g.name.toLowerCase().contains(query)).toList()
            : all;
        return UniPage<Genre>(
          pref: AppPreference.instance.genresPagePref,
          title: "流派",
          subtitle: searching
              ? "匹配 ${contentList.length} 个流派"
              : "${contentList.length} 个流派",
          contentList: contentList,
          contentBuilder: (context, item, i, multiSelectController) =>
              _GenreTile(genre: item),
          enableShufflePlay: false,
          enableSortMethod: true,
          enableSortOrder: true,
          enableContentViewSwitch: true,
          navActions: [
            NavSearchButton(
              isActive: _isSearching,
              onTap: _isSearching ? _exitSearch : _startSearch,
            ),
          ],
          headerSearchField: _isSearching
              ? PageSearchField(
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  hintText: '搜索流派...',
                  onChanged: (v) => setState(() => _searchQuery = v),
                  onClear: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                    _searchFocusNode.requestFocus();
                  },
                  onExit: _exitSearch,
                )
              : null,
          sortMethods: [
            SortMethodDesc(
              icon: CupertinoIcons.textformat,
              name: "名称",
              method: (list, order) {
                switch (order) {
                  case SortOrder.ascending:
                    list.sort((a, b) => a.name.localeCompareTo(b.name));
                    break;
                  case SortOrder.decending:
                    list.sort((a, b) => b.name.localeCompareTo(a.name));
                    break;
                }
              },
            ),
            SortMethodDesc(
              icon: CupertinoIcons.music_note,
              name: "作品数量",
              method: (list, order) {
                switch (order) {
                  case SortOrder.ascending:
                    list.sort(
                        (a, b) => a.works.length.compareTo(b.works.length));
                    break;
                  case SortOrder.decending:
                    list.sort(
                        (a, b) => b.works.length.compareTo(a.works.length));
                    break;
                }
              },
            ),
          ],
        );
      },
    );
  }
}

class _GenreTile extends StatelessWidget {
  const _GenreTile({required this.genre});

  final Genre genre;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final useGlass = AppPreference.instance.glassActive;
    return Tooltip(
      message: genre.name,
      child: Semantics(
        identifier: "genre_tile",
        button: true,
        child: InkWell(
          onTap: () {
            context.push(
              app_paths.GENRE_DETAIL_PAGE,
              extra: genre,
            );
          },
          borderRadius: BorderRadius.circular(useGlass ? 14.0 : 8.0),
          child: Container(
            padding: const EdgeInsets.all(8.0),
            decoration: useGlass
                ? BoxDecoration(
                    color: scheme.surface.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(14.0),
                    border: Border.all(
                      color: scheme.onSurface.withValues(alpha: 0.05),
                      width: 0.5,
                    ),
                  )
                : null,
            child: Row(
              children: [
                Container(
                  width: 48.0,
                  height: 48.0,
                  decoration: BoxDecoration(
                    color: useGlass
                        ? scheme.primary.withValues(alpha: 0.7)
                        : scheme.primaryContainer,
                    gradient: useGlass
                        ? LinearGradient(
                            colors: [
                              scheme.primary.withValues(alpha: 0.7),
                              scheme.primary.withValues(alpha: 0.4),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          )
                        : null,
                    borderRadius: BorderRadius.circular(8.0),
                  ),
                  child: Icon(
                    fill: 1,
                    Symbols.category_rounded,
                    color: useGlass
                        ? scheme.onPrimary.withValues(alpha: 0.9)
                        : scheme.onPrimaryContainer,
                    size: 24,
                  ),
                ),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          genre.name,
                          softWrap: false,
                          maxLines: 1,
                          style: TextStyle(color: scheme.onSurface),
                        ),
                        Text(
                          "${genre.works.length} 首乐曲",
                          softWrap: false,
                          maxLines: 1,
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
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

class GenreDetailPage extends StatefulWidget {
  const GenreDetailPage({super.key, required this.genre});

  final Genre genre;

  @override
  State<GenreDetailPage> createState() => _GenreDetailPageState();
}

class _GenreDetailPageState extends State<GenreDetailPage> {
  final multiSelectController = MultiSelectController<Audio>();

  // 页内搜索：过滤当前流派曲目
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
    multiSelectController.dispose();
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

  @override
  Widget build(BuildContext context) {
    final query = _searchQuery.trim().toLowerCase();
    final searching = _isSearching && query.isNotEmpty;
    final all = widget.genre.works;
    final contentList = searching
        ? all.where((a) => _matches(a, query)).toList()
        : List<Audio>.from(all);

    return UniPage<Audio>(
      pref: AppPreference.instance.genreDetailPagePref,
      title: widget.genre.name,
      subtitle: searching
          ? "匹配 ${contentList.length} 首乐曲"
          : "${contentList.length} 首乐曲",
      contentList: contentList,
      contentBuilder: (context, item, i, multiSelectController) => AudioTile(
        audioIndex: i,
        playlist: contentList,
        multiSelectController: multiSelectController,
      ),
      enableShufflePlay: true,
      enableSortMethod: true,
      enableSortOrder: true,
      enableContentViewSwitch: true,
      headerSearchField: _isSearching
          ? PageSearchField(
              controller: _searchController,
              focusNode: _searchFocusNode,
              hintText: '搜索当前流派...',
              onChanged: (v) => setState(() => _searchQuery = v),
              onClear: () {
                _searchController.clear();
                setState(() => _searchQuery = '');
                _searchFocusNode.requestFocus();
              },
              onExit: _exitSearch,
            )
          : null,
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
      multiSelectController: multiSelectController,
      multiSelectViewActions: [
        AddAllToPlaylist(multiSelectController: multiSelectController),
        MultiSelectSelectOrClearAll(
          multiSelectController: multiSelectController,
          contentList: contentList,
        ),
        MultiSelectExit(multiSelectController: multiSelectController),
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
                list.sort((a, b) => b.album.localeCompareTo(a.album));
                break;
            }
          },
        ),
      ],
    );
  }
}
