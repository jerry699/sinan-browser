# 0.3.14 · helper 改名与弹窗名修复 —— 实施方案

> 状态：待实施（用户已批准命名方向「司南 App (Services)」）
> 编写：2026-12-29 · 对象：实施与测试方（5.3-flash）
> 相关：`docs/RELEASE-RUNBOOK.md`、`docs/RELEASE-NOTES-0.3.13.md`

---

## 0. 背景（为什么做）

1. **症状**：macOS 防火墙弹窗显示 `"Cra Helper (Aperitif)"`，用户用着司南，却看到莫名其妙的 Cra Helper。
2. **已实测的根因**（12-29 探针，证据见 §7）：
   - 系统弹窗取的名 = **引擎启动 helper 时传入路径里的包目录名**。不读 `CFBundleName`（helper 包里早已是"司南浏览器"，弹窗不理）、不用 LaunchServices 登记名（记录也是"司南浏览器"）、用符号链接改不了。
   - 引擎二进制**硬编码**了 helper 名字的 7 个字面量，而且**把字节长度编死在代码里**：改短 → 引擎找不到 helper，全部子进程启动失败；**字节等长替换 → 全部 helper 正常启动**。所以只能等长替换。
   - macOS 15.8 的防火墙规则按 **bundle id** 存；4 个 helper 共用 `dk.kildahl.cra.helper`。旧 ad-hoc 时代的失效条目会让"允许"走进 `Updating Existing App → unchanged → not saved` 死路（表现为每次开机后首次弹窗）。**换新 bundle id → 旧条目不再撞车**，已卡住的 0.3.12→0.3.13 升级用户升级后自愈。

**目标**

1. 弹窗显示 **`司南 App (Services)`**（而不是 Crazy Helper 之类）。
2. 8 个 helper 的 `CFBundleIdentifier` 换成 `cn.sinanbrowser.helper.*`。
3. 构建、签名、测试、场景全链路一致；可发 0.3.14。

---

## 1. 命名映射（唯一权威表，不许临场发挥）

### 1.1 8 个 helper

| 旧目录/可执行名 | 新目录/可执行名 | 新 bundle id | 角色 |
|---|---|---|---|
| `Cra Helper` | `司南 App` | `cn.sinanbrowser.helper` | plain（Widevine） |
| `Cra Helper (Renderer)` | `司南 App (Renderer)` | `cn.sinanbrowser.helper.renderer` | 渲染（旧线） |
| `Cra Helper (GPU)` | `司南 App (GPU)` | `cn.sinanbrowser.helper.gpu` | GPU（旧线） |
| `Cra Helper (Alerts)` | `司南 App (Alerts)` | `cn.sinanbrowser.helper.alerts` | 通知（旧线） |
| `Cra Helper (Aperitif)` | `司南 App (Services)` | `cn.sinanbrowser.helper.services` | 网络服务（**唯一监听者**）/存储/音频 |
| `Cra Helper (Aperitif Renderer)` | `司南 App (Web Page Renderer)` | `cn.sinanbrowser.helper.web-renderer` | 渲染（主） |
| `Cra Helper (Aperitif GPU)` | `司南 App (Graphics GPU)` | `cn.sinanbrowser.helper.graphics-gpu` | GPU（主） |
| `Cra Helper (Aperitif Alerts)` | `司南 App (Alerts Notifier)` | `cn.sinanbrowser.helper.alerts-notifier` | 通知（主） |

`CFBundleName` / `CFBundleDisplayName` 保持现有逻辑（`司南浏览器`）不动。

### 1.2 引擎二进制里的 7 个字面量（等长替换）

