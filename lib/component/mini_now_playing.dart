import 'dart:async';

import 'package:coriander_player/component/app_shell.dart';
import 'package:coriander_player/glass_theme/app_dialog.dart';
import 'package:coriander_player/component/rectangle_progress_indicator.dart';
import 'package:coriander_player/component/responsive_builder.dart';
import 'package:coriander_player/component/playlist_audio_item.dart';
import 'package:coriander_player/component/playing_indicator.dart';
import 'package:coriander_player/platform_helper.dart';
import 'package:coriander_player/play_service/play_service.dart';
import 'package:coriander_player/play_service/playback_service.dart';
import 'package:coriander_player/src/bass/bass_player.dart';
import 'package:coriander_player/app_paths.dart' as app_paths;
import 'package:coriander_player/lyric/lyric.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';

class MiniNowPlaying extends StatefulWidget {
  const MiniNowPlaying({super.key});

  @override
  State<MiniNowPlaying> createState() => _MiniNowPlayingState();
}

class _MiniNowPlayingState extends State<MiniNowPlaying> {
  @override
  void initState() {
    super.initState();
    miniPlayerVisibleNotifier.addListener(_onVisibilityChanged);
  }

  @override
  void dispose() {
    miniPlayerVisibleNotifier.removeListener(_onVisibilityChanged);
    super.dispose();
  }

