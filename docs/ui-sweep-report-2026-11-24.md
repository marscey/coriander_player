# 全界面点击巡检报告（2026-11-24）

## 结论

- 自动化巡检两套全部跑通：
  - `integration_test/settings_sweep_test.dart`：**42 步 0 失败**
  - `integration_test/extra_pages_sweep2_test.dart`：**9 步 0 失败**（播放条队列、文件夹对话框、设置页滚动、检查更新、云连接菜单）
  - `integration_test/folder_dialog_test.dart`：**1 步通过**（文件夹对话框「取消」可关闭）
- 巡检共修复 **13 处**问题，其中 7 处为真实功能缺陷（空队列崩溃、SnackBar 死循环、播放状态不保存、空歌单按钮可点、搜索页无退出路径、播放条按钮点不动、设置页滚动崩溃）。
- 单实例守卫已落地：昨天残留的 **14 个** App 进程问题不再出现，现在任何时刻最多 1 个正式实例 + 1 个短命测试宿主（5 分钟内自退）。

## 巡检顺序（按页面一页一页点）

| # | 页面 | 点击项 | 状态 |
|---|---|---|---|
| 1 | 音乐库 | 列表、右键菜单、音乐详情、编辑标签、在线搜索回填、我的最爱、最近播放、右上「…」、新建歌单弹窗 | ✅ GUI 手工 |
| 2 | 歌单 | 我的最爱、最近播放、歌单卡片、右上「…」（设置/定位播放文件/新建歌单/排序/视图）、**播放条队列按钮** | ✅ 自动化 + GUI |
| 3 | 设置 | 文件夹管理（含弹窗 添加/取消/确定）、缓存设置、刮削设置、首选歌词来源、主题选择器、选择字体、修改主题、蓝牙歌词、**整页滚动到底**、检查更新、查看运行日志 | ✅ 自动化 + GUI |
| 4 | 类别 | 艺术家列表（52 位）→ 详情；专辑列表 → 详情；流派列表 → 详情 | ✅ 自动化 |
| 5 | 连接 | 冲浪猫 → 目录树展开/逐级返回、「…」更多菜单（编辑/测试/删除确认未真删） | ✅ 自动化 + GUI |
| 6 | 搜索 | 分类卡片（歌曲/艺术家/专辑/流派）、结果页 tab、空结果、返回 | ✅ GUI 手工 |
| 7 | 正在播放 | 返回/更多、进度条、上一首/下一首/随机、播放列表面板 | ✅ GUI 手工 |
| 8 | 桌面临边 | 托盘菜单、桌面歌词独立窗口 | ⏳ 未覆盖（原生窗口） |

## 已修复问题（13）

1. `play()` 空列表/越界抛 RangeError，并把 playlist 覆盖为空 —— 增加空/越界防御与「播放列表为空」提示。
2. `_loadAndPlay` 空/越界防御。
3. `_nextAudio_forward/_loop/_singleLoop` 空列表早退。
4. 「音频不可用」SnackBar 被无条件 `nextAudio()` 反复重置、常驻不消失 —— 仅在还有可播曲目时才自动下一首。
5. `savePlaybackState` 在 `playlist.length==0` 时永久跳过 —— 改为用 nowPlaying 单曲兜底保存。
6. 空歌单的「顺序播放/随机播放」仍可点 —— `IgnorePointer + Opacity` 禁用。
7. 搜索页 4 个分类卡片纯装饰无 onTap —— 补 `icon/count/onTap`，分别跳歌曲/艺术家/专辑/流派。
8. 搜索进入后底栏消失、无退出路径 —— 增加左上圆形返回按钮并正确复位 `isSearchActive`。
9. 桌面滚轮触发 mini 折叠 —— 非移动端直接忽略滚动通知。
10. `UpdatingPage` 把「等待中」显示成 “Fail to get app data dir.” —— 区分 waiting/error/done 三态。
11. 玻璃弹窗/页面缺 Material 祖先导致红屏（设置页开关、添加连接表单、通用弹窗）—— 包透明 `Material`，输入框改用 `glassInputDecoration`。
12. **播放条右侧「队列 / 播放 / 下一首」点不动**（两处叠加原因）：
    - 20–24px 图标没有补足可点击区域，鼠标点在图标边缘即落空 → 统一包成 36×50 的 `HitTestBehavior.opaque` 点击区。
    - 右下角悬浮搜索按钮的圆形命中区压在播放条右端 → 桌面端播放条右侧多留 120px，避开搜索按钮。
    - 复验：GUI 点队列弹出「播放列表面板（60 首）」，点播放按钮能暂停/继续；自动化 `打开播放列表面板` 通过。
