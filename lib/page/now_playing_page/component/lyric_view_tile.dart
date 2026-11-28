import 'dart:async';
import 'dart:math';

import 'package:coriander_player/lyric/lrc.dart';
import 'package:coriander_player/lyric/lyric.dart';
import 'package:coriander_player/page/now_playing_page/component/lyric_view_controls.dart';
import 'package:coriander_player/play_service/play_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:provider/provider.dart';

class LyricViewTile extends StatelessWidget {
  const LyricViewTile(
      {super.key, required this.line, required this.opacity, this.onTap});

  final LyricLine line;
  final double opacity;
  final void Function()? onTap;

  @override
  Widget build(BuildContext context) {
    final lyricViewController = context.watch<LyricViewController>();
    return Align(
      alignment: switch (lyricViewController.lyricTextAlign) {
        LyricTextAlign.left => Alignment.centerLeft,
        LyricTextAlign.center => Alignment.center,
        LyricTextAlign.right => Alignment.centerRight,
      },
      child: Opacity(
        opacity: opacity,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12.0),
          child: line is SyncLyricLine
              ? _SyncLineContent(
                  syncLine: line as SyncLyricLine,
                  isMainLine: opacity == 1.0,
                )
              : _LrcLineContent(
                  lrcLine: line as LrcLine,
                  isMainLine: opacity == 1.0,
                ),
        ),
      ),
    );
  }
}

class _SyncLineContent extends StatelessWidget {
  const _SyncLineContent({required this.syncLine, required this.isMainLine});

  final SyncLyricLine syncLine;
  final bool isMainLine;

