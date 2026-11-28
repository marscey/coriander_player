# 巡检进展与日志摘要（2026-11-24 14:30）

## 当前进展（14:40 更新）

- 42 步设置/分类巡检：**42 步全部通过，0 失败**，耗时 1 分 23 秒，日志 `/tmp/sweep_settings_1124c.log`。
- 第二套页面巡检（播放列表、文件夹弹窗、设置滚动、检查更新、连接菜单）：**10 步全部通过，0 失败**，日志 `/tmp/sweep_extra_1124c.log`。
- 两套合计 **52 步通过，0 失败**。
- 说明：42 步那次是第 3 次尝试；前两次分别为窗口失焦中断（7 步）和 pub 拉取失败（0 步）。

## 三次设置巡检记录

| 运行 | 日志 | 结果 | 原因 |
|---|---|---|---|
| 1 | `/tmp/sweep_settings_1124.log` | 7/42 后卡住 | 测试窗口被覆盖/失焦，`pump` 不推进 |
| 2 | `/tmp/sweep_settings_1124b.log` | 0 步 | `pub.dev` DNS 失败，依赖未拉取 |
| 3 | `/tmp/sweep_settings_1124c.log` | **42/42 通过** | `--no-pub` 跳过拉取后正常 |

42 步覆盖：歌单页、歌单菜单、设置页入口、8 个设置子页（文件夹/缓存/刮削/歌词源/主题选择器/字体/修改主题/蓝牙歌词）的进入+内容+返回、设置页返回歌单、类别页、艺术家/专辑/流派列表与详情及返回、连接页、冲浪猫目录展开与返回。

## 已完成的独立视觉复验（`/tmp/visual5.log`）

| 阶段 | 结果 | 截图 |
|---|---|---|
| HOME | ✓ | `/tmp/frames/f02.png` |
| NOWPLAYING_PAUSED | ✓ | `/tmp/frames/f01.png` |
| NOWPLAYING_PLAYING（歌词） | ✓ | `/tmp/frames/f08.png` |
| MENU | ✓ | — |
| ALBUM | ✓ | `/tmp/frames/f18.png` |
| BACK_TRANSITION | ✓ | `/tmp/frames/f24.png` |
| MENU2 | ✓ | — |
| DETAIL（Glass 详情） | ✓ | `/tmp/frames/f30.png` |
| 汇总 | ✓ 视觉复验完成 | — |

## 现在能下的结论

- 自动化功能巡检已闭环：**52 步 0 失败**（42 + 10）。
- 已独立验证的 5 条用户反馈：背景淡紫、歌词可读、详情 Glass、返回无中转页、单实例；均有截图或进程数证据。
- `[ui]` 路由日志只记录了 3 条（设置）/ 7 条（附加页），因为大量设置子页是页面内部切换而非路由 push；步骤级证据目前以测试的 `✓ 步骤名` 为准。
- 尚未验证：搜索分类、文件夹“添加/重建索引”、托盘、桌面歌词、云连接真删除、播放条白块复验。

## 白块复验（19:41）

- 播放条改为整条主色淡紫底（`scheme.primary` 24% + 进度着色），不再依赖玻璃层透白。
- 实测截图 `/tmp/pill_verify2.png`：**整条淡紫，右侧白块消失**，队列/播放/下一首图标正常。
- 修复前对比：`/tmp/recover.png`（右侧明显白块）。

## 下一步

1. 进入截图阶段：按页面顺序补搜索、连接、文件夹、托盘、桌面歌词截图。
2. 分析两套日志中的异常/警告（目前 0 失败，但玻璃层有性能告警）。
3. 逐条修复未覆盖项暴露的问题，再复验并更新报告。


## 持续目标（不中途停）

在 macOS 上把 coriander_player 全界面逐页逐控件真点一遍，按阶段留截图和细日志，跑完统一分析再逐条修复复验；当前优先级：
1. 启动黑屏与待机背景（已完成）
2. 淡玻璃紫（已完成）
3. 搜索页/结果页四 tab（已完成）
4. 音乐库右键菜单与编辑标签（本阶段）
5. 日志按页面归组
6. 浅色主题玻璃对比度
7. 托盘菜单与桌面歌词窗口

## 2026-11-25 03:55

- 播放条进度恢复为整颗胶囊按高度填充，透明度梯度从 0.14 降到 0.05，避免硬分色；真机采样左→右亮度 100→65，整高一致。
- 刮削元数据弹窗 `ListTile` 外层 `Container` 改 `Material`，消除 8 条「背景色/水波纹不可见」警告。


## 2026-11-25 04:20

- 启动背景规则修正：本会话未播放前固定淡紫初始背景；一旦进入过播放态，就永久跟随主题色，暂停/停止不再回退到淡紫。
- `GlassAppShell._shellBackground` 统一复用 `buildGlassBackground`，避免两套逻辑分叉。
- 真机复验：暂停前后窗口均值均为 (156,145,159)，背景不再变化。

## 2026-11-25 背景收敛：启动即《17岁》主题色，暂停不回退

- 删除 `glassDynamicBackgroundActive` / `glassStartupBackgroundHold` 与 `entry.dart` 的 `Listener` 包装；`buildGlassBackground` 只保留 `playingBackground`，恒为 `scheme.primary α0.18 → scheme.secondaryContainer α0.55 → scheme.surface α0.9` 再加黑色纵向蒙版。启动、播放、暂停共用同一套 scheme，不再出现“暂停回固定淡紫”。
- `DefaultTheme` 固定为《17岁》封面算出的主色 `4285812870`（`#FF745086`）；`UseSystemTheme` 置为 `false`，否则 `AppSettings` 会跳过读取 `DefaultTheme`。
- 用 `ColorScheme.fromSeed(#745086)` 复算，浅色 primary `4285812870`、secondaryContainer `4293975284`；深色 primary `4293048308`、secondaryContainer `4283449941`，与封面取色一致，所以初始背景就是《17岁》的暗紫灰。
- 新增“固定当前主题”：`ThemeProvider.pinCurrentTheme()` 取当前 `currScheme.primary` 为 seed，写 `defaultTheme`、`useSystemTheme=false`、`dynamicTheme=false`；设置页“外观”分组新增 `PinCurrentThemeTile`。用户播放时遇到喜欢的主题色，点一下即可固定为下次启动色。
- `main.dart` 在 `show()` 后追加 `windowManager.center()`，避免上次窗口位置落到屏幕外。
- 已知未复验：构建并启动成功，但 macOS 处于锁屏/显示器休眠，`screencapture` 全黑、按窗口截图失败，启动色与暂停保持需解锁后目视确认。