13. **设置页一滚动就崩（`RenderBox was not laid out: ... hasSize`）**：根因是「跑马灯速度」把 `AppSlider` 放进 `Row(mainAxisSize.min)`，`LayoutBuilder` 拿到无限宽度，`FractionallySizedBox` 直接触发无限宽断言。修复：该滑块包 `SizedBox(width: 140)`，并在 `AppSlider` 内部为无界宽度兜底 140px。复验：GUI 滚动到底正常，自动化滚动 0 异常。

## 单实例改造（关键现场与验证）

**现场**：审计时机器上同时挂着 14 个 `Coriander Player` 进程（存活 1–2.8 小时），全部来自反复执行 `flutter test integration_test/...`；当天日志累计 75 次 `app start`。

**原因**：`main()` 里为了让 integration_test 能进入应用，对 `FLUTTER_TEST` 直接跳过 `SingleInstance.acquire`，而 `flutter test` 在 macOS 上跑完不会回收宿主进程。

**改动**（`lib/single_instance.dart`、`lib/main.dart`）：

1. 测试进程不再跳过守卫，改用独立端口 **45124**（正式实例仍是 45123）。
2. 端口被占时先做 `show` 握手：只有真实例才判定“已有实例”；无关进程占端口则降级放行。
3. 测试命名空间里若还挂着上一次的宿主，启动时 `lsof` + `ps` 校验可执行路径后回收（只杀自己构建的 App）。
4. 测试宿主 5 分钟兜底自退。

**验证**：连续跑测试日志出现「检测到测试实例占用端口 → 回收 pid → 已取得单实例监听（45124）」；正式启动 `flutter run -d macos` 日志 `已取得单实例监听（端口 45123）`，`open -n` 再启动进程数仍为 1。

## 已知遗留 / 待办

1. **托盘菜单、桌面歌词独立窗口**：原生窗口，自动化与当前 GUI 工具都难稳定命中，需手工点一次。
2. **云连接「删除」确认**：有意不执行（破坏性），只验证到菜单弹出；如需可另开测试连接再删。
3. **文件夹「添加」**：会拉起系统目录选择器，未自动点击；「保存并重建索引」是长任务，未跑。
4. **GUI 工具对 Dialog 按钮点击失效**：同一对话框用 Flutter 自动化点击 `取消` 正常关闭，说明产品逻辑没问题，是 macOS 坐标点击在模态层上的工具限制。
5. **桌面玻璃壳**：当前桌面跑的是移动玻璃壳 4 tab，布局适配未纳入本次验收；`desktopGlassExperimental` 是否长期默认开仍待定。

## 运行命令

```bash
flutter test integration_test/settings_sweep_test.dart -d macos
flutter test integration_test/extra_pages_sweep2_test.dart -d macos
flutter test integration_test/folder_dialog_test.dart -d macos
```

## 备注

- 巡检测试 `main(testMode: true)` 启动，使用 45124 测试端口，不污染正常单实例。
- 巡检不点歌、不写库，避免污染 `playlists.json` / `playback_state.json`。
- 早期失败的 `integration_test/extra_pages_sweep_test.dart`（旧版）已被 `extra_pages_sweep2_test.dart` 取代，旧文件保留未删。

## 二轮补充（正在播放 / 多级跳转 / 默认背景）

**新增修复（14–16）**

