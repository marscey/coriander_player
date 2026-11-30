import 'package:coriander_player/utils.dart';
import 'package:coriander_player/glass_theme/glass_controls.dart';
import 'package:coriander_player/library/audio_library.dart';
import 'package:coriander_player/component/album_tile.dart';
import 'package:coriander_player/component/artist_tile.dart';
import 'package:coriander_player/src/rust/api/utils.dart';
import 'package:coriander_player/platform_helper.dart';
import 'package:coriander_player/app_paths.dart' as app_paths;
import 'package:coriander_player/page/cloud_service/cloud_file_browser.dart';
import 'package:coriander_player/cloud_service/cloud_path_label.dart';
import 'package:coriander_player/page/glass_page_scaffold.dart';
import 'package:coriander_player/glass_theme/glass_presets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';

class GlassAudioDetailPage extends StatelessWidget {
  const GlassAudioDetailPage({super.key, required this.audio});

  final Audio audio;

  static String _getShowInExplorerLabel() {
    if (PlatformHelper.isMacOS) return "在 Finder 中显示";
    if (PlatformHelper.isLinux) return "在文件管理器中显示";
    return "在文件资源管理器中显示";
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;
    // 搜索索引命中、还没读标签的歌不在音乐库集合里：用临时 Artist/Album 承载
    // 这一首，保证详情页能渲染、点进去有内容（之前这里 `!` 直接把页面炸成空白）
    final library = AudioLibrary.instance;
    final artists = [
      for (final name in audio.splitedArtists)
        if (name.isNotEmpty)
          library.artistCollection[name] ??
              (Artist(name: name)..works.add(audio)),
    ];
    final album = audio.album.isEmpty
        ? null
        : (library.albumCollection[audio.album] ??
            (Album(name: audio.album)..works.add(audio)));
    const space = SizedBox(height: 12.0);

    final coverSize = isMobile ? 120.0 : 200.0;
    final styleTitle =
        TextStyle(fontSize: isMobile ? 20 : 22, color: scheme.onSurface);
    final styleContent = TextStyle(fontSize: 16, color: scheme.onSurface);
    final placeholder = Icon(
      fill: 1,
      CupertinoIcons.photo,
      color: scheme.onSurface,
      size: coverSize,
    );

    return GlassPageScaffold(
      title: "音乐详情",
      showBackButton: true,
      customBackground: buildGlassBackground(scheme),
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 96.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const GlassPageHeader(title: "音乐详情"),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  space,
                  // 封面 + 歌曲信息：手机横排紧凑布局，桌面横排
                  FutureBuilder(
                    future: audio.mediumCover,
                    builder: (context, snapshot) {
                      final coverWidget = switch (snapshot.connectionState) {
                        ConnectionState.done => snapshot.data == null
                            ? placeholder
                            : ClipRRect(
                                borderRadius: BorderRadius.circular(8.0),
                                child: Image(
                                  image: snapshot.data!,
                                  width: coverSize,
                                  height: coverSize,
                                  errorBuilder: (_, __, ___) => placeholder,
                                ),
                              ),
                        _ => SizedBox(
                            width: coverSize,
                            height: coverSize,
                            child: const Center(child: AppSpinner()),
                          ),
                      };

                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          coverWidget,
                          const SizedBox(width: 16),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 4.0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(audio.title, style: styleTitle),
                                  const SizedBox(height: 8),
                                  if (audio.artist.isNotEmpty)
                                    Text(audio.artist,
                                        style: TextStyle(
                                            fontSize: 14,
                                            color: scheme.onSurfaceVariant)),
                                  if (audio.album.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(audio.album,
                                        style: TextStyle(
                                            fontSize: 13,
                                            color: scheme.onSurfaceVariant)),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  space,

                  /// artists
                  if (artists.isNotEmpty)
                    _AudioDetailTile(
                      title: "艺术家",
                      isMobile: isMobile,
                      detail: Wrap(
                        spacing: 8.0,
                        runSpacing: 8.0,
                        children: [
                          for (final a in artists)
                            SizedBox(
                              width: isMobile ? double.infinity : 300,
                              child: ArtistTile(artist: a),
                            ),
                        ],
                      ),
                    ),

                  /// album
                  if (album != null)
                    _AudioDetailTile(
                      title: "专辑",
                      isMobile: isMobile,
                      detail: AlbumTile(album: album),
                    ),
                  _AudioDetailTile(
                    title: "音轨",
                    isMobile: isMobile,
                    detail:
                        Text(audio.track > 0 ? audio.track.toString() : "—"),
                  ),
                  if (audio.genre.isNotEmpty)
                    _AudioDetailTile(
                      title: "流派",
                      isMobile: isMobile,
                      detail: Text(audio.genre),
                    ),
                  if (audio.date.isNotEmpty)
                    _AudioDetailTile(
                      title: "发行日期",
                      isMobile: isMobile,
                      detail: Text(audio.date),
                    ),
                  if (audio.year != null)
                    _AudioDetailTile(
                      title: "年份",
                      isMobile: isMobile,
                      detail: Text(audio.year.toString()),
                    ),
                  _AudioDetailTile(
                    title: "时长",
                    isMobile: isMobile,
                    detail: Text(Duration(
                      milliseconds: (audio.duration * 1000).toInt(),
                    ).toStringHMMSS()),
                  ),
                  _AudioDetailTile(
                    title: "码率",
                    isMobile: isMobile,
                    detail: Text("${audio.bitrate} kbps"),
                  ),
                  _AudioDetailTile(
                    title: "采样率",
                    isMobile: isMobile,
                    detail: Text("${audio.sampleRate} hz"),
                  ),

                  /// path
                  _AudioDetailTile(
                    title: "路径",
                    isMobile: isMobile,
                    detail: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (audio.isCloudAudio)
                          TextButton(
                            onPressed: () {
                              final connectionId = audio.connectionId;
                              if (connectionId == null) return;
                              final playingPath = audio.path;
                              final dirPath = playingPath.contains('/')
                                  ? playingPath.substring(
                                      0, playingPath.lastIndexOf('/'))
                                  : '';
                              context.push(
                                '${app_paths.CLOUD_BROWSER_PAGE}/$connectionId',
                                extra: CloudBrowserArgs(dirPath, playingPath),
                              );
                            },
                            child: const Text("在云服务中显示"),
                          )
                        else
                          TextButton(
                            onPressed: () async {
                              final result =
                                  await showInExplorer(path: audio.path);
                              if (!result && context.mounted) {
                                showTextOnSnackBar("打开失败");
                              }
                            },
                            child: Text(_getShowInExplorerLabel()),
                          ),
                        Text(describeAudioPath(audio), style: styleContent),
                      ],
                    ),
                  ),

                  /// modified
                  _AudioDetailTile(
                    title: "修改时间",
                    isMobile: isMobile,
                    detail: Text(
                      DateTime.fromMillisecondsSinceEpoch(
                        audio.modified * 1000,
                      ).toString(),
                    ),
                  ),

                  /// created
                  _AudioDetailTile(
                    title: "创建时间",
                    isMobile: isMobile,
                    detail: Text(
                      DateTime.fromMillisecondsSinceEpoch(
                        audio.created * 1000,
                      ).toString(),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AudioDetailTile extends StatelessWidget {
  const _AudioDetailTile({
    required this.title,
    required this.detail,
    this.isMobile = false,
  });

  final String title;
  final Widget detail;
  final bool isMobile;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: isMobile ? 20 : 22, color: scheme.onSurface)),
          const SizedBox(height: 4.0),
          detail,
        ],
      ),
    );
  }
}
