import 'package:coriander_player/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

class AutoScrollText extends StatefulWidget {
  /// 当前正在跑马灯的文本数量（性能探针用）
  static int activeTickers = 0;
  final String text;
  final TextStyle style;
  final double scrollSpeed;
  final Duration pauseDuration;
  final double blankSpace;

  /// 是否允许跑马灯。列表里几十行文字全都跑起来会让整页每帧重绘（玻璃主题下
  /// 等于每秒 60 次重新光栅化整层玻璃，是发烫主因），所以列表默认只让当前
  /// 播放的那一行滚动，其余用省略号。
  final bool autoScroll;

  const AutoScrollText({
    super.key,
    required this.text,
    required this.style,
    this.scrollSpeed = 40.0,
    this.pauseDuration = const Duration(seconds: 2),
    this.blankSpace = 40.0,
    this.autoScroll = true,
  });

  @override
  State<AutoScrollText> createState() => _AutoScrollTextState();
}

class _AutoScrollTextState extends State<AutoScrollText>
    with TickerProviderStateMixin {
  Ticker? _ticker;
  bool _needsScroll = false;
  double _textWidth = 0;
  double _containerWidth = 0;
  double _scrollOffset = 0;
  Duration? _lastElapsed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkOverflow();
    });
  }

  @override
  void didUpdateWidget(AutoScrollText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.style != widget.style) {
      _stopTicker();
      _scrollOffset = 0;
      _lastElapsed = null;
      _needsScroll = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _checkOverflow();
      });
    }
  }

  void _checkOverflow() {
    if (!mounted) return;
    // 跑马灯全局关掉、或本行不允许滚动时，不要起 ticker：
    // 之前只在 build 里跳过绘制，ticker 照样 60fps 跑，等于白白耗电发热。
    if (!AppSettings.instance.marqueeEnabled || !widget.autoScroll) {
      _stopTicker();
      return;
    }

    final textPainter = TextPainter(
      text: TextSpan(text: widget.text, style: widget.style),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();

    _textWidth = textPainter.width;

    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return;

    _containerWidth = renderBox.size.width;

    final shouldScroll = widget.autoScroll && _textWidth > _containerWidth;

    if (shouldScroll && !_needsScroll) {
      setState(() {
        _needsScroll = true;
      });
      _startScrollLoop();
    } else if (!shouldScroll && _needsScroll) {
      _stopTicker();
      setState(() {
        _needsScroll = false;
        _scrollOffset = 0;
      });
    }
  }

  Future<void> _startScrollLoop() async {
    if (!mounted || !_needsScroll) return;

    await Future.delayed(widget.pauseDuration);
    if (!mounted || !_needsScroll) return;

    _stopTicker();
    _lastElapsed = null;
    _ticker = createTicker(_onTick)..start();
    AutoScrollText.activeTickers++;
  }

  void _onTick(Duration elapsed) {
    if (_lastElapsed == null) {
      _lastElapsed = elapsed;
      return;
    }

    final delta = elapsed - _lastElapsed!;
    _lastElapsed = elapsed;

    final deltaMs = delta.inMicroseconds / 1000.0;
    _scrollOffset += deltaMs * widget.scrollSpeed / 1000.0;

    final cycleWidth = _textWidth + widget.blankSpace;
    if (_scrollOffset > cycleWidth * 10000) {
      final cycles = (_scrollOffset / cycleWidth).floor();
      _scrollOffset -= cycles * cycleWidth;
    }

    if (mounted) setState(() {});
  }

  void _stopTicker() {
    if (_ticker != null && AutoScrollText.activeTickers > 0) {
      AutoScrollText.activeTickers--;
    }
    _ticker?.stop();
    _ticker?.dispose();
    _ticker = null;
  }

  @override
  void dispose() {
    _stopTicker();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 页面被盖住（TickerMode 关闭）时不要继续跑：否则看不见的列表页也在 60fps 重绘
    if (_ticker != null && !TickerMode.valuesOf(context).enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _stopTicker());
    }
    // 全局跑马灯开关 / 本行不允许滚动时，直接渲染普通 Text（性能更好）
    if (!AppSettings.instance.marqueeEnabled || !widget.autoScroll) {
      return Text(
        widget.text,
        style: widget.style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    if (!_needsScroll) {
      return Text(
        widget.text,
        style: widget.style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    final lineHeight =
        (widget.style.fontSize ?? 14) * (widget.style.height ?? 1.2);

    return LayoutBuilder(
      builder: (context, constraints) {
        final visibleWidth = constraints.maxWidth;

        return ClipRect(
          child: ShaderMask(
            shaderCallback: (Rect bounds) {
              return LinearGradient(
                colors: [
                  Colors.white.withValues(alpha: 0.0),
                  Colors.white,
                  Colors.white,
                  Colors.white.withValues(alpha: 0.0),
                ],
                stops: const [0.0, 0.06, 0.94, 1.0],
              ).createShader(bounds);
            },
            blendMode: BlendMode.dstIn,
            child: SizedBox(
              width: visibleWidth,
              height: lineHeight,
              child: OverflowBox(
                maxWidth: double.infinity,
                alignment: Alignment.centerLeft,
                child: Transform.translate(
                  offset: Offset(-_scrollOffset, 0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(width: 25.0),
                      Text(
                        widget.text,
                        style: widget.style,
                        maxLines: 1,
                        softWrap: false,
                      ),
                      SizedBox(width: widget.blankSpace),
                      Text(
                        widget.text,
                        style: widget.style,
                        maxLines: 1,
                        softWrap: false,
                      ),
                      SizedBox(width: widget.blankSpace),
                      Text(
                        widget.text,
                        style: widget.style,
                        maxLines: 1,
                        softWrap: false,
                      ),
                      const SizedBox(width: 25.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