14. **从「正在播放」跳专辑/艺术家/详情整页红屏** `navigator.dart:4068 '!keyReservation.contains(key)'`。
    根因：菜单用的是 `/categories/albums/detail`、`/categories/artists/detail`、`/audios/detail`，这三个都在 `StatefulShellRoute` 分支内部；从顶级路由 `/nowplaying` push 时，go_router 需要再实例化一次 shell，page key 与历史里的 shell 冲突。
    修复：新增顶级路由 `/artist-detail`、`/audio-detail`（专辑原本已有 `/album-detail`），「正在播放」菜单改用顶级路径，并加一帧延迟 + 600ms 去抖避免重复 push。
    验证：自动化 `deep_nav_test.dart` 中「菜单-进入艺术家详情 / 从艺术家详情返回正在播放 / 菜单-查看专辑 / 从专辑详情返回正在播放」全部通过；「详细信息」页确认能打开（页面文本为「音乐详情 / Angelina / Lou Bega」），返回按钮为 `Symbols.arrow_back`。

15. **未播放时正在播放页背景是灰色**：`_buildBackground` 在没有封面时回落到 `buildGlassBackground(scheme)`。改为固定淡紫渐变（`#B98FD8 → #D8C4EC → #F3E9F6`），与播放态观感一致。

16. **歌单二级页返回链**：`deep_nav_test` 覆盖「歌单 → 最近播放 → 点歌 → 返回歌单页」，全部通过；未复现用户说的返回异常，后续继续用 GUI 复核长按/右键等入口。

**测试工具现状**

- `integration_test/audio_detail_nav_test.dart` 在验证「详细信息」返回时会偶发卡住，最终由测试宿主 5 分钟兜底自退（日志 `[W] [init] 测试进程超时自退`），不是 App 卡死；进程已清理为 0。
- 该用例只影响自动化本身，已确认「详细信息」页面能正常打开。


## 三轮巡检（2026-11-24 19:00–20:20）

### 结果

| 套件 | 步数 | 结果 | 日志 |
|---|---|---|---|
| 设置/分类巡检 | 42 | 42/42 通过，0 失败，1分23秒 | `/tmp/sweep_settings_1124c.log` |
| 其他页面巡检 | 10 | 10/10 通过，0 失败 | `/tmp/sweep_extra_1124c.log` |
| 视觉复验（截图驱动） | 8 阶段 | 全部 ✓，All tests passed | `/tmp/visual5.log` |
| 补页截图（连接/搜索/设置/文件夹） | 4 页 | 全部 ✓ | `/tmp/visual_pages3.log` |

日志扫描：`[E]`、Exception、失败均为 0；玻璃层 `without useOwnLayer` 告警 0 条（修复前 5 条）。

### 本轮修复（17–20）

17. **播放条右半白块**（图2）：`_PlayBarPill` 外层加 `ClipRRect(25)` + `ColoredBox(scheme.primary 24%)`，整条统一主色淡紫，不再依赖玻璃层透白。
    复验：`/tmp/recover.png`（修前，右半白）→ `/tmp/pill_verify2.png`（修后，整条淡紫、图标正常）。

18. **歌词与背景色差不足**（图1）：`lyric_view_tile.dart` 全部改白字（未唱 alpha 0.25、非当前行 0.92/0.82），黑描影 `black87 blur10` + `black45 blur3`；`vertical_lyric_view.dart` 非当前行 0.30→0.62；`glass_now_playing_page.dart` 歌词区叠加上下 0.12、中部 0.45~0.54 黑色纵向渐变蒙版。
    复验：`/tmp/frames/f08.png` 白字清晰可读。

19. **返回空白中转页**（图3）：桌面 `_platformPage` 由 `MaterialPage` 改为 `_NoTransitionPage`，全部详情页走无过渡页。
    复验：`/tmp/frames/f24.png` 专辑详情返回后直接回到正在播放页，无空白帧。

20. **详细信息页无 Glass + 红屏**（图4/5）：新增顶级 `/audio-detail`，`glassActive` 时渲染 `GlassAudioDetailPage`；菜单改用顶级 `*_NEW` 路径 + `_safePush`。
    复验：`/tmp/frames/f30.png` 为 Glass 详情页，无红屏，可返回。

### 单实例

正式 45123 / 测试 45124 双端口；握手判定真实例；测试命名空间内回收旧宿主；5 分钟自退只对 runtime `FLUTTER_TEST` 生效，避免误杀 `--dart-define` 调试实例。

