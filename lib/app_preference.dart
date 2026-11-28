import 'dart:convert';
import 'dart:io';

import 'package:coriander_player/app_settings.dart';
import 'package:coriander_player/page/now_playing_page/component/lyric_view_controls.dart';
import 'package:coriander_player/page/now_playing_page/page.dart';
import 'package:coriander_player/page/uni_page.dart';
import 'package:coriander_player/play_service/playback_service.dart';
import 'package:coriander_player/platform_helper.dart';
import 'package:coriander_player/utils.dart';

class PagePreference {
  int sortMethod;
  SortOrder sortOrder;
  ContentView contentView;

  PagePreference(this.sortMethod, this.sortOrder, this.contentView);

  Map toMap() => {
        "sortMethod": sortMethod,
        "sortOrder": sortOrder.name,
        "contentView": contentView.name,
      };

  factory PagePreference.fromMap(Map? map) => PagePreference(
        map?["sortMethod"] ?? 0,
        SortOrder.fromString(map?["sortOrder"]) ?? SortOrder.ascending,
        ContentView.fromString(map?["contentView"]) ?? ContentView.list,
      );
}

class NowPlayingPagePreference {
  NowPlayingViewMode nowPlayingViewMode;
  LyricTextAlign lyricTextAlign;
  double lyricFontSize;
  double translationFontSize;

  NowPlayingPagePreference(
    this.nowPlayingViewMode,
    this.lyricTextAlign,
    this.lyricFontSize,
    this.translationFontSize,
  );

  Map toMap() => {
        "nowPlayingViewMode": nowPlayingViewMode.name,
        "lyricTextAlign": lyricTextAlign.name,
        "lyricFontSize": lyricFontSize,
        "translationFontSize": translationFontSize,
      };

  factory NowPlayingPagePreference.fromMap(Map? map) {
    return NowPlayingPagePreference(
      NowPlayingViewMode.fromString(map?["nowPlayingViewMode"]) ??
          NowPlayingViewMode.withLyric,
      LyricTextAlign.fromString(map?["lyricTextAlign"]) ??
          LyricTextAlign.center,
      map?["lyricFontSize"] ?? 20.0,
      map?["translationFontSize"] ?? 16.0,
    );
  }
}

class PlaybackPreference {
  PlayMode playMode;
  double volumeDsp;

  PlaybackPreference(this.playMode, this.volumeDsp);

  Map toMap() => {
        "playMode": playMode.name,
        "volumeDsp": volumeDsp,
      };

  factory PlaybackPreference.fromMap(Map? map) => PlaybackPreference(
        PlayMode.fromString(map?["playMode"]) ?? PlayMode.forward,
        map?["volumeDsp"] ?? 1.0,
      );
}

class AppPreference {
  var audiosPagePref = PagePreference(0, SortOrder.ascending, ContentView.list);

  var artistsPagePref =
      PagePreference(0, SortOrder.ascending, ContentView.table);

  var artistDetailPagePref =
      PagePreference(2, SortOrder.ascending, ContentView.list);

  var albumsPagePref =
      PagePreference(0, SortOrder.ascending, ContentView.table);

  var albumDetailPagePref =
      PagePreference(2, SortOrder.ascending, ContentView.list);

  var genresPagePref =
      PagePreference(0, SortOrder.ascending, ContentView.table);

  var genreDetailPagePref =
      PagePreference(0, SortOrder.ascending, ContentView.list);

  var categoriesPagePref =
      PagePreference(0, SortOrder.ascending, ContentView.list);

  var foldersPagePref =
      PagePreference(0, SortOrder.ascending, ContentView.list);

  var folderDetailPagePref =
      PagePreference(0, SortOrder.ascending, ContentView.list);

  var playlistsPagePref =
      PagePreference(0, SortOrder.ascending, ContentView.list);

  var playlistDetailPagePref =
      PagePreference(0, SortOrder.ascending, ContentView.list);

  var recentPlaysPagePref =
      PagePreference(0, SortOrder.ascending, ContentView.list);

  int startPage = 0;

  /// 是否启用 Liquid Glass 界面（重启后生效）
  ///
  /// 这是“用户意愿”的原始值，不要直接用来判断界面形态；
  /// 需要判断当前是否按 Glass 渲染时统一用 [glassActive]。
  bool liquidGlassEnabled = false;

  /// 桌面端「实验性 Glass」开关（默认关闭，重启生效）
  ///
  /// 桌面端 UI（导航栏、多窗口、鼠标 hover 等）尚未完整适配 Glass，
  /// 因此单独给一个实验开关，避免默认开启带来半玻璃半 Material 的效果。
  bool desktopGlassExperimental = false;

