import 'dart:convert';
import 'dart:io';
import 'package:coriander_player/src/rust/api/system_theme.dart';
import 'package:coriander_player/utils.dart';
import 'package:coriander_player/platform_helper.dart';
import 'package:coriander_player/play_service/engine/player_engine_type.dart';
import 'package:flutter/material.dart';
import 'package:github/github.dart';
import 'package:window_manager/window_manager.dart';

// 数据目录与日志目录的路径规则统一收敛到 app_storage.dart，
// 旧调用点仍从本文件导入 getAppDataDir / migrateAppData。
import 'package:coriander_player/app_storage.dart';
export 'package:coriander_player/app_storage.dart'
    show getAppDataDir, getLogsDir, migrateAppData;

class AppSettings extends ChangeNotifier {
  static final github = GitHub();
  static const String version = "1.9.1";

  /// 主题模式：亮 / 暗
  ThemeMode themeMode = getWindowsThemeMode();

  /// 启动时 / 封面主题色不适合当主题时的主题
  int defaultTheme = getWindowsTheme();

  /// 跟随歌曲封面的动态主题
  bool dynamicTheme = true;

  /// 上一次由封面生成的动态主题色（light / dark 各一份），
  /// 用于冷启动时先把主题恢复成上次那样，而不是退回默认色。
  int? dynamicThemeLightSeed;
  int? dynamicThemeDarkSeed;

  /// 跟随系统主题色
  bool useSystemTheme = true;

  /// 跟随系统主题模式
  bool useSystemThemeMode = true;

  List artistSeparator = ["/", "、"];

  /// 歌词来源：true，本地优先；false，在线优先
  bool localLyricFirst = true;
  Size windowSize = const Size(1280, 756);
  bool isWindowMaximized = false;

  String? fontFamily;
  String? fontPath;

  // 播放器引擎类型
  PlayerEngineType? playerEngineType;

  /// iOS 蓝牙歌词：将歌词绘制到封面图上，通过 AVRCP 传给蓝牙设备
  bool bluetoothLyric = true;

  /// 关闭主窗口时最小化到托盘（true）或退出程序（false）
  bool closeToTray = true;

  /// 是否已提示过"已最小化到托盘"
  bool hasShownTrayTip = false;

  /// 云音频缓存容量上限（MB），-1 表示无限制，默认 2048MB (2GB)
  int cloudCacheMaxSizeMB = 2048;

  /// 测试配置：自动配置云服务和导入音频（仅移动端 debug 模式）
  bool autoTestConfig = false;

  /// 跑马灯滚动速度（像素/毫秒），值越大滚动越快
  double marqueeSpeed = 40.0;

  /// 跑马灯开关（默认关闭，后续再优化性能后可改为默认开）
  bool marqueeEnabled = false;

  /// 迷你播放条是否显示当前歌词行。
  /// 默认关闭：手机端胶囊宽度有限，显示歌词意义不大，
  /// 而且歌词行每次切换都会让播放条和玻璃层重绘一次。
  bool playBarLyric = false;

  bool _showTrackIndex = !PlatformHelper.isMobile;

  bool get showTrackIndex => _showTrackIndex;

  set showTrackIndex(bool value) {
    if (_showTrackIndex == value) return;
    _showTrackIndex = value;
    notifyListeners();
  }

  late String artistSplitPattern = artistSeparator.join("|");

  static final AppSettings _instance = AppSettings._();

  static AppSettings get instance => _instance;

  static ThemeMode getWindowsThemeMode() {
    if (PlatformHelper.isMacOS) {
      // macOS平台使用平台助手提供的方法获取系统主题模式
      return PlatformHelper.getSystemThemeMode();
    }

    final systemTheme = SystemTheme.getSystemTheme();

    final isDarkMode = (((5 * systemTheme.fore.$3) +
            (2 * systemTheme.fore.$2) +
            systemTheme.fore.$4) >
        (8 * 128));
    return isDarkMode ? ThemeMode.dark : ThemeMode.light;
  }