| 旧（UTF-8） | 新（UTF-8） | 旧长度 | 新长度 | 备注 |
|---|---|---|---|---|
| `Cra Helper` | `司南 App` | 10 | 10 | 基名；159.0.8154.113 下 NUL 边界匹配 1 次 |
| `Cra Helper.app/Contents/MacOS/Cra Helper` | `司南 App.app/Contents/MacOS/司南 App` | 40 | 40 | 路径模板，1 次 |
| ` (Aperitif)` | ` (Services)` | 11 | 11 | 1 次 |
| ` (Aperitif Renderer)` | ` (Web Page Renderer)` | 20 | 20 | 1 次 |
| ` (Aperitif GPU)` | ` (Graphics GPU)` | 15 | 15 | 1 次 |
| ` (Aperitif Alerts)` | ` (Alerts Notifier)` | 18 | 18 | 1 次 |
| ` (Renderer)` / ` (GPU)` / ` (Alerts)` | **不改** | — | — | 通用词，不含品牌 |

**字节数已逐条核对**（`司南`=6 字节+` App`=4 字节=10；` (Services)`=11；` (Web Page Renderer)`=20；` (Graphics GPU)`=15；` (Alerts Notifier)`=18；模板=10+20+10=40）。**全部严格等长，不需要 NUL 填充**。

> 旧偏移（仅作人工核对参考，**脚本禁止硬编码偏移**）：`0xefb56c3`、`0xefb56d0`、`0xe9cabd8`、`0xe9cabe4`、`0xe9cabf9`、`0xf374d28`。注意 ` (Renderer)` 原文本出现 2 次（另一处是 `Navigation: Timelines (Renderer)`）——所以必须用 **NUL 边界** `\0<literal>\0` 精确匹配（那条只有 1 次）。

### 1.3 探针实测结论（据此设计实现）

- **必须等长**：改短（NUL 填充）→ 引擎认为找不到 helper，退化成反复 exec 主程序当子进程（`GPU process launch failed: error_code=1003`、`Network service crashed`）；等长（`Cra Helper`→`Sinan Help`）→ 全部 helper 正常启动、零错误。
- 无 `__CFConstantString` 引用这些字面量（已解析 Mach-O 核实），改短不会读出乱码，但**长度等长就是硬约束**。
- 引擎按字面量拼出 `<基名><后缀>.app/Contents/MacOS/<基名><后缀>` 去启动 helper。

---

## 2. 新增脚本 `scripts/rename-helpers.py`

一个幂等脚本，输入是 `build/司南.app`（或 `$APP`）的框架目录，做三件事：

### 2.1 引擎框架二进制补丁

- 目标文件：`$APP/Contents/Frameworks/Cra Framework.framework/Versions/<ver>/Cra Framework`（用 `Versions/Current` 解析实际版本目录）。
- 对 §1.2 的 6 条（+3 条通用不动的可只做校验）执行：在二进制里找 `\0<old>\0`。
  - 若 `old` 出现恰好 1 次 → 替换为等长 `new`。
  - 若 `old` 出现 0 次且 `new` 出现 1 次 → 视为**已补丁**（幂等，供 `REUSE_FW=1` 复用路径用），跳过。
  - 否则（出现 >1、或 old/new 都对不上）→ 打印清晰错误并 **退出非 0**（引擎升级后字面量布局变了，必须人工核对后更新脚本，不能静默放过）。
- 替换前断言 `len(new.encode()) == len(old.encode())`；替换后断言旧字面量计数归 0、新字面量计数 = 原旧计数。
- 输出一行汇总：`helpers: engine literals patched (base=司南 App)`。

### 2.2 helper 目录与可执行文件改名 + Info.plist 更新

对 `$APP/.../Versions/<ver>/Helpers/` 下 8 个 `.app`：

- 先重命名内部可执行文件：`Contents/MacOS/<旧名>` → `Contents/MacOS/<新名>`。
- 用 `plistlib` 改 `Contents/Info.plist`：`CFBundleExecutable = <新名>`，`CFBundleIdentifier = <§1.1 的新 id>`；`CFBundleName`/`CFBundleDisplayName` 保持 `司南浏览器`。
- 最后重命名 `.app` 目录：`<旧名>.app` → `<新名>.app`。
- 顺序不能反（先改内部再改目录名，避免路径错位）。
- 已改名（新名存在、旧名不存在）→ 幂等跳过。
- 输出汇总：

