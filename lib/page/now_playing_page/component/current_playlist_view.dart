import 'package:coriander_player/component/playing_indicator.dart';
import 'package:coriander_player/component/playlist_audio_item.dart';
import 'package:coriander_player/play_service/play_service.dart';
import 'package:flutter/material.dart';

class CurrentPlaylistView extends StatefulWidget {
  const CurrentPlaylistView({super.key});

  @override
  State<CurrentPlaylistView> createState() => _CurrentPlaylistViewState();
}

class _CurrentPlaylistViewState extends State<CurrentPlaylistView> {
  final playbackService = PlayService.instance.playbackService;
  late final ScrollController scrollController;

  void _toNowPlaying() {
    if (scrollController.hasClients) {
      final itemHeight = 56.0;
      final viewportHeight = scrollController.position.viewportDimension;
      final targetOffset = playbackService.playlistIndex * itemHeight -
          (viewportHeight / 2) +
          (itemHeight / 2);
      final maxExtent = scrollController.position.maxScrollExtent;
      scrollController.animateTo(
        targetOffset.clamp(0.0, maxExtent),
        duration: const Duration(milliseconds: 300),
        curve: Curves.fastOutSlowIn,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    scrollController = ScrollController(
      initialScrollOffset: playbackService.playlistIndex * 56.0,
    );
    playbackService.addListener(_toNowPlaying);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final topPadding = MediaQuery.of(context).padding.top;

    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: topPadding + 56.0),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.0),
            child: ListenableBuilder(
              listenable: Listenable.merge([
                playbackService,
                playbackService.playlist,
              ]),
              builder: (context, _) {
                return Row(
                  children: [
                    Text(
                      "播放列表",
                      style: TextStyle(
                        color: scheme.onSecondaryContainer,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    LocatePlayingButton(
                      hasPlayingAudio: playbackService.nowPlaying != null,
                      onLocate: _toNowPlaying,
                    ),
                  ],
                );
              },
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                playbackService,
                playbackService.playlist,
                playbackService.shuffle,
              ]),
              builder: (context, _) {
                return ListView.separated(
                  controller: scrollController,
                  padding: const EdgeInsets.symmetric(horizontal: 8.0),
                  itemCount: playbackService.playlist.value.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 6.0),
                  itemBuilder: (context, index) {
                    final item = playbackService.playlist.value[index];
                    return PlaylistAudioItem(
                      key: ValueKey(item.path),
                      audio: item,
                      index: index,
                      textColor: scheme.onSecondaryContainer,
                      onTap: () {
                        playbackService.playIndexOfPlaylist(index);
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    super.dispose();
    playbackService.removeListener(_toNowPlaying);
    scrollController.dispose();
  }
}
