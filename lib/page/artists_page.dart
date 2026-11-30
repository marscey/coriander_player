import 'package:coriander_player/app_preference.dart';
import 'package:coriander_player/component/artist_tile.dart';
import 'package:coriander_player/component/header_action_button.dart';
import 'package:coriander_player/component/page_search_field.dart';
import 'package:coriander_player/utils.dart';
import 'package:coriander_player/library/audio_library.dart';
import 'package:coriander_player/page/uni_page.dart';
import 'package:flutter/cupertino.dart';

class ArtistsPage extends StatefulWidget {
  const ArtistsPage({super.key});

  @override
  State<ArtistsPage> createState() => _ArtistsPageState();
}

class _ArtistsPageState extends State<ArtistsPage> {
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
      listenable: AudioLibrary.instance,
      builder: (context, _) {
        final all = AudioLibrary.instance.artistCollection.values.toList();
        final query = _searchQuery.trim().toLowerCase();
        final searching = _isSearching && query.isNotEmpty;
        final contentList = searching
            ? all.where((a) => a.name.toLowerCase().contains(query)).toList()
            : all;
        return UniPage<Artist>(
          pref: AppPreference.instance.artistsPagePref,
          title: "艺术家",
          subtitle: searching
              ? "匹配 ${contentList.length} 位艺术家"
              : "${contentList.length} 位艺术家",
          contentList: contentList,
          contentBuilder: (_, item, __, multiSelectController) =>
              ArtistTile(artist: item),
          enableShufflePlay: false,
          enableSortMethod: true,
          enableSortOrder: true,
          enableContentViewSwitch: true,
          headerActionButtons: _isSearching
              ? null
              : [
                  HeaderActionButton(
                    icon: CupertinoIcons.search,
                    label: '搜索',
                    onTap: _startSearch,
                  ),
                ],
          headerSearchField: _isSearching
              ? PageSearchField(
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  hintText: '搜索艺术家...',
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