```
helpers: renamed
  司南 App.app                       cn.sinanbrowser.helper
  司南 App (Renderer).app            cn.sinanbrowser.helper.renderer
  司南 App (GPU).app                 cn.sinanbrowser.helper.gpu
  司南 App (Alerts).app              cn.sinanbrowser.helper.alerts
  司南 App (Services).app            cn.sinanbrowser.helper.services
  司南 App (Web Page Renderer).app   cn.sinanbrowser.helper.web-renderer
  司南 App (Graphics GPU).app        cn.sinanbrowser.helper.graphics-gpu
  司南 App (Alerts Notifier).app     cn.sinanbrowser.helper.alerts-notifier
```

实现语言：Python 3（`python3 -I`，只用标准库 `struct`/`plistlib`/`os`/`sys`），与仓库现有 `scripts/*.py` 风格一致。

---

## 3. `scripts/build.sh` 改动

1. **调用点**：在 fresh-clone 分支（`REUSE_FW = 0` 路径）里，helper 品牌循环（约 `scripts/build.sh:180` 的 `for helper in "$APP/Contents/Frameworks/$FW_NAME.framework/Versions/"*/Helpers/*.app`）**之前**调用：
   ```
   python3 -I "$ROOT/scripts/rename-helpers.py" "$APP/Contents/Frameworks/$FW_NAME.framework"
   ```
   必须是**产物里的拷贝**（`$APP/...`，不是 `$CRA_ENGINE_FRAMEWORKS/...` 源目录）；必须在签名（Wave 1，约 `scripts/build.sh:341`）之前；`sign_bg` 之后不再改文件。
   注：补丁改的是 `$APP/Contents/Frameworks/...` 这份克隆（目录变量以 build.sh 实际为准，见 174-186 行 `clone_tree ... "$APP/Contents/Frameworks/$FW_NAME.framework"`）。
2. **两种分支汇合后的闸门**（`REUSE_FW=0` 与 `REUSE_FW=1` 都过）：
   - `Helpers/` 下恰好存在 §1.1 的 8 个新 `.app`；
   - `Helpers/` 下不得存在任何 `Cra Helper*`；
   - 引擎二进制旧字面量计数为 0、新基名计数 ≥1（可调 `rename-helpers.py --verify-only`）。
   任一不满足 → 打印原因并 exit 1。
3. 更新 `build.sh:183-185` 注释（"Folder and executable names stay — Chromium's child-process launcher addresses them by path" → 改为"引擎按硬编码字面量找 helper，rename-helpers.py 做等长改名"）。
4. `REUSE_FW=1` 路径（ad-hoc 本机构建才会走）克隆自上一次已改名+已签名的 `FINAL_APP`，因此无需再补丁，闸门兜底即可。**注意**：`CRA_RELEASE=1` 走证书签名时该分支不生效（条件要求 `IDENTITY="-"`），每次全量构建必走补丁路径。

---

## 4. 仓库依赖点清单（**必须全部处理，漏一个就坏**）

用 `grep -rnE "Cra Helper|Aperitif" scripts Tests Sources Packages resources` 复核；以下为 12-29 清点的全部命中文件（含注释类，分类标注）：

### 4.1 构建 / 签名 / 检查脚本（功能性）

