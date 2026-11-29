# 网盘索引同步（P0）— 目标、设计与验收

> 分支 `mobile-ui-merged` · 2026-11-29

## 1. 目标

让「搜索」不再实时访问网盘：连接 WebDAV 后，在**后台（独立 Isolate）**把整个网盘的目录结构同步成本地 SQLite 索引，搜索直接查索引，点结果即可播放 / 定位到网盘目录。

### 两个功能，明确分开

| | 扫描到音乐库（已有，不动） | 索引同步（本次新增） |
|---|---|---|
| 入口 | 文件浏览器 → 扫描到音乐库 | 连接页菜单「同步索引」/ 设置页「同步管理」/ 自动触发 |
| 做什么 | 每个文件发 2 次 Range 请求读标签 → 入音乐库 | 只爬目录名 / 大小 / mtime / etag，**不读标签、不下载** |
| 耗时 | 每文件几百 ms，1 万首要 1~2 小时 | 每目录 1 次 PROPFIND，千级目录约 10~40 秒 |
| 阻塞 | 用户主动、弹窗等待 | 纯后台，可暂停 / 取消，不占主线程 |
| 产物 | `cloud_audios.json` 里的 `Audio`（有标签） | `cloud_index.db` 里的 `entries`（无标签） |

搜索结果 = 音乐库命中（有标签） ∪ 索引命中（未入库的，标题来自文件名、副标题显示所在目录）。

## 2. 为什么必须客户端建索引

- WebDAV（RFC 4918）只有 `PROPFIND` / `GET`，没有服务端搜索；DASL/SEARCH（RFC 5323）只有 Nextcloud 等少数实现，Alist / 网关都不支持。
- `PROPFIND Depth: infinity` 是 MAY，很多网关直接 403 —— 引擎会先试一次（探测超时 8 秒），失败自动降级为 `Depth: 1` 目录级并发 DFS。探测结果记入 `connection_state.depth_infinity`：已知不支持的连接下次直接跳过探测（Alist 这类网关会"接受请求但算很久"，不跳过的话每次白等）。
- 主流播放器同理：网易爆米花「绑定后自动扫描并索引，递归深度 10 层」；Infuse 索引分「元数据 / 海报 / 读文件细节」三步，第三步最慢。

## 3. 架构

```
┌─ 主 Isolate ─────────────────────────────────────────────┐     ┌─ 爬取 Isolate ─────────────┐
│ CloudIndexSyncService (ChangeNotifier)                   │     │ crawlerEntry(SyncRequest)  │
│   sync()/pause()/resume()/cancel()                       │<───>│  1. 试 Depth: infinity      │
│   每 250ms 节流 notifyListeners                          │     │  2. 降级 Depth:1 × 4 并发   │
│   └─ SyncDirBatch ──► CloudIndexStore.applyDirectoryBatch│     │  3. 每目录发一批 SyncDirBatch│
│                        (单事务：删/插/改/刷 seen_run)     │     │  4. 进度节流 200ms          │
│        SyncFinished ──► sweep(seen_run < runId)          │     │  5. 监听 pause/resume/cancel│
│                        finishRun → sync_runs / state     │     └────────────────────────────┘
│   内存镜像 audioEntries ──► UnionSearchResult.search      │
└──────────────────────────────────────────────────────────┘
```

### SQLite 表（`<appData>/cloud_index.db`）

- `entries(connection_id, path, name, parent_path, is_dir, is_audio, size, mtime, etag, seen_run)` PK `(connection_id, path)`
- `sync_runs(id, connection_id, started_at, finished_at, status, dirs, files, audios, added, removed, changed, failed_dirs, error)` —— 每次同步一条，即「索引版本 / 快照」，每连接保留最近 10 条
- `connection_state(connection_id, last_success_at, last_attempt_at, dirs, files, audios)`

### 增量：mark-and-sweep

1. `beginRun` 分配 `runId`；
2. 每个目录的完整子项列表与库中 `parent_path = 该目录` 的行做 diff：不在新列表的删、新的插、指纹（is_dir/size/mtime/etag）变了的更新、没变的只刷 `seen_run`；
3. 成功结束后 `DELETE ... WHERE seen_run < runId`（列举失败的目录子树除外，状态记为 `partial`）；
4. 取消不清理，留给下一次。