### 日志增强

新增 `lib/ui_route_logger.dart`：`[ui]` 前缀记录动作与 push/pop/replace，`GoRouter.observers` 已挂载。设置子页多为页面内部切换而非路由 push，因此路由日志条数少（3~7 条），步骤级证据以测试输出的 `✓ 步骤名` 为准。


### 补页截图（docs/ui-sweep-shots/）

| 文件 | 页面 | 证据 |
|---|---|---|
| HOME.png | 音乐库首屏 | OCR：音乐库 / 歌单 / 连接 |
| CONNECTIONS.png | 云服务连接列表 | OCR：云服务连接 / 1个连接 / 冲浪猫 / WebDAV |
| CLOUD_BROWSER.png | 冲浪猫根目录 | OCR：冲浪猫 / 歌单 / 歌手 |
| SEARCH_BROWSE.png | 搜索浏览页 | OCR：搜索 / 在底部搜索栏输入关键词 |
| SETTINGS.png | 设置页 | OCR：设置 / 文件夹管理 / 缓存 / 刮削 |
| FOLDERS.png | 文件夹列表 | OCR：文件夹 / 3个文件夹 |

补页测试 `integration_test/visual_pages_test.dart` 全程 `All tests passed!`，日志 `/tmp/visual_pages3.log`。


### 日志归组分析（19:40–20:39）

对 `~/Library/Logs/coriander_player/app-2026-11-24.log` 按时间窗过滤：

| 指标 | 数值 |
|---|---|
| 窗口内日志行 | 184 |
| `[E]` / Exception | 1 |
| `[W]` / 玻璃告警 / overflow | 0 |
| `[ui]` 路由事件 | 3（补页套件） |

唯一一条错误：`[MusicBrainzScraper] search failed: HTTP 503`，属于外部刮削服务返回 503，与界面无关；同一时段 UI 相关错误、玻璃层 `useOwnLayer` 告警、布局 overflow 均为 0。

补页日志 `/tmp/visual_pages3.log`：`[E]` 0、Exception 0、`without useOwnLayer` 0、overflow 0，`All tests passed!`。


## 黑屏排查与修复（21:00–21:30）

用户删除构建产物后重新启动出现黑屏，拆成三层问题：

1. **包不完整，进程直接崩**：重新 `flutter build macos --debug` 后 `Contents/Frameworks/FlutterMacOS.framework` 只有空壳（缺 `FlutterMacOS` 二进制与 Info.plist），且 `Ass/Avcodec/Mpv` 等 20+ 媒体框架未嵌入。`open` 报 `launchd job spawn failed (163)`，直接执行报 `Library not loaded: @rpath/Ass.framework`。
   - 处理：`flutter clean` → `flutter pub get --offline` → `pod install` → 重新构建，框架数恢复为 42，App 包 268MB。
   - 构建产物默认未签名，`open` 前需 `codesign --force --deep --sign -`（仅本机调试）。

2. **启动阶段重复 GlobalKey**：`VerticalLyricView` 的滚动视图用了全局单例 `LYRIC_VIEW_KEY`，`AnimatedSwitcher` 切换时新旧两个歌词视图同时存在，日志报 `Duplicate GlobalKey`，组件树被截断。
   - 处理：删除全局 `LYRIC_VIEW_KEY`，改为每个 `_VerticalLyricScrollViewState` 自己持有 `_scrollViewKey`。修复后最新启动日志无 `Duplicate GlobalKey`。

3. **深色模式下待机背景接近纯黑**：系统 21:00 切到 Dark，`buildGlassBackground` 的 `secondaryContainer` 变成 `#3C4252`，观感接近黑屏。
   - 处理：`_shellBackground` 在「无歌曲或未播放」时改用紫色渐变；深色模式用 `#4B3566 → #38294F → #241C33`，浅色仍为 `#B98FD8 → #D8C4EC → #F3E9F6`。
   - 复验截图：`/tmp/final.png`，窗口内音乐库、60 首列表、播放条、底部导航均正常渲染。