| 文件 | 现状 | 要改成 |
|---|---|---|
| `scripts/helper-entitlements.sh` | 按 `*" Helper (Renderer).app"` 等 6 模式分类 | JIT 类：`*" App (Renderer).app"`、`*" App (GPU).app"`、`*" App (Web Page Renderer).app"`、`*" App (Graphics GPU).app"`；Widevine 类：`*" App.app"`、`*" App (Services).app"`、`*" App (Plugin).app"`（Plugin 属 CEF 遗留，保留）；Alerts 类不输出（无权利） |
| `scripts/check-hardened-runtime.sh:29-31` | 按旧名匹配可执行路径 | 同步新名（同上分类：JIT 类 4 个、Widevine 类 2 个 + Plugin） |
| `scripts/test-entitlements.sh:155-156,180-189` | 8 个 fixture 用旧名 | fixture 全部换新名；`grep "Cra Helper"` 类断言同步 |
| `scripts/test-dev-app.sh:59-61,82` | fixture 引擎树里 `Cra Helper (Renderer).app` | 换新名（fixture 侧和断言侧一起改） |
| `scripts/scenario.sh:149-151,1134,1159` | `bare-helper`/`helper-framework-gone` 拼 `Cra Helper (<suffix>)` | 加旧标签→新名映射表（scenario 文件里的 `bare-helper Alerts` 等标签**不用改**，脚本里翻译成新目录名）；输出行的 `$helper` 会打印新名，不影响判定（判定靠 `problem`） |
| `scripts/clean-test-leftovers.sh:98` | `protected()` 放行 `dk.kildahl.cra.helper*` | 加 `cn.sinanbrowser.helper*`（保留旧模式） |
| `scripts/perf/fp.swift:23` | 按 `(Renderer)`/`(GPU)`/`Cra Helper.app` 分类 | 按新名分类：`(Renderer)`/`(Web Page Renderer)`→renderer；`(GPU)`/`(Graphics GPU)`→gpu；`司南 App.app`→utility；保留简单 `contains` 判断即可 |
| `scripts/clips/clip.sh:31-32` | 从 `/Applications/Cra.app` 构建 CraClip | 上游遗留脚本、fork 未调用 → **不改**，在 PR 说明里注明未使用 |

### 4.2 Swift 生产代码（功能性）

| 文件 | 现状 | 要改成 |
|---|---|---|
| `Packages/CraCore/Sources/CraCore/Perf/PerfMetric.swift:70-95` | `needsType`/`of` 用 `name.contains("Helper")` 和旧后缀 | 识别 `司南 App` 前缀（并保留 `Helper` 兼容）：`(Renderer)`/`(Web Page Renderer)`→renderer；`(GPU)`/`(Graphics GPU)`→gpu；其余 helper→utility |
| `Packages/CraCore/Sources/CraCore/DiagnosticsRedaction.swift:28-30` | `isCraCrashReport`: 前缀 `Cra-` / `Cra Helper` | 加 `司南 App`（保留旧前缀读旧报告） |
| `Packages/CraCore/Sources/CraCore/UpdatePrewarm.swift:86-100` | `helperExecutables`: `hasSuffix(".app") && contains("Helper")` | 改为 `hasSuffix(".app") && (contains("Helper") || hasPrefix("司南 App"))`（兼容扫描旧版 staged 包） |
| `Sources/Cra/App/AppDelegate+DebugURL5.swift:1803` | `debugBreakHelper` 写死 `Cra Helper (Aperitif Renderer)` | 换成 `司南 App (Web Page Renderer)`；同步 `Tests/Scenarios/update-prewarm-refused.scenario:19` 期望日志串 |

### 4.3 测试与 fixture