  static int getWindowsTheme() {
    if (PlatformHelper.isMacOS) {
      // macOS平台使用平台助手提供的默认主题色
      return PlatformHelper.getDefaultSystemThemeColor();
    }

    final systemTheme = SystemTheme.getSystemTheme();
    return Color.fromARGB(
      systemTheme.accent.$1,
      systemTheme.accent.$2,
      systemTheme.accent.$3,
      systemTheme.accent.$4,
    ).value;
  }

  AppSettings._();

  static Future<void> _readFromJson_old(Map settingsMap) async {
    final ust = settingsMap["UseSystemTheme"];
    if (ust != null) {
      _instance.useSystemTheme = ust == 1 ? true : false;
    }

    final ustm = settingsMap["UseSystemThemeMode"];
    if (ustm != null) {
      _instance.useSystemThemeMode = ustm == 1 ? true : false;
    }

    if (!_instance.useSystemTheme) {
      _instance.defaultTheme = settingsMap["DefaultTheme"];
    }
    if (!_instance.useSystemThemeMode) {
      _instance.themeMode =
          settingsMap["ThemeMode"] == 0 ? ThemeMode.light : ThemeMode.dark;
    }

    _instance.dynamicTheme = settingsMap["DynamicTheme"] == 1 ? true : false;
    _instance.artistSeparator = settingsMap["ArtistSeparator"];
    _instance.artistSplitPattern = _instance.artistSeparator.join("|");

    final llf = settingsMap["LocalLyricFirst"];
    if (llf != null) {
      _instance.localLyricFirst = llf == 1 ? true : false;
    }

    final sizeStr = settingsMap["WindowSize"];
    if (sizeStr != null) {
      final sizeStrs = (sizeStr as String).split(",");
      _instance.windowSize = Size(double.tryParse(sizeStrs[0]) ?? 1280,
          double.tryParse(sizeStrs[1]) ?? 756);
    }

    final isMaximized = settingsMap["IsWindowMaximized"];
    if (isMaximized != null) {
      _instance.isWindowMaximized = isMaximized == 1;
    }
  }

  static Future<void> readFromJson() async {
    try {
      final supportPath = (await getAppDataDir()).path;
      final settingsPath =
          PlatformHelper.joinPaths([supportPath, "settings.json"]);

      final settingsStr = File(settingsPath).readAsStringSync();
      Map settingsMap = json.decode(settingsStr);

      if (settingsMap["Version"] == null) {
        return _readFromJson_old(settingsMap);
      }

      final ust = settingsMap["UseSystemTheme"];
      if (ust != null) {
        _instance.useSystemTheme = ust;
      }

      final ustm = settingsMap["UseSystemThemeMode"];
      if (ustm != null) {
        _instance.useSystemThemeMode = ustm;
      }

      if (!_instance.useSystemTheme) {
        _instance.defaultTheme = settingsMap["DefaultTheme"];
      }
      if (!_instance.useSystemThemeMode) {
        _instance.themeMode = (settingsMap["ThemeMode"] ?? false)
            ? ThemeMode.dark
            : ThemeMode.light;
      }

      final dt = settingsMap["DynamicTheme"];
      if (dt != null) {
        _instance.dynamicTheme = dt;
      }

      _instance.dynamicThemeLightSeed = settingsMap["DynamicThemeLight"];
      _instance.dynamicThemeDarkSeed = settingsMap["DynamicThemeDark"];

      final as = settingsMap["ArtistSeparator"];
      if (as != null) {
        _instance.artistSeparator = as;
        _instance.artistSplitPattern = _instance.artistSeparator.join("|");
      }

      final llf = settingsMap["LocalLyricFirst"];
      if (llf != null) {
        _instance.localLyricFirst = llf;
      }

      final sizeStr = settingsMap["WindowSize"];
      if (sizeStr != null) {
        final sizeStrs = (sizeStr as String).split(",");
        _instance.windowSize = Size(double.tryParse(sizeStrs[0]) ?? 1280,
            double.tryParse(sizeStrs[1]) ?? 756);
      }

      final isMaximized = settingsMap["IsWindowMaximized"];
      if (isMaximized != null) {
        _instance.isWindowMaximized = isMaximized;
      }

      final ff = settingsMap["FontFamily"];
      final fp = settingsMap["FontPath"];
      if (ff != null) {
        _instance.fontFamily = ff;
        _instance.fontPath = fp;
      }

      // 读取播放器引擎类型配置
      final pet = settingsMap["PlayerEngineType"];
      if (pet != null) {
        try {
          _instance.playerEngineType = PlayerEngineType.values.byName(pet);
        } catch (e) {
          // 如果配置的值无效，保持默认值
        }
      }

      // 读取蓝牙歌词配置
      final bl = settingsMap["BluetoothLyric"];
      if (bl != null) {
        _instance.bluetoothLyric = bl;
      }

      // 读取关闭行为配置
      final ctt = settingsMap["CloseToTray"];
      if (ctt != null) {
        _instance.closeToTray = ctt;
      }

      final hst = settingsMap["HasShownTrayTip"];
      if (hst != null) {
        _instance.hasShownTrayTip = hst;
      }

      final ccms = settingsMap["CloudCacheMaxSizeMB"];
      if (ccms != null) {
        _instance.cloudCacheMaxSizeMB = ccms;
      }

      final sti = settingsMap["ShowTrackIndex"];
      if (sti != null) {
        _instance._showTrackIndex = sti;
      }

      final atc = settingsMap["AutoTestConfig"];
      if (atc != null) {
        _instance.autoTestConfig = atc;
      }

      final ms = settingsMap["MarqueeSpeed"];
      if (ms != null) {
        _instance.marqueeSpeed = (ms as num).toDouble();
      }

      final me = settingsMap["MarqueeEnabled"];
      if (me != null) {
        _instance.marqueeEnabled = me;

        final pbl = settingsMap["PlayBarLyric"];
        if (pbl != null) {
          _instance.playBarLyric = pbl == true || pbl == 1;
        }
      }
    } catch (err, trace) {
      LOGGER.e(err, stackTrace: trace);
    }
  }

