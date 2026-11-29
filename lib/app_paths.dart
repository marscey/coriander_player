// ignore_for_file: constant_identifier_names

const String AUDIOS_PAGE = "/audios";

/// 详情页统一指向现存路由（旧路径 `/audios/detail` 已无对应 GoRoute，
/// 之前从"音乐详情"点艺术家/专辑会 push 到未注册路径，表现为一片空白）。
const String AUDIO_DETAIL_PAGE = AUDIO_DETAIL_PAGE_NEW;
const String AUDIO_DETAIL_PAGE_NEW = "/audio-detail";

const String CATEGORIES_PAGE = "/categories";
const String ARTISTS_PAGE = "/categories/artists";
const String ARTIST_DETAIL_PAGE = ARTIST_DETAIL_PAGE_NEW;
const String ARTIST_DETAIL_PAGE_NEW = "/artist-detail";
const String ALBUMS_PAGE = "/categories/albums";
const String ALBUM_DETAIL_PAGE = ALBUM_DETAIL_PAGE_NEW;
const String ALBUM_DETAIL_PAGE_NEW = "/album-detail";
const String GENRES_PAGE = "/categories/genres";
const String GENRE_DETAIL_PAGE = "/categories/genres/detail";

const String FOLDERS_PAGE = "/folders";
const String FOLDER_DETAIL_PAGE = "/folders/detail";

const String PLAYLISTS_PAGE = "/playlists";
const String PLAYLIST_DETAIL_PAGE = "/playlists/detail";

const String SEARCH_PAGE = "/search";
const String SEARCH_BROWSE_PAGE = "/search/browse";
const String SEARCH_RESULT_PAGE = "/search/result";

const String NOW_PLAYING_PAGE = "/nowplaying";

const String SETTINGS_PAGE = "/settings";
const String SETTINGS_ISSUE_PAGE = "/settings/issue";

const String WELCOMING_PAGE = "/welcoming";

const String UPDATING_DIALOG = "/updating";

const String CLOUD_CONNECTIONS_PAGE = "/cloud";
const String CLOUD_BROWSER_PAGE =
    "/cloud/browser"; // 实际路径: /cloud/browser/:connectionId

/// 可以作为 start page 的 pages
/// 顺序与移动端底部导航栏一致：音乐库、歌单、类别、连接
/// 设置页面已移至顶级路由（push 进入），不再作为 tab
const List<String> START_PAGES = [
  AUDIOS_PAGE,
  PLAYLISTS_PAGE,
  CATEGORIES_PAGE,
  CLOUD_CONNECTIONS_PAGE,
];