| 文件 | 要改成 |
|---|---|
| `Tests/PolicyTests.swift:195-198` | helper 列表换新名（Plugin 保留不改）；断言逻辑不变 |
| `Packages/CraCore/Tests/CraCoreTests/PerfSessionTests.swift:72-90` | 新名用例（可加旧名兼容用例） |
| `Packages/CraCore/Tests/CraCoreTests/DiagnosticsRedactionTests.swift:38` | 新名 crash 报告文件名用例 |
| `Packages/CraCore/Tests/CraCoreTests/SharingTests.swift:355-368` | fixture 名换新（`CrashReports` 按名排序/筛选逻辑若依赖 `Cra Helper` 前缀，按生产代码改动同步） |
| `Packages/CraCore/Tests/CraCoreTests/UpdatePrewarmTests.swift:36-43` | fixture 换新名（并测 `司南 App (Web Page Renderer).app` 等） |
| `Packages/CraCore/Tests/CraCoreTests/ProcessArgumentsTests.swift:15` | 字符串 fixture，按需换新 |
| `scripts/test-scenario-files.sh:22` | `Cra Helper\nreport.ips` 合成 fixture —— 先跑一遍；若只测 runner 行为与名字无关则不改（注释说明）；若被解析成"父进程名"则同步改 |
| `Tests/Scenarios/page-console.scenario:1`、`code-sign-clone-off.scenario:4`、`release-gate.tsv:13` | 纯注释/描述文字，可顺手改可不动（不动不影响） |

### 4.4 复核命令（实施完必跑）

```bash
cd ~/Projects/cra
grep -rnE "Cra Helper|Aperitif" scripts Tests Sources Packages resources | grep -vE "\.md:|merges/" || true
# 期望：只剩注释/兼容性保留项（clip.sh、历史注释、兼容旧名的分支）

# 构建产物内不得有旧名：
find build/司南.app -name '*Cra Helper*' -o -name '*Aperitif*' | head
# 期望：空
```

---

## 5. 实施步骤（按序）

### Phase A — 不碰用户运行环境

1. **分支与基线**
   - `git status`：当前分支 `sync-2026-12-26`，有一处未提交改动 `docs/RELEASE-NOTES-0.3.13.md`（发行说明修正）。**先单独提交这个修正**（文档改动，不随本功能混提交），再开分支：
     ```bash
     git add docs/RELEASE-NOTES-0.3.13.md && git commit -m "docs: correct the firewall prompt wording in 0.3.13 release notes"
     git checkout -b feat/helper-rename-0.3.14
     ```
2. **实现**：`scripts/rename-helpers.py`（新）+ `scripts/build.sh` + §4 依赖点逐项。
3. **本机构建**（Intel，非发版）：
   ```bash
   scripts/build.sh            # 产物 build/司南.app
   ```
   构建日志中必须出现 `helpers: renamed` 汇总；出现闸门失败就停。
4. **静态校验**：
   - `ls "build/司南.app/Contents/Frameworks/Cra Framework.framework/Versions/Current/Helpers/"` → 8 个新名 + `app_mode_loader` + `chrome_crashpad_handler` + `web_app_shortcut_copier`。
   - `codesign --verify --deep --strict build/司南.app` → OK。
   - 逐 helper `codesign -dv` 的 `Identifier=` 为新 bundle id。
   - `rename-helpers.py --verify-only "build/司南.app/Contents/Frameworks/Cra Framework.framework"` → 旧字面量 0。
5. **静默冒烟**（不开窗，不影响用户；配方见 §7）：
   - `--headless=new --remote-debugging-port=9333 --user-data-dir=/tmp/sinan-rename-probe/profile` 启动 `build/司南.app/Contents/MacOS/司南`；
   - `ps`/`lsof -p` 确认 8 类 helper 都起来（GPU、网络、存储、渲染、通知……）且真实路径是新名；
   - CDP 打开本地 WebRTC 测试页 → `lsof -nP -iUDP:5353` 出现网络服务监听的 `*:5353`；
   - 防火墙日志 `socketfilterfw` 无 "launch failed / crashed"。
