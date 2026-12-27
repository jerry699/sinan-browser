# 0.3.13 周末轮计划（2026-12-25 定稿，12-26 执行）

> 总原则（用户定纲）：**本地化延用上游**（功能和菜单直接用上游中文译文，我们只维护自己新增的键和司南标注的部分）；
> **合并以我们为主，但逐冲突判据**——遇到冲突先判"是否影响核心功能"，影响则看我们的核心改动再定，不影响则取上游。
> **目标不是做 CRA 中文版**：司南的差异点必须在合并后活着（见 Phase 1 的"司南身份清单"）。

## 侦查结论（2026-12-25，全部已验证）

- 上游 c86e509add→main 共 **2,002 提交 / 4,280 文件**（12-17→12-25，体量是上次 1115 提交的 2 倍）。最大主题 = 本地化冲刺 #240：
  上游新上线 `resources/l10n/` 多语言目录树（含简中 222 条）+ 语言选择器 #2539；引擎补丁 -14→-26 连跳；上游仓库改名 crabrowser/cra。
  **全屏相关文件上游零活动**（#1318/#1394 都修在我们合并基点之前）——全屏修复有自由场。
- 菜单慢元凶（实锤）：`AppDelegate.swift:2283-2286`——"设为默认浏览器"行的校验每次打开司南菜单都在主线程同步查
  LaunchServices（`NSWorkspace.urlForApplication`）。12-04 的修复只移走 Dock/登录项两类查询，这一类被刻意留下
  （`app-menu-cheap-validation.scenario` 钉着 browser 计数递增）。次要：设置同步 `look(at:)` 整个在主线程（30s 轮询 +
  变更后 3s：协调读等 filecoordinationd + 2MB JSON 哈希 + 可能 writeBundle）；上游对该文件有 7 提交（含启动延迟/5 分钟轮询）。
- 四张截图（12-25 22:3x）定位：①SystemPages.swift:87 Dock 副标题裸字面量（zh 键已存在未查表）+104/105/110 同族；
  ②AppIconPicker/ AppIconManager.swift:97-106 现成图标=上游 8 包（Candy…Early Birds，Cra "C" 重绘）+"original"=上游原标
  （AppIconPicker.swift:207 shippedIcons）——fork 印章只是默认瓦片的贴图覆盖；③AgentsPane.swift:27/32-33/30/46/149/185 +
  AgentProfilesLine.swift:27-31 整段裸字面量无 zh 键；④扩展页警告 "Cra"=引擎字符串资源：engine/chromium/rebrand_strings.py
  把 Chromium 机械改名 Cra 且波及全部 .xtb 翻译——修它要改规则+重审译文+重构建引擎（我们编不了，见 Phase 2C 默认接受）。
- 全树清扫：~60 处未包裹 UI 字面量（40 文件）；475 条 CraCore 句子无中文（46 含 Cra，清单 build/upstream-2026-12-19/core-l10n-now.txt）；
  "改键陷阱"已咬人（源串改成含司南 → 旧英文键失联：退出对话框 "Quit, and don't ask again"/"Keep browsing" 两按钮英文裸奔）；
  zh-Hans 表本身干净（2135 键译文零 Cra）。工具齐全：l10n-wrap/l10n-merge/l10n-loss/settings-index + 12-19 的 tw/lost-lines/
  patch-core-l10n + 12-11 的 hr/l10n-keys-lost/core-l10n-triage2。
- 全屏：`showInFullScreen`（WindowDelegate.swift:879）/`enterFullScreenBeforeShowing`(:825) 前置 toggle 在 macOS 15.6 上
  仍两步演出（12-24 60ms 几何探针实录：①窗口化现身 alpha 被抢回 ②整屏不透明过渡窗 0.8s ③最终布局现身）。主窗口是普通
  窗口（无 fullScreenAuxiliary——12-09 的 setStyleMask NSException 是 auxiliary 专有）；直接调自己的委托方法仓内已有
  先例（failFullScreenEntryForTests 路径）。上游 `MainWindowController+WindowDelegate.swift` 零提交。

## Phase 0 — 合并前准备

1. 推 `21565942e`（测试版修复）到 fork/main。
2. fetch origin（上游已改名 crabrowser/cra；注意上次 FETCH_HEAD 来自个人 fork——先核对远端）。
3. 快照合并工具到安全位置；备份现装 build/司南.app。
4. 引擎：取 -26 预编译（fetch-asset-parallel 多段下载），写 .cra-source。

## Phase 1 — 上游合并（以我们为主 + 逐冲突判据）