  @override
  Widget build(BuildContext context) {
    if (syncLine.words.isEmpty) {
      if (syncLine.length > const Duration(seconds: 5) && isMainLine) {
        return LyricTransitionTile(syncLine: syncLine);
      } else {
        return const SizedBox.shrink();
      }
    }

    final scheme = Theme.of(context).colorScheme;
    final lyricViewController = context.watch<LyricViewController>();

    final lyricFontSize = lyricViewController.lyricFontSize;
    final translationFontSize = lyricViewController.translationFontSize;
    final alignment = lyricViewController.lyricTextAlign;

    if (!isMainLine) {
      if (syncLine.words.isEmpty) {
        return const SizedBox.shrink();
      }

      final List<Text> contents = [
        buildPrimaryText(
            syncLine.content, scheme, alignment, lyricFontSize, isMainLine),
      ];
      if (syncLine.translation != null) {
        contents.add(buildSecondaryText(
          syncLine.translation!,
          scheme,
          alignment,
          translationFontSize,
        ));
      }

      return Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: switch (alignment) {
            LyricTextAlign.left => CrossAxisAlignment.start,
            LyricTextAlign.center => CrossAxisAlignment.center,
            LyricTextAlign.right => CrossAxisAlignment.end,
          },
          children: contents,
        ),
      );
    }

    final List<Widget> contents = [
      StreamBuilder(
        stream: PlayService.instance.playbackService.positionMsStream,
        builder: (context, snapshot) {
          final posInMs = snapshot.data ?? 0;
          return RichText(
            textAlign: switch (alignment) {
              LyricTextAlign.left => TextAlign.left,
              LyricTextAlign.center => TextAlign.center,
              LyricTextAlign.right => TextAlign.right,
            },
            text: TextSpan(
              children: List.generate(
                syncLine.words.length,
                (i) {
                  final posFromWordStart = max(
                    posInMs - syncLine.words[i].start.inMilliseconds,
                    0,
                  );
                  final progress = min(
                    posFromWordStart / syncLine.words[i].length.inMilliseconds,
                    1.0,
                  );
                  return WidgetSpan(
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (bounds) {
                        // 逐字高亮不用主题色：动态主题下 primary 与背景接近，
                        // 改成白色着色，未唱部分靠透明度区分（见下方 0.25）。
                        return LinearGradient(
                          colors: [
                            Colors.white,
                            Colors.white,
                            Colors.white.withValues(alpha: 0.25),
                            Colors.white.withValues(alpha: 0.25),
                          ],
                          stops: [0, progress, progress, 1],
                        ).createShader(bounds);
                      },
                      child: Text(
                        syncLine.words[i].content,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: lyricFontSize,
                          fontWeight: FontWeight.bold,
                          shadows: const [
                            Shadow(
                                color: Colors.black87,
                                blurRadius: 10,
                                offset: Offset(0, 1)),
                            Shadow(color: Colors.black45, blurRadius: 3),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      )
    ];
    if (syncLine.translation != null) {
      contents.add(buildSecondaryText(
        syncLine.translation!,
        scheme,
        alignment,
        translationFontSize,
      ));
    }
    return Padding(
      padding: const EdgeInsets.all(12.0),
      child: Column(
        crossAxisAlignment: switch (alignment) {
          LyricTextAlign.left => CrossAxisAlignment.start,
          LyricTextAlign.center => CrossAxisAlignment.center,
          LyricTextAlign.right => CrossAxisAlignment.end,
        },
        children: contents,
      ),
    );
  }

  Text buildPrimaryText(
    String text,
    ColorScheme scheme,
    LyricTextAlign align,
    double fontSize,
    bool isMainLine,
  ) {
    return Text(
      text,
      textAlign: switch (align) {
        LyricTextAlign.left => TextAlign.left,
        LyricTextAlign.center => TextAlign.center,
        LyricTextAlign.right => TextAlign.right,
      },
      style: TextStyle(
        // 动态主题下 primary 与背景色接近，改用高对比白色 + 描影
        color: isMainLine ? Colors.white : Colors.white.withValues(alpha: 0.92),
        fontSize: fontSize,
        fontWeight: FontWeight.bold,
        shadows: const [
          Shadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 1)),
          Shadow(color: Colors.black45, blurRadius: 3),
        ],
      ),
    );
  }

  Text buildSecondaryText(
    String text,
    ColorScheme scheme,
    LyricTextAlign align,
    double fontSize,
  ) {
    return Text(
      text,
      textAlign: switch (align) {
        LyricTextAlign.left => TextAlign.left,
        LyricTextAlign.center => TextAlign.center,
        LyricTextAlign.right => TextAlign.right,
      },
      style: TextStyle(
        color: Colors.white.withValues(alpha: 0.82),
        fontSize: fontSize,
        shadows: const [
          Shadow(color: Colors.black87, blurRadius: 8, offset: Offset(0, 1)),
        ],
      ),
    );
  }
}

class _LrcLineContent extends StatelessWidget {
  const _LrcLineContent({required this.lrcLine, required this.isMainLine});

  final LrcLine lrcLine;
  final bool isMainLine;

  @override
  Widget build(BuildContext context) {
    if (lrcLine.isBlank) {
      if (lrcLine.length > const Duration(seconds: 5) && isMainLine) {
        return LyricTransitionTile(lrcLine: lrcLine);
      } else {
        return const SizedBox.shrink();
      }
    }

    final scheme = Theme.of(context).colorScheme;
    final lyricViewController = context.watch<LyricViewController>();

    final lyricFontSize = lyricViewController.lyricFontSize;
    final translationFontSize = lyricViewController.translationFontSize;
    final alignment = lyricViewController.lyricTextAlign;

    final splited = lrcLine.content.split("┃");
    final List<Text> contents = [
      buildPrimaryText(
          splited.first, scheme, alignment, lyricFontSize, isMainLine),
    ];
    for (var i = 1; i < splited.length; i++) {
      contents.add(buildSecondaryText(
        splited[i],
        scheme,
        alignment,
        translationFontSize,
      ));
    }

    return Padding(
      padding: const EdgeInsets.all(12.0),
      child: Column(
        crossAxisAlignment: switch (alignment) {
          LyricTextAlign.left => CrossAxisAlignment.start,
          LyricTextAlign.center => CrossAxisAlignment.center,
          LyricTextAlign.right => CrossAxisAlignment.end,
        },
        children: contents,
      ),
    );
  }

  Text buildPrimaryText(
    String text,
    ColorScheme scheme,
    LyricTextAlign align,
    double fontSize,
    bool isMainLine,
  ) {
    return Text(
      text,
      textAlign: switch (align) {
        LyricTextAlign.left => TextAlign.left,
        LyricTextAlign.center => TextAlign.center,
        LyricTextAlign.right => TextAlign.right,
      },
      style: TextStyle(
        // 与逐字歌词保持一致：白色 + 描影，保证在任何主题/封面背景上都可读
        color: isMainLine ? Colors.white : Colors.white.withValues(alpha: 0.92),
        fontSize: fontSize,
        fontWeight: FontWeight.bold,
        shadows: const [
          Shadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 1)),
          Shadow(color: Colors.black45, blurRadius: 3),
        ],
      ),
    );
  }

  Text buildSecondaryText(
    String text,
    ColorScheme scheme,
    LyricTextAlign align,
    double fontSize,
  ) {
    return Text(
      text,
      textAlign: switch (align) {
        LyricTextAlign.left => TextAlign.left,
        LyricTextAlign.center => TextAlign.center,
        LyricTextAlign.right => TextAlign.right,
      },
      style: TextStyle(
        color: Colors.white.withValues(alpha: 0.82),
        fontSize: fontSize,
        shadows: const [
          Shadow(color: Colors.black87, blurRadius: 8, offset: Offset(0, 1)),
        ],
      ),
    );
  }
}

/// 歌词间奏表示
/// lrcLine 和 syncLine 必须有且只有一个不为空
class LyricTransitionTile extends StatefulWidget {
  final LrcLine? lrcLine;
  final SyncLyricLine? syncLine;
  const LyricTransitionTile({super.key, this.lrcLine, this.syncLine});

  @override
  State<LyricTransitionTile> createState() => _LyricTransitionTileState();
}

class _LyricTransitionTileState extends State<LyricTransitionTile> {
  // 之前每次 build 都 new 一个 controller，又从不 dispose，
  // 结果每重建一次就多出一个永不停止的 Ticker 在 60fps 空转。
  LyricTransitionTileController? _controller;

  @override
  void initState() {
    super.initState();
    _controller =
        LyricTransitionTileController(widget.lrcLine, widget.syncLine);
  }

  @override
  void dispose() {
    _controller?.dispose();
    _controller = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SizedBox(
      height: 40.0,
      width: 80.0,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 18, 12, 6),
        // 独立成层：这三个圆点自己刷新，不必牵动整个歌词区/整页玻璃重绘
        child: RepaintBoundary(
          child: CustomPaint(
            painter: LyricTransitionPainter(scheme, _controller!),
          ),
        ),
      ),
    );
  }
}