  /// Glass 界面当前是否生效
  ///
  /// 唯一口径：移动端看 [liquidGlassEnabled]；
  /// 桌面端还需要 [desktopGlassExperimental] 一起打开。
  /// 全项目三十多处判断都走这里，不要各自写死平台条件。
  bool get glassActive =>
      liquidGlassEnabled &&
      (PlatformHelper.isMobile ||
          (PlatformHelper.isDesktop && desktopGlassExperimental));

  var playbackPref = PlaybackPreference(PlayMode.forward, 1.0);

  var nowPlayingPagePref = NowPlayingPagePreference(
      NowPlayingViewMode.withLyric, LyricTextAlign.center, 20.0, 16.0);

  Future<void> save() async {
    try {
      final supportPath = (await getAppDataDir()).path;
      final appPreferencePath =
          PlatformHelper.joinPaths([supportPath, "app_preference.json"]);

      Map prefMap = {
        "audiosPagePref": audiosPagePref.toMap(),
        "artistsPagePref": artistsPagePref.toMap(),
        "artistDetailPagePref": artistDetailPagePref.toMap(),
        "albumsPagePref": albumsPagePref.toMap(),
        "albumDetailPagePref": albumDetailPagePref.toMap(),
        "genresPagePref": genresPagePref.toMap(),
        "genreDetailPagePref": genreDetailPagePref.toMap(),
        "categoriesPagePref": categoriesPagePref.toMap(),
        "foldersPagePref": foldersPagePref.toMap(),
        "folderDetailPagePref": folderDetailPagePref.toMap(),
        "playlistsPagePref": playlistsPagePref.toMap(),
        "playlistDetailPagePref": playlistDetailPagePref.toMap(),
        "recentPlaysPagePref": recentPlaysPagePref.toMap(),
        "startPage": startPage,
        "liquidGlassEnabled": liquidGlassEnabled,
        "desktopGlassExperimental": desktopGlassExperimental,
        "playbackPref": playbackPref.toMap(),
        "nowPlayingPagePref": nowPlayingPagePref.toMap(),
      };

      final prefJson = json.encode(prefMap);
      final output = await File(appPreferencePath).create(recursive: true);
      await output.writeAsString(prefJson);
    } catch (err, trace) {
      LOGGER.e(err, stackTrace: trace);
    }
  }

  static Future<void> read() async {
    try {
      final supportPath = (await getAppDataDir()).path;
      final appPreferencePath =
          PlatformHelper.joinPaths([supportPath, "app_preference.json"]);

      final prefJson = await File(appPreferencePath).readAsString();
      final Map prefMap = json.decode(prefJson);

      instance.audiosPagePref =
          PagePreference.fromMap(prefMap["audiosPagePref"]);
      instance.artistsPagePref =
          PagePreference.fromMap(prefMap["artistsPagePref"]);
      instance.artistDetailPagePref = PagePreference.fromMap(
        prefMap["artistDetailPagePref"],
      );
      instance.albumsPagePref =
          PagePreference.fromMap(prefMap["albumsPagePref"]);
      instance.albumDetailPagePref = PagePreference.fromMap(
        prefMap["albumDetailPagePref"],
      );
      instance.genresPagePref =
          PagePreference.fromMap(prefMap["genresPagePref"]);
      instance.genreDetailPagePref = PagePreference.fromMap(
        prefMap["genreDetailPagePref"],
      );
      instance.categoriesPagePref = PagePreference.fromMap(
        prefMap["categoriesPagePref"],
      );
      instance.foldersPagePref =
          PagePreference.fromMap(prefMap["foldersPagePref"]);
      instance.folderDetailPagePref = PagePreference.fromMap(
        prefMap["folderDetailPagePref"],
      );
      instance.playlistsPagePref = PagePreference.fromMap(
        prefMap["playlistsPagePref"],
      );
      instance.playlistDetailPagePref = PagePreference.fromMap(
        prefMap["playlistDetailPagePref"],
      );
      instance.recentPlaysPagePref = PagePreference.fromMap(
        prefMap["recentPlaysPagePref"],
      );
      instance.startPage = prefMap["startPage"];
      instance.liquidGlassEnabled = prefMap["liquidGlassEnabled"] ?? false;
      instance.desktopGlassExperimental =
          prefMap["desktopGlassExperimental"] ?? false;
      instance.playbackPref =
          PlaybackPreference.fromMap(prefMap["playbackPref"]);
      instance.nowPlayingPagePref =
          NowPlayingPagePreference.fromMap(prefMap["nowPlayingPagePref"]);
    } catch (err, trace) {
      LOGGER.e(err, stackTrace: trace);
    }
  }

  static final AppPreference instance = AppPreference();
}