**冲突判据**：每个冲突先问"是否触及司南身份清单"；触及 → 对照我们的改动三方合成（保行为、尽量取上游实现形状）；
不触及 → 取上游。每个决定记入 docs/merges/2026-12-25.md。

**司南身份清单（合并后逐条验收）**：
1. 整理记忆系统：12216bc94 全部（displayTitle 六处、localPrompt、droppingCatchAll）+ 护栏；与上游 #2167（从标签自身
   命名组名+Tidy 命名语言，4 提交，TidyTabsService/TidyTabs 都动）三方并存；tidy-eval 对基线不退步；pure-check 115 全绿。
2. 命令栏快车道（typed 行第一/无幽灵字/回车即所输）——场景 command-bar-address-site-search 等钉住。
3. SystemIntegration 菜单校验缓存（本轮 A 还要改）。
4. W5 收藏整理入口（fork 设计）、ChinaFeatures autoTick、数据目录 司南+迁移、隐私闸（无遥测）、品牌（Info.plist/图标/菜单栏）。
5. pure-check + 源码护栏全绿。

**本轮专属热点**：
- **本地化（延用上游）**：取上游 l10n 树与 L10n 基建（含语言选择器）；只移植 **fork 新增键**（整理记忆 UI、MaxPane fork 行、
  快车道等，预计几十条）；一遍**机械品牌过**（用户可见值 Cra→司南，house 空格）；fork 旧 zh-Hans.lproj 退役（独有键并入新树）；
  L10n.tr 管线桥接/重指向；重跑 settings-index。四张截图在合并后的树上逐处复验。
- **SettingsSyncService 7 提交**：取上游（启动延迟可能顺带改善）；合并后实测菜单差值再定 Phase 2A 的卸载叠加量。
- MainWindowController（21+ 提交）/SidebarStore（25+）/SuggestionEngine（24+）/Persistence（7）：逐文件三方；全屏文件零冲突。
- 引擎 -26 换装 + 选择器审计（头文件 vs 调用点）；`docs/chromium-engine.md` 已知冲突文件。
- 已知回归类：#240 包裹每个字符串调用点（fork 中文直写字面量如 MaxPane 的会反向冲突）；app-menu 场景语义变（Phase 2A 翻转）。

## Phase 2 — 三条工作线（合并后的树上）

### A. 菜单响应根治（流畅度铁律）
1. `AppDelegate.swift:2283-2286` 改读缓存 `!SystemIntegration.shared.isDefaultBrowser`；didBeginTracking（仅司南菜单）
   往 utility 任务发 `refreshDefaultBrowser()` 自纠——校验永不阻塞。翻转 `app-menu-cheap-validation.scenario` 断言。
2. 合并后实测：上游启动延迟若没把同步探查移下主线程，叠加卸载（`nonisolated static folderSnapshot`：存在性+isArriving+
   协调读+SHA256+easel stat 全离主——waitForFolder/Task.detached 模式；主 actor 只留解码与决策合并）。
3. 验证：隔离实例 `cra://debug?menuRows=司南` ×20 + HitchMonitor p50/p95；真点击 A-B-A 各 30 次（司南 vs File，
   记录降频状态）；同步写入碰撞条件。**验收：正常 CPU 下司南菜单与 File 差值 ≤50ms**。
4. 顺带：ExtensionsMenu 每次打开 reload() 的同族问题记入观察单。

### B. 全屏启动动画（必修，两步走）
1. **Step 0 探针**（隔离 CRA_DATA_DIR 实例，挂异常诊断）：普通窗口 `styleMask.insert(.fullScreen)` 是否抛 NSException；
   showWindow 后 CGWindowList 30ms 逐帧——一次现身、直接满屏帧、无窗口化闪帧、无整屏过渡窗；
   退出五路（绿钮/Esc/⌃⌘F/收进菜单栏/全屏中关窗）逐一验证窗口化帧还原（AppKit 退出帧行为是未知点②）。
2. 探针过 → 手动进入：`showInFullScreen`(:914 附近)/`enterFullScreenBeforeShowing`(:834) 的 toggle 换手动序列
   （styleMask+`newWindowFrame(on:)` 满屏帧+showWindow），提取 willEnter(:197-203)/didEnter(:214-254) 状态体为
   `begin…/finish…` 两法直接驱动（含 updateFullscreenLayout/CraWindow.fullScreenChanged/store 更新/
   runAfterFullScreen/reveal/holdSidebarOpen），手动 post will/did 通知（NowPlayingFill:57-65、PerfEngine:207 依赖）；
   `entryMode=.manual` + 首次用户 toggle 退出前用 store 帧兜底；日志行 "entering before the window shows" 保留（场景依赖）；
   alpha 藏窗+5s 兜底照留（防御纵深）。