### 触发时机

- 启动：上次成功同步 > 6 小时（或从未 / 索引为空）→ 自动；
- 新增连接 / 改了地址账号 → 清旧索引并立即同步；
- 手动：连接页菜单「同步索引」、设置页「立即同步 / 全部同步」；
- 删除连接 → 取消同步并清掉该连接的索引。

## 4. 验收清单

| # | 项目 | 结果 |
|---|---|---|
| 1 | 新增连接后自动开始后台同步；连接页顶部出现进度横幅（已扫描目录数 / 发现音频数 / 当前路径 / 进度条），可暂停、继续、取消 | ✅ 真机（iPhone，Alist 连接）：日志 `[CloudIndexSync] 同步结束: ok, dirs=1092, audios=13836, +14927 -0 ~0`，约 58 秒；横幅交互待用户目视确认 |
| 2 | 同步期间可自由切页、返回、播放；UI 无卡顿（爬取与 XML 解析在 Isolate，落库按批事务，notify 节流 250ms） | 待真机验证 |
| 3 | 搜索页输入关键词，命中索引里未入库的文件；结果可直接播放（Range 流）；详情页「在云服务中显示」可定位到网盘目录 | 待真机验证 |
| 4 | 设置 → 网盘 → 网盘索引 → 同步管理：每个连接显示上次同步时间 / 音频数 / 目录数，「立即同步」；最近 5 次同步记录（时间 / 状态 / 音频数 / 耗时 / +−~） | 待真机验证 |
| 5 | 第二次同步为增量：没变化的文件不重复插入，记录显示「无变化」；网盘删除的文件从索引移除 | 待真机验证 |
| 6 | `flutter analyze` 0 error / 0 warning（lib 新增文件 0 info） | ✅ |
| 7 | 爬虫探针 `dart run tool/cloud_index_probe.dart --fake`：Depth:infinity 403 自动降级、中文/`&` 路径归一化、无重复、parentPath 一致、音频计数 PASS | ✅ |
| 8 | 删除死代码 `cloud_scanner.dart`（整文件下载再建索引，0 引用） | ✅ |
| 9 | 不改动「扫描到音乐库」读标签流程 | ✅（仅 `WebDavFile` 增加 `etag` 字段、PROPFIND 请求体加 `getetag`） |

## 5. 已知边界 / 后续

- 真机踩坑记录：① debug 包从桌面启动必崩（`Cannot create a FlutterEngine instance in debug mode without Flutter tooling`），真机验证请用 `flutter build ios --profile`；② sqflite iOS 对返回结果行的 `PRAGMA`（如 `journal_mode=WAL`）用 `execute` 会抛 "not an error"，`onConfigure` 里不要执行 PRAGMA；③ profile 包 Dart `print` 不进控制台，验证靠 devicectl 拉 `Documents/logs`。
- 真后台（iOS BGProcessingTask / Android WorkManager）未做：App 被杀后同步中断，下次启动按「6 小时」规则续。
- 暂未做「仅 Wi-Fi」开关；索引同步流量很小（只有 PROPFIND 响应），一般无需限制。
- 索引里的音频默认没有时长 / 艺术家等标签（同步不读标签）；需要标签的仍走「扫描到音乐库」，或者依赖下面的**标签层**。
- **标签层（已实现）**：索引命中的歌被播放时，`PlaybackService` 在起播 800ms 后调用 `CloudAudioPlayer.ensureMetadataForPlayingAudio`，用一次 Range（头尾约 192KB）读标签 → 回填 nowPlaying/队列 → 入音乐库（`addCloudAudios`，艺术家/专辑页才有数据）→ 写回索引 `entries.title/artist/album/duration`（DB v3）。后续同步对指纹未变的文件只刷 `seen_run`，不会覆盖这几列；文件变了会 REPLACE（标签自然失效）。搜索结果优先用标签层，没有就只用文件名解析，专辑位留空（目录名不是专辑）；时长未知时列表不显示 `0:00:00`。
- 详情页 / 艺术家 / 专辑入口对未入库歌曲用临时 `Artist`/`Album` 承载当前这首，不再白屏或点击无反应。
- 拼音搜索、FTS5、第二层「后台渐进补标签」留给 P1/P2。