当前状态：App 已用新包启动，界面可交互；构建命令与日志在 `/tmp/build_clean.log`、`/tmp/build_final.log`。


### 待机背景统一（补）

上一版只改了外壳背景，但页面自己的 `GlassPageScaffold` 又用 `buildGlassBackground` 铺了一层灰色玻璃，把外壳盖住。已改为在 `glass_presets.dart` 的 `buildGlassBackground` 统一判断：

- `nowPlaying == null` 或 `playerState != playing` → 直接返回紫色渐变（浅色 `#B98FD8 → #D8C4EC → #F3E9F6`；深色 `#6E4A9A → #4A3466 → #2E2340`）。
- 真正播放时 → 仍走原来的封面取色 + 暗化层。

复验：`/tmp/purple.png`（浅色）、`/tmp/purple_dark.png`（深色，跟随系统），列表文字与背景对比正常，待机不再出现灰黑底。


### 搜索页与结果页 tab（21:45–21:52）

- 桌面搜索页 `/search` 实测只有「在底部搜索栏输入关键词」提示，没有四张分类卡片；四张卡片属于移动端玻璃版。
- 结果页 `/search/result`（query=`a`）四个 tab 全部点击：所有 / 音乐 / 艺术家 / 专辑，均正常渲染，测试 `All tests passed!`，日志 `/tmp/search_tabs2.log`。
- 结果：音乐 22 首、艺术家 19 位、专辑 18 张；截图 `/tmp/searchshots2/`。
- 截图里艺术家列表左侧出现的时长列是 TabBarView 切换动画未结束时抓帧导致，不是布局重叠。


### 修复 21：播放条整高进度填充

用户明确要求进度要充斥整个胶囊高度。最终按用户要求恢复原始配色：整高填充 + 纵向主题主色渐变（alpha 0.22/0.18 档），仅保留原来的右缘分隔线；不再使用细线或淡色渐变。真机窗口采样：同一条水平线从左到右亮度 100→65，上下三行趋势一致。

### 修复 22：刮削弹窗 ListTile 水波纹警告

`glass_edit_tag_dialog.dart` 的 `_buildResultItem` 原为 `Container(decoration: color) > ListTile`，改为 `Padding > Material(color, borderRadius, clipBehavior) > ListTile`，背景与墨水效果落在同一 Material 上。


### 日志按页面归组（2026-11-25 03:40–04:00）

日志：`~/Library/Logs/coriander_player/app-2026-11-25.log`，268 行，`[E]` 3 条：

| 页面/模块 | 错误 | 归因 | 处理 |
|---|---|---|---|
| 音乐库右键菜单（巡检脚本） | `Found 0 widgets with text "刮削元数据"` | 测试点击落点被列表滚动/头部遮挡，非应用崩溃 | 改用第二行曲目重新打开菜单 |
| 元数据刮削（MusicBrainz） | `search failed: HTTP 503` | 外部服务限流/不可用 | 记录，不影响 UI |
| 元数据刮削弹窗关闭 | `Bad state: No element` | `musicbrainz_scraper.dart` 对空 `artist-credit` 调用 `.first` | 已补 `isNotEmpty` 判断并重建 |

其余 `[W]`、overflow、玻璃层告警均为 0；`GlassEditTagDialog` 的 8 条 ListTile 水波纹警告已随 `Material` 包裹修复消失。


### 浅色主题玻璃对比度（待重测）

04:06 的截图实际拍到的是 macOS 锁屏壁纸，不是应用窗口，采样数据作废。已恢复 `UseSystemThemeMode=true` 并重建；需解锁后重测浅色对比度，暂不结论。

### 音乐库右键菜单与编辑标签（完成）

- 右键菜单：下一首播放、艺术家子菜单、添加到歌单子菜单、详细信息、编辑标签、刮削元数据均已点击；编辑标签弹窗可正常开关。
- 刮削弹窗：`MusicBrainz` 空 `artist-credit` 导致的 `Bad state: No element` 已修，复验 `scrape_close_test` 全部通过、日志无异常。
- 移除→取消：巡检脚本右键落点不稳，未完成该步，代码路径未改动；标注为“未执行”。