6. **自动化测试**：
   ```bash
   bash -n scripts/build.sh scripts/helper-entitlements.sh scripts/check-hardened-runtime.sh \
           scripts/test-entitlements.sh scripts/test-dev-app.sh scripts/scenario.sh scripts/clean-test-leftovers.sh
   python3 -I -m py_compile scripts/rename-helpers.py
   # 单测（CraCore + app 侧，按仓库 README/scripts/test.sh 的实际入口）
   scripts/test.sh --only unit            # 或仓库实际命令；至少覆盖以下单测文件
   # 专项：
   scripts/test-entitlements.sh
   scripts/test-dev-app.sh
   scripts/test-scenario-files.sh
   # 场景（需要可见桌面，用户在场时）：
   #   helper-launched-bare / alerts-helper-launched-bare / helper-framework-gone / update-prewarm-refused
   ```
   （全量 `scripts/test.sh` 的入口与开关按仓库现状为准；本方案不要求一次跑全量，但上述专项必须绿。）
7. **提交**：按仓库习惯拆提交（脚本+构建、Swift、测试、文档）。**push 等用户点头**。

### Phase B — 真实验证（需用户把司南退出 / 现场）

8. **弹窗名字实测**（关键验收，本机防火墙记忆了旧身份，副本/headless 可能不弹，必须真装）：
   - 备份 `/Applications/司南.app`（`build/旧装备份/司南-0.3.13.app`），退出司南，替换为本次构建，启动；
   - 用本地 WebRTC 验证页（`new RTCPeerConnection()`，见 §7）让网络服务建监听；
   - 截图确认弹窗文字是 **`"司南 App (Services)"`**；
   - 点允许 → 查日志须见 `Adding new app to Vendor Configuration` + `Saving configuration`，`--listapps` 新条目路径含 `司南 App (Services).app`。
9. **旧用户自愈演练**（可选但建议）：保留 0.3.12/0.3.13 留下的 `dk.kildahl.cra.helper` 旧条目 → 装 0.3.14 → 弹一次 → 允许 → `Adding new app`（不再走 `Updating Existing` 死路）。
10. **权限面**：摄像头/麦克风授权（`--use-fake-device-for-media-stream` 或真实页面）、通知授权——确认辅助进程显示的名字（如有）与 `司南 App (…)` 一致。
11. **发版链**（之后另开 0.3.14 发布轮）：`CRA_RELEASE=1` 双架构、Sparkle delta（helper 路径变了，delta 会包含删除+新增，属预期）、appcast/notes。

---

## 6. 验收标准（Definition of Done）

- [ ] `scripts/rename-helpers.py` 存在、幂等、旧名计数校验、非等长直接失败。
- [ ] `scripts/build.sh` 构建日志有 `helpers: renamed`；`build/司南.app` 内无任何 `Cra Helper*`/`*Aperitif*` 文件，`Helpers/` 为 8 新名 + 3 工具。
- [ ] `codesign --verify --deep --strict build/司南.app` 通过；每个 helper 的 `Identifier=` 是 `cn.sinanbrowser.helper.*`（8 个互不相同）。
- [ ] 静默冒烟：全部 helper 类型正常启动（无 `launch failed`/`crashed`）；WebRTC 页触发 `*:5353` 监听。
- [ ] 真实弹窗截图：文字为 `“司南 App (Services)”`；允许后日志 `Adding new app to Vendor Configuration` + 配置保存。
- [ ] 上述单测/专项测试全绿；`grep` 复核无遗漏的功能性旧名引用（§4.4）。
- [ ] 无用户数据/无 `/Applications` 改动进入提交；无密钥/个人路径泄入 diff（提交前审计 `git diff`）。
- [ ] 提交信息清楚、分支 `feat/helper-rename-0.3.14`；**未 push**（等用户）。

---

## 7. 附：已实测的证据与探针配方（直接照抄）

### 7.1 实测结论（12-29，Intel macOS 15.8.5，引擎 159.0.8154.113-29）

