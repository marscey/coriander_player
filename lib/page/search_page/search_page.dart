import 'package:coriander_player/cloud_index/cloud_index_models.dart';
import 'package:coriander_player/cloud_index/cloud_index_store.dart';
import 'package:coriander_player/cloud_service/cloud_audio_player.dart';
import 'package:coriander_player/cloud_service/cloud_service_manager.dart';
import 'package:coriander_player/library/audio_library.dart';
import 'package:coriander_player/app_preference.dart';
import 'package:coriander_player/page/page_scaffold.dart';
import 'package:coriander_player/page/glass_page_scaffold.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';

class UnionSearchResult {
  String query;

  List<Audio> audios = [];
  List<Artist> artists = [];
  List<Album> album = [];

  UnionSearchResult(this.query);

  static UnionSearchResult search(String query) {
    final result = UnionSearchResult(query);

    final queryInLowerCase = query.toLowerCase();
    final library = AudioLibrary.instance;

    for (int i = 0; i < library.audioCollection.length; i++) {
      if (library.audioCollection[i].title
          .toLowerCase()
          .contains(queryInLowerCase)) {
        result.audios.add(library.audioCollection[i]);
      }
    }

    for (Artist item in library.artistCollection.values) {
      if (item.name.toLowerCase().contains(queryInLowerCase)) {
        result.artists.add(item);
      }
    }

    for (Album item in library.albumCollection.values) {
      if (item.name.toLowerCase().contains(queryInLowerCase)) {
        result.album.add(item);
      }
    }

    // 网盘索引：本地 SQLite 索引里按文件名 / 路径搜，不碰网络。
    // 已经在音乐库里的（扫到库过的）按 path 去重，只补上没入库的。
    _appendCloudIndexHits(result, queryInLowerCase);
    return result;
  }

  static void _appendCloudIndexHits(UnionSearchResult result, String q) {
    if (q.trim().isEmpty) return;
    final List<IndexEntry> hits;
    try {
      hits = CloudIndexStore.instance.searchAudio(q);
    } catch (_) {
      return;
    }
    if (hits.isEmpty) return;

    final known =
        AudioLibrary.instance.audioCollection.map((a) => a.path).toSet();
    final manager = CloudServiceManager.instance;
    for (final hit in hits) {
      if (known.contains(hit.path)) continue;
      final connectionId = hit.connectionId;
      if (connectionId == null) continue;
      final service = manager.getService(connectionId);
      if (service == null) continue; // 连接已删除

      // 播放时需要用它解析流地址
      CloudAudioPlayer.registerPath(hit.path, service);

      final parsed = CloudAudioPlayer.parseFileName(hit.name);
      // 标签层：这首被播放过（已补全标签）就用真实的；否则只用文件名解析，
      // 专辑位留空——目录名不是专辑，放上去会误导。
      final hasTag = hit.hasTag;
      final title = hasTag && hit.title.isNotEmpty ? hit.title : parsed.title;
      final artist =
          hasTag && hit.artist.isNotEmpty ? hit.artist : parsed.artist;
      final album = hasTag ? hit.album : '';
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final audio = Audio(
        title,
        artist,
        album,
        '',
        null,
        '',
        hit.durationMs ~/ 1000,
        0,
        null,
        null,
        hit.path,
        now,
        now,
        'Cloud',
        connectionId: connectionId,
        fileSize: hit.size > 0 ? hit.size : null,
      );
      if (artist.isEmpty) {
        // 空字符串 split 出来是 ['']，会把"艺术家"菜单撑出一个空项
        audio.splitedArtists = [];
      }
      result.audios.add(audio);
      known.add(hit.path);
    }
  }
}

class SearchPage extends StatelessWidget {
  const SearchPage({super.key});

  @override
  Widget build(BuildContext context) {
    final useGlass = AppPreference.instance.glassActive &&
        (Theme.of(context).platform == TargetPlatform.iOS ||
            Theme.of(context).platform == TargetPlatform.android);

    if (useGlass) {
      return const _GlassSearchPage();
    }
    return const _MaterialSearchPage();
  }
}

class _MaterialSearchPage extends StatelessWidget {
  const _MaterialSearchPage();

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: "搜索",
      actions: const [],
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                fill: 1,
                CupertinoIcons.search,
                size: 64,
                color: Theme.of(context).colorScheme.outline,
              ),
              const SizedBox(height: 24),
              Text(
                "在底部搜索栏输入关键词",
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                "支持搜索歌曲、艺术家、专辑",
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassSearchPage extends StatelessWidget {
  const _GlassSearchPage();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GlassPageScaffold(
      title: "搜索",
      subtitle: "在底部搜索栏输入关键词",
      showSettingsButton: true,
      body: CustomScrollView(
        slivers: [
          SliverFillRemaining(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          scheme.primary.withValues(alpha: 0.35),
                          scheme.primary.withValues(alpha: 0.15),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: Icon(
                      fill: 1,
                      CupertinoIcons.search,
                      size: 44,
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    "开始搜索",
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    "在底部搜索栏输入关键词\n支持搜索歌曲、艺术家、专辑",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 14,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SliverToBoxAdapter(
            child: SizedBox(height: 200),
          ),
        ],
      ),
    );
  }
}