  void _onVisibilityChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!miniPlayerVisibleNotifier.value) return const SizedBox.shrink();

    final isMobile = PlatformHelper.isMobile;
    return ResponsiveBuilder(builder: (context, screenType) {
      return Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            8.0,
            0,
            8.0,
            isMobile ? 8.0 : (screenType == ScreenType.small ? 8.0 : 32.0),
          ),
          child: SizedBox(
            height: 64.0,
            width: isMobile ? double.infinity : 600.0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                boxShadow: kElevationToShadow[4],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LayoutBuilder(builder: (context, constraints) {
                  return RectangleProgressIndicator(
                    size: Size(constraints.maxWidth, constraints.maxHeight),
                    child: const _NowPlayingForeground(),
                  );
                }),
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _NowPlayingForeground extends StatefulWidget {
  const _NowPlayingForeground();

  @override
  State<_NowPlayingForeground> createState() => _NowPlayingForegroundState();
}

class _NowPlayingForegroundState extends State<_NowPlayingForeground> {
  final lyricService = PlayService.instance.lyricService;
  String? _currentLyricText;
  StreamSubscription? _lyricLineSub;

  @override
  void initState() {
    super.initState();
    _lyricLineSub = lyricService.lyricLineStream.listen(_onLyricLineChanged);
  }

  @override
  void dispose() {
    _lyricLineSub?.cancel();
    super.dispose();
  }

  void _onLyricLineChanged(int lineIndex) {
    lyricService.currLyricFuture.then((lyric) {
      if (lyric == null || lineIndex < 0 || lineIndex >= lyric.lines.length) {
        if (_currentLyricText != null) {
          setState(() => _currentLyricText = null);
        }
        return;
      }
      final line = lyric.lines[lineIndex];
      final text = line is SyncLyricLine
          ? line.content
          : (line is UnsyncLyricLine ? line.content : '');
      if (text.isNotEmpty && text != _currentLyricText) {
        setState(() => _currentLyricText = text);
      } else if (text.isEmpty && _currentLyricText != null) {
        setState(() => _currentLyricText = null);
      }
    });
  }

  void _showPlaylistBottomSheet(BuildContext context) {
    final playbackService = PlayService.instance.playbackService;
    showAdaptiveSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.3,
        maxChildSize: 0.9,
        expand: false,
        builder: (context, scrollController) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: ListenableBuilder(
                      listenable: playbackService.playlist,
                      builder: (context, _) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '播放列表',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            '${playbackService.playlist.value.length} 首',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                  LocatePlayingButton(
                    hasPlayingAudio: playbackService.nowPlaying != null,
                    onLocate: () {
                      final index = playbackService.playlistIndex;
                      if (!scrollController.hasClients) return;
                      final viewportHeight =
                          scrollController.position.viewportDimension;
                      final targetOffset =
                          index * 56.0 - (viewportHeight / 2) + 28.0;
                      final maxExtent =
                          scrollController.position.maxScrollExtent;
                      scrollController.animateTo(
                        targetOffset.clamp(0.0, maxExtent),
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.fastOutSlowIn,
                      );
                    },
                  ),
                  const _SheetPlayPauseButton(),
                  const _SheetPlayModeButton(),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListenableBuilder(
                listenable: playbackService,
                builder: (context, _) {
                  final playlist = playbackService.playlist.value;
                  if (playlist.isEmpty) {
                    return const Center(child: Text('播放列表为空'));
                  }
                  return ListView.builder(
                    controller: scrollController,
                    itemCount: playlist.length,
                    itemBuilder: (context, index) {
                      final item = playlist[index];
                      return PlaylistAudioItem(
                        audio: item,
                        index: index,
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final nowPlaying = PlayService.instance.playbackService.nowPlaying;
    return Semantics(
      label:
          '迷你播放器 - ${nowPlaying != null ? nowPlaying.title : "Coriander Player"}',
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(8.0),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8.0),
          child: ListenableBuilder(
            listenable: PlayService.instance.playbackService,
            builder: (context, _) {
              final playbackService = PlayService.instance.playbackService;
              final nowPlaying = playbackService.nowPlaying;
              final placeholder = Icon(fill: 1, 
                CupertinoIcons.photo,
                size: 48.0,
                color: scheme.onSecondaryContainer,
              );

              return Row(
                children: [
                  // 封面 + 文字区域：点击跳转到正在播放页
                  Expanded(
                    child: InkWell(
                      onTap: () => context.push(app_paths.NOW_PLAYING_PAGE),
                      borderRadius: BorderRadius.circular(8.0),
                      child: Row(
                        children: [
                          nowPlaying != null
                              ? FutureBuilder(
                                  future: nowPlaying.cover,
                                  builder: (context, snapshot) =>
                                      switch (snapshot.connectionState) {
                                    ConnectionState.done =>
                                      snapshot.data == null
                                          ? placeholder
                                          : ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(8.0),
                                              child: Image(
                                                image: snapshot.data!,
                                                width: 48.0,
                                                height: 48.0,
                                                errorBuilder: (_, __, ___) =>
                                                    placeholder,
                                              ),
                                            ),
                                    _ => const SizedBox(
                                        width: 48,
                                        height: 48,
                                        child: Center(
                                          child: CircularProgressIndicator(),
                                        ),
                                      ),
                                  },
                                )
                              : placeholder,
                          const SizedBox(width: 8.0),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (_currentLyricText != null &&
                                    _currentLyricText!.isNotEmpty) ...[
                                  Text(
                                    _currentLyricText!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: scheme.onSecondaryContainer,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    nowPlaying != null
                                        ? '${nowPlaying.title} - ${nowPlaying.artist}'
                                        : "Enjoy music",
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: scheme.onSecondaryContainer
                                          .withValues(alpha: 0.6),
                                      fontSize: 12,
                                    ),
                                  ),
                                ] else ...[
                                  Text(
                                    nowPlaying != null
                                        ? nowPlaying.title
                                        : "Coriander Player",
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: scheme.onSecondaryContainer),
                                  ),
                                  Text(
                                    nowPlaying != null
                                        ? '${nowPlaying.artist}${nowPlaying.album.isNotEmpty ? ' - ${nowPlaying.album}' : ''}'
                                        : "Enjoy music",
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: scheme.onSecondaryContainer
                                          .withValues(alpha: 0.6),
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4.0),
                  IconButton(
                    tooltip: '播放列表',
                    icon: Icon(CupertinoIcons.music_note_list, fill: 1,
                        color: scheme.onSecondaryContainer),
                    onPressed: () => _showPlaylistBottomSheet(context),
                  ),
                  StreamBuilder(
                    stream: playbackService.playerStateStream,
                    initialData: playbackService.playerState,
                    builder: (context, snapshot) {
                      // 恢复播放加载期间显示 loading 并禁用
                      if (playbackService.isStartingFromRestored ||
                          playbackService.isBuffering) {
                        return IconButton.filled(
                          tooltip: "加载中",
                          onPressed: null,
                          icon: const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.0),
                          ),
                        );
                      }
                      late void Function() onPressed;
                      if (snapshot.data! == PlayerState.playing) {
                        onPressed = playbackService.pause;
                      } else if (snapshot.data! == PlayerState.completed) {
                        onPressed = playbackService.playAgain;
                      } else {
                        onPressed = playbackService.start;
                      }

                      return IconButton.filled(
                        tooltip:
                            snapshot.data! == PlayerState.playing ? "暂停" : "播放",
                        onPressed: onPressed,
                        icon: Icon(fill: 1, 
                          snapshot.data! == PlayerState.playing
                              ? CupertinoIcons.pause_fill
                              : CupertinoIcons.play_arrow_solid,
                        ),
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ), // Semantics
    );
  }
}

/// 播放列表底部弹窗：播放 / 暂停切换按钮
class _SheetPlayPauseButton extends StatelessWidget {
  const _SheetPlayPauseButton();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final playbackService = PlayService.instance.playbackService;

    return ListenableBuilder(
      listenable: playbackService,
      builder: (context, _) {
        if (playbackService.isStartingFromRestored ||
            playbackService.isBuffering) {
          return IconButton(
            tooltip: '加载中',
            onPressed: null,
            icon: const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.0),
            ),
          );
        }

        final state = playbackService.playerState;
        final bool playing = state == PlayerState.playing;
        final VoidCallback onPressed = playing
            ? playbackService.pause
            : state == PlayerState.completed
                ? playbackService.playAgain
                : playbackService.start;

        return IconButton(
          tooltip: playing ? '暂停' : '播放',
          onPressed: onPressed,
          icon: Icon(
            fill: 1,
            playing
                ? CupertinoIcons.pause_fill
                : CupertinoIcons.play_arrow_solid,
          ),
          color: scheme.onSecondaryContainer,
        );
      },
    );
  }
}

/// 播放列表底部弹窗：播放模式三态循环切换（顺序 → 单曲循环 → 随机 → 顺序）
class _SheetPlayModeButton extends StatelessWidget {
  const _SheetPlayModeButton();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final playbackService = PlayService.instance.playbackService;

    return ListenableBuilder(
      listenable:
          Listenable.merge([playbackService.playMode, playbackService.shuffle]),
      builder: (context, _) {
        final shuffle = playbackService.shuffle.value;
        final mode = playbackService.playMode.value;

        final IconData icon;
        final String tooltip;
        final bool active;
        if (shuffle) {
          icon = CupertinoIcons.shuffle_thick;
          tooltip = '随机播放';
          active = true;
        } else if (mode == PlayMode.singleLoop) {
          icon = CupertinoIcons.repeat_1;
          tooltip = '单曲循环';
          active = true;
        } else if (mode == PlayMode.loop) {
          icon = CupertinoIcons.repeat;
          tooltip = '列表循环';
          active = true;
        } else {
          icon = CupertinoIcons.play_arrow_solid;
          tooltip = '顺序播放';
          active = false;
        }

        return IconButton(
          tooltip: '播放模式；现在：$tooltip',
          color: active ? scheme.primary : scheme.onSecondaryContainer,
          onPressed: () {
            if (shuffle) {
              playbackService.useShuffle(false);
              playbackService.setPlayMode(PlayMode.forward);
            } else if (mode == PlayMode.forward) {
              playbackService.setPlayMode(PlayMode.singleLoop);
            } else if (mode == PlayMode.singleLoop) {
              playbackService.useShuffle(true);
            } else {
              playbackService.setPlayMode(PlayMode.singleLoop);
            }
          },
          icon: Icon(fill: 1, icon),
        );
      },
    );
  }
}