  Future<void> saveSettings() async {
    try {
      bool isMaximized = false;
      bool isFullScreen = false;
      Size currentSize = windowSize;

      if (PlatformHelper.isDesktop) {
        isMaximized = await windowManager.isMaximized();
        isFullScreen = await windowManager.isFullScreen();
        if (!isMaximized && !isFullScreen) {
          currentSize = await windowManager.getSize();
        }
      }

      final settingsMap = {
        "Version": version,
        "ThemeMode": themeMode == ThemeMode.dark,
        "DynamicTheme": dynamicTheme,
        "UseSystemTheme": useSystemTheme,
        "UseSystemThemeMode": useSystemThemeMode,
        "DefaultTheme": defaultTheme,
        "DynamicThemeLight": dynamicThemeLightSeed,
        "DynamicThemeDark": dynamicThemeDarkSeed,
        "ArtistSeparator": artistSeparator,
        "LocalLyricFirst": localLyricFirst,
        "IsWindowMaximized": isMaximized,
        "FontFamily": fontFamily,
        "FontPath": fontPath,
        "PlayerEngineType": playerEngineType?.name,
        "BluetoothLyric": bluetoothLyric,
        "CloseToTray": closeToTray,
        "HasShownTrayTip": hasShownTrayTip,
        "CloudCacheMaxSizeMB": cloudCacheMaxSizeMB,
        "ShowTrackIndex": showTrackIndex,
        "AutoTestConfig": autoTestConfig,
        "MarqueeSpeed": marqueeSpeed,
        "MarqueeEnabled": marqueeEnabled,
        "PlayBarLyric": playBarLyric,
      };

      // 只有桌面端保存窗口尺寸
      if (PlatformHelper.isDesktop) {
        settingsMap["WindowSize"] =
            "${currentSize.width.toStringAsFixed(1)},${currentSize.height.toStringAsFixed(1)}";
      }

      final settingsStr = json.encode(settingsMap);
      final supportPath = (await getAppDataDir()).path;
      final settingsPath =
          PlatformHelper.joinPaths([supportPath, "settings.json"]);
      final output = await File(settingsPath).create(recursive: true);
      output.writeAsStringSync(settingsStr);
    } catch (err, trace) {
      LOGGER.e(err, stackTrace: trace);
    }
  }
}