- 弹窗名 = 引擎启动路径里的包目录名；证据：①未登记包（包名≠exe名）弹 "名字探针.app"；②helper 包内 `CFBundleName` 已是"司南浏览器"而弹窗仍是 "Cra Helper (Aperitif)"；③符号链接/换 bundle id 均不改变来源。
- 补丁实验结果：
  - 改短（`Cra Helper`→`司南` 等）：`GPU process launch failed: error_code=1003` + `Network service crashed or was terminated`；内核日志 `ASP: Unable to apply provenance sandbox … MacOS/司南` 17 次（引擎退化为反复 exec 主程序）。
  - 等长 ASCII（`Cra Helper`→`Sinan Help`）：全部 helper 正常启动、0 错误。
  - 等长基名 + 改短后缀：失败（11 次 launch failed）→ 后缀长度同样编死。
- 无 `__CFConstantString` 引用（Mach-O 解析核实）→ 改字面量不影响定长字符串加载。
- 防火墙行为：规则按 bundle id 存；干净登记表下点"允许"→`Adding new app to Vendor Configuration` + 保存（一次性，之后开机不弹）；有旧条目时→`Updating Existing App → unchanged → not saved`（只在内存，重启即失）。

### 7.2 静默探针配方（不弹窗、不动用户实例）

```bash
APP=build/司南.app            # 或任意副本
W=/tmp/sinan-rename-probe; rm -rf "$W"; mkdir -p "$W/profile"
cat > "$W/probe.html" <<'EOF'
<!doctype html><meta charset="utf-8"><title>probe</title><script>
function kick(){ try{ const pc=new RTCPeerConnection(); pc.createDataChannel('x');
  pc.createOffer().then(o=>pc.setLocalDescription(o)).catch(()=>{}); window.__pcs=(window.__pcs||[]).concat(pc);}catch(e){} }
kick(); setInterval(kick, 20000);</script>
EOF
env -u CRA_DATA_DIR -u CRA_COMMAND_FILE -u CRA_HITCH_LOG -u CRA_TEST_BACKGROUND \
  "$APP/Contents/MacOS/司南" -ApplePersistenceIgnoreState YES --headless=new --no-first-run \
  --remote-debugging-port=9333 --user-data-dir="$W/profile" >"$W/launch.log" 2>&1 &
# 等 DevToolsActivePort / curl http://127.0.0.1:9333/json/version
curl -s -X PUT "http://127.0.0.1:9333/json/new?file://$W/probe.html"
sleep 8; lsof -nP -iUDP:5353 | awk 'NR>1{print $1,$2}'
/usr/bin/log show --last 30s --style compact --predicate 'process == "socketfilterfw"' | grep -E 'processPID|Prompting|KNOWN APP'
```

- 注意：`zsh` 里 `log` 是内建，查看系统日志必须写 `/usr/bin/log`。
- 注意：`ps` 的 command 显示的是启动时的路径文本（保留符号链接名），**内核眼里真实执行路径**看 `lsof -p <pid>` 的 `txt` 行。
- 注意：同一个网络服务进程内监听会复用；要有新的入站流，须新网络服务进程（重启实例）再让页面建 `RTCPeerConnection`。
- 注意：本机防火墙已"认识"司南旧身份，副本/改名后的实验实例可能仍被判 `KNOWN APP FLOW`（不弹）——所以**最终弹窗名字只能在真装 0.3.14 后看**，不要在探针副本上死磕。

---

## 8. 禁止事项

1. **禁止改字面量长度**（多补/少补字节）、**禁止硬编码偏移**（引擎一升级就错）。
2. **禁止改 `vendor/engine*` 原始文件**——只改构建产物里的克隆拷贝（`$APP/...`）。
3. **禁止动 `/Applications/司南.app` 与用户数据**来做测试（Phase B 经用户在场才替换，先备份）；测试一律隔离 `--user-data-dir`。
4. 任何脚本改动先 `bash -n`；提交前做隐私审计（diff 里无用户路径/密钥/设备信息）；`coverage.py` 门（纯脚本/文档改动可在提交说明里注明豁免）。
5. 不 push、不发版、不动线上 GitHub Release（等用户指令）。
6. 不要顺手"优化"改名范围（例如把 `司南浏览器` 的 CFBundleName 也换掉）——只做本方案表内的事。