3. 探针不过 → **Plan B 遮罩窗**（现成 DebugCoverWindow 机制，WindowDelegate.swift:657-665）：进入期间主题色整屏不透明
   盖住，同一组揭示点拆——演出照跑但不可见，零 styleMask 风险。
4. 场景四件套（fullscreen-comes-back-straight-in / fullscreen-relaunch-title-bar-hidden / new-window-fullscreen-entry-fails /
   incognito-window-fullscreen-straight-in）+ 五路退出 + 崩溃监视（DiagnosticReports diff + 应用内异常诊断）；
   新块标 `司南（fork）`，纳入 lost-lines 审计。

### C. 司南品牌与漏译收尾（合并后清点，量比原估小）
1. 上游中文未盖住的剩余点（四张截图逐处复验 + 全树 grep 值里的 Cra 与缺键）：裸字面量包裹 → `l10n-wrap.py --all` 收键 →
   写译文（司南+空格 house style）→ `l10n-merge.py` → 重跑 `settings-index.py`。
2. 改键陷阱治理：新增 `AppInfo.name`（CFBundleName，回退司南）治理插值类键；既有受害者补键
   （"Quit, and don't ask again"/"Keep browsing" 等）。
3. 图标选择器：8 个包名/"%@ app icon" 标签按上游中文（缺则补）；**"original" 瓦片换司南印章图（保 id 兼容已存选择与
   app-icon-arc-set 场景）**；MenuBarItem 画的上游 C 弧（MenuBarItem.swift:16-17 a11y/tooltip + 图标本体）换印章。
4. 引擎内字样（默认：本轮接受）：给上游提 issue 请求品牌占位符；引擎 -26 取回后写实验性 pak 后处理脚本
   （zh-CN pak 的 Cra→司南），zh-CN 界面渲染核对通过才采用，不通过不阻塞发版。
5. 钉字符串的测试同步更新：UpdateNoticeTests / ExtensionInstallAskTests / MCPCommandLineTests / DockTilesTests
   （显示处翻译兼容）/ dialog-appearance + floating-sidebar 两场景（"Quit 司南?"）。

### D. 整理回归防线（合并验收的一部分）
pure-check 115 项 + 源码护栏全绿；tidy-eval 同题复跑对基线；生命周期 79 项全绿；手动整理一次冒烟
（上游 #2167 命名逻辑与我们 localPrompt/droppingCatchAll 并存验证）。

## Phase 3 — 质量闸门与发版

1. `python3 scripts/lint.py` + 全量 `scripts/test.sh`（caffeinate -u -t 1800 包住；抢键盘焦点的场景需要用户交机——先问）。
2. 场景矩阵分诊（我们的+上游新增的，CRA_BUDGETS=report / CRA_SCENARIO_LANG 注意）；覆盖率闸门 ≥70%（`coverage.py --base fork/main`）。
3. recall-eval + tidy-eval；隐私审计（新增行扫密钥/令牌，全树扫个人路径/邮箱/序列号）。
4. 推 fork/main → RELEASE-RUNBOOK §8 双架构发版 v0.3.13（**发版签名 12-27 起改为固定自签证书**——防火墙按证书认应用，用户首装允许后跨更新不再弹；ad-hoc 指纹每构建都变，用户每次升级都被重新审问。老用户升到 0.3.13 最后弹一轮，发行说明写明）→
   gh api 摘要核对 + 302 → 装机给用户验收。

## 验证总表

- 司南身份清单逐条活着（合并验收第一关）；菜单差值 ≤50ms（正常 CPU）；app-menu 场景翻转后绿。
- 全屏四场景+五路退出全还原+探针零窗口化闪帧/零过渡窗+崩溃监视干净。
- 四张截图逐处复验为司南/中文；l10n 缺键清零（白名单外）；settings-index --check 绿；被钉测试更新后全绿。
- 整理：pure-check + tidy-eval + 生命周期 79 项全绿；手动整理冒烟。
- 发版：SHA-256 与 GitHub 摘要一致；Latest 正确。

## 明确不做（本轮）

不自行编译 Chromium；不动鸿蒙（另有计划）；内容拦截维持等用户决定；训练 v6 另行排期（开 AutoDL 前必先问用户）。

## 时间形状与配合点

Phase 0+1 = 周末一整天（2002 提交，比上次大一倍）；Phase 2 = 一天；Phase 3 半天+发版。
中途需要用户两次：①抢键盘焦点的场景窗口（交机）；②最终验收。