class LyricTransitionPainter extends CustomPainter {
  final ColorScheme scheme;
  final LyricTransitionTileController controller;

  final Paint circlePaint1 = Paint();
  final Paint circlePaint2 = Paint();
  final Paint circlePaint3 = Paint();

  final double radius = 6;

  LyricTransitionPainter(this.scheme, this.controller)
      : super(repaint: controller);

  @override
  void paint(Canvas canvas, Size size) {
    circlePaint1.color = scheme.onSecondaryContainer.withOpacity(
      0.05 + min(controller.progress * 3, 1) * 0.95,
    );
    circlePaint2.color = scheme.onSecondaryContainer.withOpacity(
      0.05 + min(max(controller.progress - 1 / 3, 0) * 3, 1) * 0.95,
    );
    circlePaint3.color = scheme.onSecondaryContainer.withOpacity(
      0.05 + min(max(controller.progress - 2 / 3, 0) * 3, 1) * 0.95,
    );

    final rWithFactor = radius + controller.sizeFactor;
    final c1 = Offset(rWithFactor, 8);
    final c2 = Offset(4 * rWithFactor, 8);
    final c3 = Offset(7 * rWithFactor, 8);

    canvas.drawCircle(c1, rWithFactor, circlePaint1);
    canvas.drawCircle(c2, rWithFactor, circlePaint2);
    canvas.drawCircle(c3, rWithFactor, circlePaint3);
  }

  @override
  bool shouldRepaint(LyricTransitionPainter oldDelegate) => false;

  @override
  bool shouldRebuildSemantics(LyricTransitionPainter oldDelegate) => false;
}

class LyricTransitionTileController extends ChangeNotifier {
  final LrcLine? lrcLine;
  final SyncLyricLine? syncLine;

  final playbackService = PlayService.instance.playbackService;

  double progress = 0;
  late final StreamSubscription positionStreamSub;

  double sizeFactor = 0;
  late final Ticker factorTicker;
  bool _disposed = false;

  /// 「…」间奏点的呼吸动画持续时长。原来是无条件永远跑（60fps），
  /// 玻璃页面上等于整页不停重绘，是当前最主要的发热源之一，现改为定时结束。
  static const _pulseDuration = Duration(seconds: 12);

  LyricTransitionTileController([this.lrcLine, this.syncLine]) {
    positionStreamSub =
        playbackService.positionMsStream.listen(_updateProgress);
    factorTicker = Ticker((elapsed) {
      if (elapsed > _pulseDuration) {
        factorTicker.stop();
        return;
      }
      // 按时间算三角波（3s 升起 / 3s 落下），不再依赖「每帧 +1/180」
      final t = elapsed.inMilliseconds / 1000.0;
      final cycle = t % 6.0;
      sizeFactor = cycle < 3.0 ? cycle / 3.0 : (6.0 - cycle) / 3.0;
      notifyListeners();
    });
    factorTicker.start();
  }

  void _updateProgress(double positionMs) {
    late int startInMs;
    late int lengthInMs;
    if (lrcLine != null) {
      startInMs = lrcLine!.start.inMilliseconds;
      lengthInMs = lrcLine!.length.inMilliseconds;
    } else {
      startInMs = syncLine!.start.inMilliseconds;
      lengthInMs = syncLine!.length.inMilliseconds;
    }
    final sinceStart = positionMs - startInMs;
    progress = max(sinceStart, 0) / lengthInMs;
    notifyListeners();

    if (progress >= 1) {
      dispose();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    positionStreamSub.cancel();
    factorTicker.dispose();
    super.dispose();
  }
}
