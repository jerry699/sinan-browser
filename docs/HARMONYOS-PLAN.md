# 鸿蒙手机版 · 调研与设计（H1）

> 定位：**独立的司南产品**（不是 Mac 版移植）——鸿蒙 7 时代华为生态没有 Arc 式本地 AI 浏览器，差异化空间真实存在。Mac 版六项范围冻结不约束鸿蒙版，鸿蒙版的功能定义届时单独决策。

## 一、平台硬约束（调研结论）

| 项 | 结论 |
|---|---|
| 浏览器引擎 | **锁定 ArkWeb**——鸿蒙 NEXT 移除 AOSP 层，第三方浏览器不能自带 Chromium，必须用华为白名单化的 ArkWeb（Web 组件） |
| 开发者账号 | **华为账号免费**（对比 Apple $99/年） |
| 类目门槛 | 浏览器类目需要**专项资质审核**（公司主体 + 身份材料）——个人开发者能否过审是**第一道 go/no-go**，立项前先提交咨询 |
| 应用架构 | ArkTS + ArkUI 声明式 UI；无 APK 兼容层 |
| 端侧 AI | 两条路线：① 华为系统 AI（小艺/盘古 NPU 接口，零模型下载）② llama.cpp OpenHarmony 移植（自持模型，可控但需 NPU/CPU 调优） |
| 小艺开放平台（2026-12-01 补充调研） | **Intents Kit 意图框架**是核心结合点：意图注册（insight_intent.json）后可分发至小艺对话/小艺搜索/小艺建议（习惯推荐）/本地搜索。⚠️ **仅企业开发者可接入**（个人账号在开放能力管理里搜不到该能力）→ 与"浏览器类目专项资质"同属企业主体门槛，两项一起解决 |
| 分发 | 华为应用市场（审核严于 Google Play） |

## 二、架构设计（草案）

```
司南鸿蒙版
├── ArkUI 壳（ArkTS）：侧栏式浏览 UI、命令栏、设置
├── ArkWeb 多实例池：双引擎等价物 = ArkWeb（主）+ Web 组件独立 profile
├── 核心逻辑层（从 CraCore 移植的算法，ArkTS 重写）：
│   ├── RRF 融合检索（纯数学，移植成本低）
│   ├── Tidy 两阶段/单遍分组 + 域规则学习（纯逻辑）
│   ├── 偏好记忆（tidy-prefs 结构兼容——与 Mac 端可互导）
│   └── 语义索引（embedding + 余弦，bge 类中文模型 ONNX/ adaptations）
├── 端侧 AI 路线（分层决策）：
│   ├── 第一期：系统 AI 接口（小艺能力）做翻译/摘要——零下载零维护
│   └── 第二期：llama.cpp OH 移植跑自研专用模型（与 W3 训练计划协同）
└── 平台协同（差异化主打）：
    ├── 服务卡片：今日浏览摘要 / 整理提醒
    ├── 蒸馏 → 华为笔记/备忘录生态
    └── 多设备协同：手机蒸馏 → 平板/PC 阅读（超级终端）
```

## 三、与 Mac 版的关系

- **共享的不是代码，是产品哲学与数据格式**：偏好记忆 JSON、笔记 frontmatter、模型目录结构保持兼容
- CraCore 的 Swift 代码不可直接复用（鸿蒙无 Swift 运行时）——移植工作量集中在**纯逻辑模块**（估算：检索/分组/索引 ≈ 3k 行 ArkTS）
- UI 全部重写（上游 200 个 SwiftUI 文件 ≠ ArkTS 成本可估，按同功能重做）

## 四、里程碑（意向性）

| 里程碑 | 内容 | 前置条件 |
|---|---|---|
| H0 | 资质咨询提交（浏览器类目专项审核）+ 华为开发者账号注册 | 用户决策 |
| H1 | ArkWeb 技术验证 demo：多标签 + 会话隔离 + 基本导航 | H0 过审意向 |
| H2 | 侧栏式 UI + 命令栏 + 历史（无 AI） | H1 |
| H3 | 端侧 AI 第一期（系统 AI 翻译/摘要） | H2 |
| H4 | 专用小模型移植（W3 成果的鸿蒙化） | H3 + W3 T4 |

## 五、风险

- **资质不确定**：浏览器是强管控类目；个人开发者过审未知 → H0 先行验证
  （2026-12-21 定：**以个人开发者身份做**。企业主体那条路——浏览器类目资质 + Intents Kit 同批办——不走了）
- ArkWeb 能力面与 Chromium 有代差（扩展生态不存在）→ 鸿蒙版不承诺扩展，主打 AI + 轻浏览
- 端侧模型在手机 NPU 上的内存/功耗预算未知 → H3 用系统 AI 规避，H4 再评估
- 单人跨三端维护 → 鸿蒙版节奏必须落后 Mac 版一个稳定期

## 五·五、司南 × 小艺开放平台：特色定位（2026-12-01 重点考察）

### 竞品格局下的主打选择
鸿蒙浏览器赛道（华为浏览器、夸克、海泰红莲花等）都在做"通用浏览"，无人做
**"浏览被整理、内容可召回、AI 在端侧替你干活"**。司南的特色三件套——Tidy 整理、
语义历史召回、蒸馏——恰好都是华为生态愿意接的"智慧能力"。

### 与小艺/Intents Kit 的结合点（按价值排序）

| 结合点 | 形态 | 用户价值 | 依赖 |
|---|---|---|---|
| **① 小艺建议·浏览整理卡片** | Intents Kit 注册"整理提醒/今日摘要"意图 → 小艺建议位推卡片 | 整理能力从 app 内走到系统级曝光（对手没有） | 企业账号 |
| **② 小艺对话·问我的浏览历史** | 注册"历史召回"意图（带实体查询回调 InsightIntentExecutor）→ "小艺，我上次看的那篇入境医疗" → 司南语义检索回链 | 语义索引 = 司南独有资产，喂给小艺的 RAG | 企业账号 + 隐私白名单评审 |
| **③ 小艺搜索·站内内容分发** | 笔记/蒸馏内容注册本地搜索意图 | 司南蒸馏的笔记被系统搜索命中 | 企业账号 |
| **④ 元服务卡片（服务卡片）** | 今日浏览摘要/最近蒸馏卡片上桌面 | 与 Mac 端"每日简报"（方向 1）同源能力复用 | 无额外门槛 |
| **⑤ 端侧 AI 分层** | 第一期小艺/盘古做翻译摘要（零下载），第二期 llama.cpp OH 跑自研微调模型 | 与 W 系训练计划协同：同一个 bookmark-organize/summarize 模型两端复用 | 二期需 NPU 调优 |

### 战略判断
- **①②是主打**：把司南从"又一个浏览器"变成"鸿蒙系统级 AI 整理中枢"——小艺建议
  的曝光位 + 小艺对话的召回能力，是苹果侧拿不到的系统级入口
- **企业主体是共同前置**：Intents Kit 与浏览器类目资质都要企业账号 → 立项前先办
  （华为账号免费注册企业实名，材料与 H0 资质同批提交）
- **隐私红线不变**：②的语义召回在本机做，索引不出机；送进小艺的只是"命中结果链接"，
  不是原始历史——接入评审时按此口径

## 六、近期动作（不写代码）

1. 注册华为开发者账号，提交浏览器类目资质咨询（H0）
2. 跟踪 ArkWeb 能力清单与 llama.cpp OpenHarmony 移植成熟度
3. Mac 端 W3 专用模型完成后即为鸿蒙版的最可复用资产——优先级：训练 > 鸿蒙

## 七、上游 iPhone 设计 = 鸿蒙版的设计参考库（2026-11-21 用户指示）

上游 2026-11-18~21 的 486-commit 冲刺主体是 **iPhone 端**（Arc Search 式交互）。虽然不同源（鸿蒙版是 ArkTS 重写），但这批设计是**现成的高质量移动端 Arc 式 UX 参考**——能借鉴的全部拿过来：

### 已观察到的可借鉴设计（486-commit 冲刺清单）

- **搜索联动**：手机搜索页拉起 Mac 的 Today 标签/Pinned in Space（跨设备 Arc Search 交互）→ 鸿蒙版对应：手机搜索联动 PC 司南
- **Peek 移动化**：侧栏地址栏 + ← → ↻ 直接驱动 Peek、卡片无栏设计 → 移动端轻预览交互
- **键盘随动**：搜索 sheet 随键盘起落贴顶
- **无痕模式图标在搜索框内的空间处理**

### 执行方式

1. 明日起的上游同步过程中，**逐条整理 iPhone 相关提交的设计要点**（不只是代码——截图/交互描述进本文档）
2. 鸿蒙版 UI 设计稿（ArkUI）直接参考这些交互模式
3. 归档位置：本文档持续更新「设计借鉴清单」小节

### 设计借鉴清单（2026-11-21 已同步 513 commits，36 条 iPhone 提交编目完毕）

**A. 底部栏与手势（移动端导航骨架）**
- ab61185e — 键盘淡出后底栏自动回来：键盘交互与工具栏的生灭节奏
- 894f9ca2 — 页面滚走底栏后，点一下底边即唤回 → 鸿蒙：底栏唤回手势
- a5c79d0e — 「收起底栏」开关关闭时栏保持，即使站点试图收起它 → 用户意图优先于站点行为
- c6e75330 — tab 键上滑切到上一个看过的标签，再滑回来（LRU 双向切换）→ 鸿蒙：同款快切手势
- 73bd220d — 该手势从栏左端任意处起手，不限于 tab 键 → 热区放大
- 5b66c9ba — 缩放页/轮播页横向滚动优先，捏合每次都缩放 → WebView 手势仲裁规则

**B. 搜索 sheet（Arc Search 式核心交互）**
- c410da9f — Spaces / 同步 / 无痕三张 sheet 的整体视觉（按 Victor 的 Arc Search 截图）
- 41bbc3e7 — 从地址 pill 向上拖拉出搜索 sheet；在 sheet 任意处下拖即收 → 鸿蒙：搜索面板手势
- 071aac9c — 拖出后松手，sheet 随键盘直线上浮贴顶（跟随曲线）
- 8b68a0e3 — 未输入时任意处下拖即收（与有内容时的行为区分）
- d3a895a4 — Spaces sheet 重开立即显示内容，无 "Connecting" 闪 → 状态缓存原则
- 6933986a — 空搜索框下方直接列最近标签（手机 + Mac 两来源）→ 鸿蒙：手机搜索联动 PC 司南
- fceb74d3 / 41897831 / 16dd1659 — 输入搜索能找到 Mac 的 "Pinned in \<Space\>"、"Today in \<Space\>" 标签 → 跨设备搜索是这套设计的灵魂

**C. 状态栏与视觉细节**
- 6b0ab370 — 状态栏背后垫一条页面同色实色带 → 沉浸式滚动时状态栏可读性
- d5bc1b18 — 无痕 glyph 关闭时仍保留其占位到框尾 → 输入区布局稳定不跳动

**D. 链接与导航**
- ed2173ff — mailto/tel/app 链接唤起对应应用而非报错页 → 鸿蒙：want 跳转
- 4efb6f0a — 链接长按菜单含 Open in Background Tab
- 847498e1 — tab 内直接编辑地址、Open in Incognito、隐私后台标签
- 7367ffe1 — tab 行选中的标签移到行最新端；popup 关闭回到其 opener → MRU 行为

**E. 页面恢复与错误表达**
- d4efdf26 — app 关闭后重开，页面恢复到原滚动位置
- 635490de — http:// 页照常载入；载不了的页明确说明原因（不白屏）
- a7ed4664 — 引擎拒绝的地址明确报错 → 错误表达是移动端信任感的关键
- c1c0d2ac — 证书警告 Continue Anyway 打开页面并固定

**F. 系统能力**
- 44eb08e0 — passkeys 走系统 passkey sheet（不自造 UI）
- f6b8a2f9 / 1e2dd4f9 — 默认浏览器 entitlement 申请与持有
- 1aea4168 — 新版 Mac 的 sidebar.json 在旧手机上仍显示 Spaces → 同步向前兼容

**G. 内容拦截**
- 5cc8561a / 88a604ee / d19b7dda / 6222e8c4 — 自定义拦截列表（域 + 路径 + 隐藏规则），手机首屏等列表加载完再渲染；漫画站弹层类 overlay 靠路径规则拦截

**迁移要点**：B 组（搜索 sheet）+ A 组（底栏手势）是 Arc Search 手感的两根支柱，鸿蒙 ArkUI 版应最先复刻这两组；跨设备联动（B 组末三条）依赖 PC 端司南的索引服务，属 §三 的架构关联。

## 八、开工前决策（2026-12-08 调研，用户五问）

### 1. 干净快速 + UI 参考（iOS 版设计目录）
UI 全量参考 §七 的 36 条 iPhone 设计目录——**B 组搜索 sheet + A 组底栏手势最先复刻**（Arc Search 手感的两根支柱）。性能纪律：列表一律 LazyForEach（native 渲染），热路径不过 JS 桥，图片用系统解码管线，ArkWeb 实例按需建池。以"比夸克快"为验收线。

### 2. 分辨率自适应（用户点名最重要）
ArkUI 天然给了三层保障，规则写死进开发规范：
- **单位**：一律 vp/fp（密度无关），禁止任何 px 硬编码（lint 查）
- **断点**：Breakpoints sm(手机)/md(折叠屏展开)/lg(平板) 三档；基准宽 360vp，md 起侧栏变双栏
- **组件**：Flex/Grid/List 自适应列数；Navigation 组件做一多路由（手机单栏、平板双栏同一套代码）
- **验收**：每个里程碑跑 sm/md/lg 三档矩阵（模拟器 + 真机）

### 3. 手机端 AI 功能清单（分期）
- **H3 第一批（系统 AI，零模型）**：划选翻译、整页摘要、今日浏览简报（服务卡片）、小艺对话式历史召回（Intents Kit）
- **H4 第二批（自持模型）**：书签/标签整理（Mac 同款 Tidy 模型蒸馏版）、蒸馏到笔记（端侧摘要+回链）、语义历史搜索
- **暂不上手机**：whisper 转写（功耗大）、MCP agent（手机场景弱）
- **2026-12-21 修订（个人开发者 + 本机 SDK 26 核对）**：上面"系统 AI"一项不成立——SDK 的 `@hms.ai.*` 里
  只有语音合成/识别、OCR、图像那一类，**没有面向普通应用的翻译/摘要接口**；意图框架、小艺
  （`insightIntent` / `AgentFramework` / Intents Kit）要企业账号。个人开发者路线下的 AI 分期改为：
  **H3 = 用你自己的云服务**（OpenAI 兼容接口，与 Mac 版 Max provider 同一思路：划选翻译、整页摘要，
  零模型、零资质）；**H4 = 端侧小模型**（原有选型不变）。SDK 里现成可用的增强（朗读网页、语音输入地址、
  图片文字识别——Core Speech / Vision Kit）是否对个人开发者开放，用到时以官方文档核实。

### 4. 小艺开放平台收费？（2026-12-08 复核）
**免费**——智能体创建/Intents Kit 接入均不收费（华为开发者论坛官方口径）；门槛是企业开发者账号（Intents Kit 在个人账号的开放能力管理里搜不到）。注意：天工计划上架激励 2026-10-31 已截止。浏览器类目专项资质与 Intents Kit 同需企业主体 → **H0 一次办齐**。

### 5. 内嵌模型 vs 按需下载 + 小模型选型
**按需下载，不内嵌**（与 Mac 同策略）：安装包体积、应用市场审核、模型热升级三者都受益；首启后 Wi-Fi 引导下载到沙盒。
选型主力：**Qwen3-0.6B / 1.7B 量化 GGUF**（Apache-2.0；与 Mac 端 W 系训练同构，llama.cpp OpenHarmony 移植跑通即复用全部训练成果）。你看到的"超小手机端模型"应为 **Qwen3-0.6B**（阿里 11 月端侧方向）；另一候选 **无界方舟 Edge0**（2026-09 开源，蚂蚁/韶音投资的端侧栈，宣称 35B 流畅跑手机）留作 H4 真机对比项——拿功耗/内存/速度数据后定。
H3 用小艺系统 AI 先行，把选型风险隔离在 H4。

### 6. 开发环境（本机现状，2026-12-08 复核修正）
本机为 Intel Mac：**5.0.0 起本地模拟器镜像为 ARM64 编译，Intel Mac 上模拟器按钮置灰**（早前"5.0.0 x86 可装本地模拟器"的说法与官方口径冲突，以官方为准）。路径：装 **DevEco Studio 5.0.0 Release Mac(x86)**（官网下载页选 MAC x86；构建/编辑/真机调试都可用）+ **用户真机 USB 调试**（个人开发者真机调试无需企业资质，自动签名）。无模拟器不影响开发——真机即最终验收环境。

### 7.5 H1 进展（2026-12-08~09）
- 项目骨架建成：`~/Projects/sinan-harmony`（独立仓库，bundle `cn.sinanbrowser.sinan.mobile`，API 26.0.0）
- ArkWeb 浏览器验证页已编码：地址栏 + Web 组件 + 底部导航（← ⟳ →，无协议输入转搜索），vp 单位、640vp 最大行宽（平板可读性）
- 本机工具链验证通过：DevEco 26.0.0 自带 hvigor + SDK(26.0.0.105) 编译产出 unsigned hap（9.7s 增量；CLI 构建需 `DEVECO_SDK_HOME=<DevEco>/sdk` + `<DevEco>/tools/node` PATH）
- **多标签已实现（c9e697b，12-09）**：标签条 pills（关闭/新建/无痕三键，12 上限，标题取 controller.getTitle()）；每标签一个 Web 实例全部保活——visibility 切换（⚠️ ArkUI 的 if 分支会销毁组件丢页面状态，不能用条件渲染）；@State 数组嵌套属性不深度观测 → 整体 slice() 替换刷新
- **会话隔离验证结论（H1 核心产出）**：SDK 26 声明核实——WebCookieManager/WebStorage/HTTP 认证凭据全部是 **static 进程级全局 API，无 profile/partition 数据隔离 API**。同进程内 Chrome profile 式隔离做不到，实例级分歧只有 `incognitoMode`（无痕：不落盘、关闭即清；multi-render 的 sharedToken 只是进程复用优化，不是数据分离）。**司南鸿蒙版"会话隔离"= 无痕标签（🕶 键），不是 Mac 版的多 profile**——真 profile 需多进程实例，代价不可接受（赛道内无人这么做）
- **H1 真机验收（2026-12-09 晚）**：用户 DevEco 自动签名（个人账号+真机，`signingConfigs` 由勾选自动生成写入）装机成功，结论"基本还可以"——多标签保状态/无痕标签/底栏导航可用。途中修复两件：地址栏启发式（首版"无协议一律搜索"把 aliyun.com 送进百度 → 改为域名样补 https:// 直航、含空格/CJK 才搜索，6d0a191）；自动签名登录态要在 Project Structure 对话框内确认（右上角头像登录不传导，勾选框置灰时重启 DevEco）。**H1 收口，进 H2（侧栏式 UI + 命令栏 + 历史，无 AI）**；H2 起步 = 历史存储 + 地址栏聚焦列最近访问（设计目录 B 组 6933986a 雏形）

### 7.6 H2 第二轮（2026-12-11）：会话恢复 + 失败页（构建通过，待真机验收）
- **会话恢复**（设计目录 E 组 d4efdf26）：标签簿每次变化即落盘（`SessionStore`，preferences `sinan-session`），启动时恢复普通标签的 id / url / 标题与激活项；**无痕标签不落盘**（H1 隔离结论的延伸）。滚动位置不存（H3 再议）。系统回收应用不走 `aboutToDisappear`，所以落盘靠变化点而不是退出钩子。
- **加载失败页**（E 组 635490de / a7ed4664）：`onErrorReceive` 只认主文档失败（ERR_ABORTED 与子资源不算），错误码翻成人话（断网 / 域名解析 / 超时 / 证书…），原生覆盖层给出原因 + 网址 + 重试。重试按原网址 `loadUrl`——失败态下引擎停在自己的错误页上，`refresh()` 回不到页面；失败态不取标题、不入历史。
- ArkTS 坑（本轮新增）：接口类型的数组里放类实例，类必须 `implements` 该接口（arkts-no-structural-typing）；`WebResourceRequest` 取网址是 `getRequestUrl()`。SDK 26 另有 `onOverrideErrorPage`（API 20）可返回自定义错误页 HTML，未用——它是否保持原网址、能否 reload 未经真机验证。
- **待真机验收**：26abb17（断点自适应 + 搜索 sheet + 历史页 + 白屏修复）与本轮都只过了编译——12-11 手机未连接。验收点：重启后标签簿恢复、无痕标签重启后不出现、断网打开网页给出原因并可重试、⟳ 在失败页上能回到网页。

### 7.7 H2 第三轮（2026-12-11 下午）：三个基础缺口（构建通过，待真机验收）
- **页面开新窗口 → 新标签**：此前没开 `multiWindowAccess` 也没接 `onWindowNew`，所有 `target="_blank"` / `window.open` 的链接点了没反应（门户、网盘、GitHub、网页邮箱大量使用）。SDK 26 的回调名是 `onWindowNew`（不是旧文档里的 `onNewWindow`），**必须回话** `event.handler.setWebController(controller | null)`，否则页面渲染进程会一直等着。新标签不带初始网址（自带会和交接重复加载），继承无痕属性，到 12 个上限或非用户触发时回绝；`allowWindowOpenMethod(false)` 显式写死"仅用户触发的弹窗"（默认值取决于系统属性，各机不一）；页面调 `window.close()` 只关得掉它自己开的标签。
- **网页元素全屏**：此前视频全屏键无反应。`onFullScreenEnter` 收起标签条/地址栏/底栏（平板的左侧导航条一并收），横向视频锁横屏、竖向视频锁竖屏（多数手机开着旋转锁，不显式要方向只会竖着留黑边），状态栏与导航条隐藏；退出逐项还原，每步单独兜底（分屏/悬浮窗下系统会拒绝，不能让系统栏一直藏着）。
- **系统返回**：此前页面没有 `onBackPress`，返回手势不会让网页后退。顺序：退元素全屏 → 收 sheet → 网页后退 → 交给系统。
- ArkTS 坑（本轮新增）：现行沉浸 API 是 `setSpecificSystemBarEnabled('status' | 'navigationIndicator', …)`（API 11+），旧的 `setFullScreen` 已废弃；`FullScreenExitHandler` 是回调事件里带来的，留着给系统返回用。
- **待真机验收**（与 26abb17、bbdfea8 一起）：点 `target="_blank"` 链接开新标签且页面正常；无痕标签里开的仍是新无痕标签；第 13 个被挡住后原页面不卡死；视频全屏横屏、无黑边、返回手势退全屏且系统栏回来；返回手势让网页后退、收 sheet；重开会话后这些标签按普通标签恢复。

### 7.8 H2 第四轮（2026-12-17）：视口与字号自适应（构建通过，待真机验收）
背景是用户 12-15 的问题："手机的浏览器能不能自动适应手机的分辨率"。SDK 26 调研结论（12-15，web.d.ts 核实）分三层：
渲染密度是内核自动的，不用做；手机版布局靠 **UA 含 Mobile 字段 → `<meta name=viewport>` 生效**（metaViewport 默认开）；
桌面版网页任何手机浏览器都只能缩放与放大文字，做不成手机布局（Chrome/Safari 同）。

本轮四件事（都在 `Index.ets` 的 Web 组件链与 `EntryAbility`）：
- **metaViewport(true) / zoomAccess(true) 显式钉住**：默认值虽是开，写死自文档化，防默认漂移。
- **forceEnableZoom(true)**：网站用 viewport 禁掉双指缩放也允许缩放（手机浏览器的"始终允许缩放"无障碍惯例）。
- **字号跟随系统**（自动适应的正文部分）：EntryAbility 读 `config.fontSizeScale` 并在 `onConfigurationUpdate`
  里持续跟进（经 AppStorage 的 `webTextZoom` 下发），Web 组件 `.textZoomRatio(scale×100)`——系统字号调大，
  网页正文跟着变大；ArkUI 的界面本身已按 fp 自动缩放，这一步让页面不再例外。
- **UA 探针**：`onControllerAttached` 打一次 `getUserAgent()` 进 hilog——真机验收时确认默认 UA 含 Mobile
  （决定 viewport 是否生效的那个开关），也为后续"按站点电脑版 UA"开关拿基准串。

ArkTS 坑（本轮新增）：`@StorageProp('webTextZoom')` 让 AppStorage 的变更自动重放属性；`getUserAgent()` 在
controller 未附着时会抛，探针要 try/catch。

**待真机验收**（与 7.6/7.7 的清单一起）：①UA 探针日志含 `Mobile`；②系统设置调大字号 → 网页正文变大（返回
桌面再回来也保持）；③被 viewport 禁缩放的网站双指仍可缩放；④带 viewport 的手机版网站铺满屏宽不留白边；
⑤无痕标签同样生效。后续（真机过后再做）：按站点"电脑版 UA"开关（preferences 存 host→UA 模式，长按菜单出
口）。

### 7.9 H2 第五轮（2026-12-17）：按站点"电脑版 UA"（构建通过，待真机验收）
- **存储**：`UaModeStore`（preferences `sinan-ua`，host 集合 JSON，同历史/会话写法）；集合里没有的 host = 手机版。
- **应用**：Web 组件 `.onLoadIntercept`——每个请求前按 host 应用一次（host 变了才 set，TabItem.uaHost 去重）；
  默认 UA 串在首个标签 `onControllerAttached` 时捕获一次，电脑版串由它变形（Phone→PC、去 Mobile），SDK 换
  UA 不用改代码。
- **入口**：长按地址栏（`bindContextMenu` 长按触发，`contextMenu` 不在 TextInputAttribute 上——编译器实测），
  菜单项文字按当前 host 状态显示"以电脑版打开此网站 / 切回手机版网页"，点击即以新 UA 重载本页。
- ArkTS 坑（本轮新增）：`OnLoadInterceptEvent` 的字段是 **data**（不是 docs 里旧示例的 request）；通用属性
  `bindContextMenu` 可以链在 TextInput 上，`contextMenu` 不行。
- **待真机验收**（与 7.6–7.8 一起）：长按地址栏出菜单；切换后本页以电脑版重载（UA 探针可证）；收藏的
  桌面后台站（网盘/门户）不再被丢到手机版；切回手机版同样立即生效；重启应用后按站点记忆仍在；无痕标签
  同样可用。

### 7.10 H2 第五轮的真机反馈与修复（2026-12-18，修复未复验）
你在真机上用过第五轮，反馈两条 bug、一条意图澄清，修复在 `63bca3b`：
- **"只有百度能打开"**：UA 应用原本在 `onLoadIntercept` 里调 `setCustomUserAgent`——请求管线中途换 UA 会掐掉对新域名的首个请求
  （"老站照常、新站打不开"）。拦截器改为只读（记下待切换的 host），UA 只在安全点应用：输入导航 `loadUrl` 之前、
  首个 controller 附着时、菜单切换时。
- **"前往"按钮出现两个**：第五轮编辑时地址行留了一行重复的 Button，已删。
- **意图澄清**：电脑版 UA 是按站点的**自选工具**（网盘/后台强制桌面版时用），默认处处是手机版——页面自适应
  靠 Mobile UA + viewport + 系统字号 + 强制缩放，已经覆盖。
⚠️ 这次修复本身**没有在真机上复验**，是下一次插线的第一项。

### 7.11 H2 第六轮（2026-12-21）：页面能力缺口（`d1055ad`，构建通过，待真机验收）
按代码盘出来的缺口——这些 Web 回调此前一个都没接，网页相应功能"点了没反应"。全部以本机 SDK 的 d.ts 为准核对过签名：
- **网页对话框**：`alert` / `confirm` / `onbeforeunload` 用系统 `showAlertDialog`，`prompt` 用带输入框的
  `@CustomDialog`；用户的选择经 `JsResult` 应答，且一个 `JsResult` 只应答一次（按钮、遮罩、返回键可能先后都来）。
- **上传**：只收图片/视频的 `<input accept>` 走图库（`photoAccessHelper.PhotoViewPicker`），其余走
  `DocumentViewPicker`；`FileSaveMode` 走保存面板。
- **下载**：API 11 起的委托模型——`onDownloadStart` 里 `controller.startDownload(url)`，
  `WebDownloadDelegate.onBeforeDownload` 里 `item.start(沙盒路径)`。**公共下载目录要受限权限，普通应用拿不到**，
  所以先落应用沙盒，随即弹系统"保存"面板选转存位置；面板里取消 = 取消下载；小文件比用户点得快的情况有补做。
  委托是进程级的，在**首个标签的 `onControllerAttached`** 里设（见下面的启动崩溃）。
- **摄像头 / 麦克风**：`onPermissionRequest` 的文档写明应用必须自己声明这两个权限（已加进 `module.json5`，
  连同定位的 `APPROXIMATELY_LOCATION` / `LOCATION` 与三语言的理由文案）；系统授权过了才 `grant`，其它资源一律 `deny`。
- **定位**：独立的 `onGeolocationShow`；系统授权过了才答复允许，决定不存进系统（应用没有撤回入口，存了反而收不回）。
- **mailto: / tel: / 各家 App 的 scheme**：`onLoadIntercept` 里交给 `openLink`；**只有 `isRequestGesture()` 为真的
  才真的唤起**，页面脚本自己跳 scheme（国内站点常见的"自动唤起 App"）静默拦下。
- **证书错误**（探针项）：`onSslErrorEvent` 主文档弹"返回 / 继续访问"，子资源一律取消；日志只记域名。
- **第一个测试**：`scripts/pure-check.mjs` 把 `Index.ets` 里 `[pure-begin] … [pure-end]` 的纯函数抽出来，用 DevEco
  自带的 TypeScript 转译后在本机跑断言（34 项）。一上来就抓到真 bug：`accept="image/*"` 被判成"不是媒体"。
  `DEVECO_SDK_HOME=<DevEco>/sdk <DevEco>/tools/node/bin/node scripts/pure-check.mjs`
- ArkTS 坑（本轮新增）：没有 `TextEncoder`；`Permissions` / `PermissionRequestResult` 是 `@kit.AbilityKit` 的**具名**
  导出，不是 `abilityAccessCtrl` 命名空间的成员；tokenID 在 `BundleInfo.signatureInfo.appId`，取时要带
  `GET_BUNDLE_INFO_WITH_SIGNATURE_INFO`；`photoAccessHelper.PhotoViewPicker` 构造函数**不收参数**，`file.picker` 里的
  同名类已弃用；文件选择模式是 `FileSelectorMode.FileOpenMultipleMode`（不是 `MULTIPLE`）。

**真机：启动即崩（12-21 中午，`d1055ad` 装上后）**——两次 `cppcrash`（12:34:42 / 12:38:02），栈顶
`WebDownloader_SetDownloadBeforeStart` ← `WebDownloadManager::RegisterDownloadCallback` ← `NapiWebDownloadManager::JS_SetDownloadDelegate`，
前一行日志 `LoadNWebSDK: web engine is nullptr`。根因：原实现在 `aboutToAppear` 里先设了一次下载委托，而**网页引擎到第一个
Web 组件附着时才加载**；在那之前任何 `webview.*` 静态调用都是在空引擎上取函数指针，`not found` 后直接 SIGSEGV——
原生崩溃，`try/catch` 接不住，ArkTS 编译器和 hvigor 都不报。修（`67d6d9b`）：去掉 `aboutToAppear` 的调用，只在
`onControllerAttached` 里设，带置位守卫。**规则：首个 Web 附着之前不碰 `webview.*`**（`WebDownloadManager`、
`webview.WebviewController.setWebDebuggingAccess` 之类都算）。
**连带教训（流程）**：当时我按 `aa start` 返回的 "start ability successfully" 报了"应用启动成功"，实际把用户能用的
旧包换成了启动即崩的包。`scripts/device.sh install` 现在启动后自动核对三样——任务在 AbilityManager 栈里、hilog 里
出现新的 `web UA` 探针行、FaultLogger 里没有该包的新崩溃日志——分别报 `RUNNING` / `CRASHED`（附原因和栈顶）/ `NOT CONFIRMED`；
锁屏时系统拒绝启动（开发者模式下不能自动解锁，`Error Code:10106102`），报 `LAUNCH REFUSED`，不算装好。
崩溃日志的读法：`hdc shell "hidumper -s 1201 -a '-p Faultlogger -l'"` 列表，`-f <文件名>` 看内容。

## 九、现状盘点与路线（2026-12-21 重订）

### 9.1 盘点（以代码为准，`~/Projects/sinan-harmony` @ 63bca3b，约 1475 行 ArkTS）

| 设计目录组 / 能力 | 状态 |
|---|---|
| 多标签（12 上限，保活）、无痕、底栏导航、地址栏启发式 | ✅ 真机验过（H1，12-09） |
| 应用图标、会话恢复、UA 基本能打开 | ✅ 真机验过（12-18 你实测） |
| 断点自适应 + 搜索 sheet + 历史页（26abb17） | 🔶 只过编译 |
| 会话恢复落盘 + 失败页（bbdfea8） | 🔶 只过编译 |
| 开新窗口→新标签、元素全屏、系统返回（7aa0902） | 🔶 只过编译 |
| 视口/字号自适应（1de6d3a）、按站点电脑版 UA（e404b19） | 🔶 只过编译 |
| 12-18 的两项真机 bug 修复（63bca3b） | 🔶 **修复未复验** |
| 页面能力：JS 对话框、文件上传、下载、摄像头/麦克风/定位授权、mailto/tel 链接、证书错误 | 🔶 只过编译（第 6 轮 `d1055ad`） |
| 收藏夹 | ❌ 未做（0 行） |
| 页内查找、长按链接菜单、滚动位置恢复 | ❌ 未做 |
| A 组底栏手势、B 组 sheet 拖拽手感 | ❌ 未做（计划里"最先复刻"，实际被基础缺口排在前面） |
| G 组内容拦截 | ❌ 未做；`setCustomDnsRule` 在本机 SDK 里**不存在**，只能走 `onInterceptRequest`，先做性能探针再定 |
| H3 翻译/摘要（个人开发者路线：用户自己的云服务）、H4 端侧模型 | ❌ 未开始（按里程碑排在 H2 之后；H3 的形态见 §八.3 的 12-21 修订） |

**工程债**：`Index.ets` 1700 行单体（第 6 轮加了 570 行，拆分更紧迫）；测试只有纯函数块（`scripts/pure-check.mjs`）；
`getContext` 已弃用（14 处，随拆分一并换成 `this.getUIContext().getHostContext()`）。

### 9.2 路线

**H2 的收口线**（建议定义，替代原先意向性的"侧栏式 UI + 命令栏 + 历史"）：**你能把它当主力浏览器连用一周**。达到条件 =
页面能力缺口补齐 + 收藏夹 + 上表 🔶 全部转 ✅。

| 轮次 | 内容 | 需要真机？ |
|---|---|---|
| ~~6~~ | 页面能力缺口：JS 对话框、文件上传、下载、授权请求、mailto/tel 链接；证书错误 | 已做（`d1055ad`，待真机） |
| ~~清理~~ | `.hvigor` 出库；真机清单合并成一份 | 已做 |
| 真机清单 | 9.3 的 15 项，插线后一次验完 | **是** |
| 7 | 收藏夹（存储 + 搜索 sheet 入口）；`Index.ets` 按"视图/模型/网页控制"拆分（随拆分换掉弃用的 `getContext`） | 清单过半后 |
| 8 | 手感：A 组底栏唤回/快切、B 组 sheet 拖拽；页内查找、长按链接菜单 | 是（手感项只能你验） |
| 9 | 内容拦截（先探针 `onInterceptRequest` 每页请求回调的开销）；滚动位置恢复 | 是 |
| H3 | 翻译/摘要走用户自己的云服务（OpenAI 兼容接口，同 Mac 版 Max provider）；本机 SDK 没有系统级翻译/摘要接口 | 是 |

节奏不变：鸿蒙版落后 Mac 版一个稳定期；每轮"构建通过 → 真机清单 → 再下一轮"，不堆积 🔶。

### 9.3 真机清单（插线后一次验完；我可以用 hdc 装 hap、跑自动化部分，手感项你来点）

装包与看探针日志：`DEVECO_SDK_HOME=<DevEco>/sdk scripts/device.sh install`（覆盖安装，数据保留，启动后自动核对
"任务在栈 / UA 探针出现 / 没有新崩溃日志"才报 `RUNNING`；锁屏时报 `LAUNCH REFUSED`，先解锁再跑）、
`scripts/device.sh log`（`testTag` 下的 UA 探针、ssl error）。装机会打断手机上正在用的应用，所以只在你在场时跑。
第 0 项（应用启动不崩）已经并进 `install` / `start` 的核对里——12-21 的启动崩溃就是这么漏过去的。
**清单页**（12-21 建，`sinan-harmony` `f7cbbef`；手机侧还没验，建完时手机已拔线）：`scripts/device.sh serve` 在 Mac 上起
本地测试站点（`scripts/checklist/serve.py`）并做 USB 反向端口转发，手机浏览器开 `http://127.0.0.1:8787/`，不出网。
第 6 / 7 / 11 / 13 / 14 / 15 项要的页面都在上面：对话框、带表单页、四种上传、三种下载（秒完 / 40 MB 约 20 s / 中文名带
空格）、摄像头 + 麦克风、定位、mailto / tel / 未知 scheme、"自动唤起 App"页、`target="_blank"` ×13、ffmpeg 现生成的
20 秒视频、禁缩放页、自签证书 `https://127.0.0.1:8443/`。结果写进页面标题，`uitest dumpLayout` 就能读，不必截图。
`serve stop` 收尾。

1. **63bca3b**：连续打开三个没访问过的新站，都能加载（"只有百度能打开"已消失）
2. 地址栏只有一个"前往"按钮
3. 断网打开网页 → 原生失败页给出原因 → 恢复网络后点重试能回到网页；⟳ 也能回去
4. 重启应用 → 普通标签簿恢复（地址、标题、激活项）；无痕标签不出现
5. 平板/折叠屏：md、lg 档下布局可用（手机上跳过）
6. 点 `target="_blank"` 链接 → 开新标签且页面正常；无痕里开的仍是无痕；第 13 个被挡后原页面不卡死
7. 视频全屏：横屏、无黑边；返回手势退全屏后系统栏回来
8. 返回手势：先退全屏 → 收 sheet → 网页后退 → 回桌面
9. hilog 的 UA 探针含 `Mobile`
10. 系统字号调大 → 网页正文跟着大（回桌面再回来仍保持）
11. 被 viewport 禁缩放的站点双指仍可缩放；手机版站点铺满屏宽
12. 长按地址栏出菜单 → 本页以电脑版重载 → 切回手机版立即生效；重启后按站点记忆仍在
13. 第 6 轮：网页里 `alert` / `confirm` 弹得出、能点（标题是来源站点）；带表单的页面离开时问一次；上传按钮能选文件
    （相册里的图、文件 App 里的文档各试一次）；点下载链接 → 弹系统"保存"面板 → 选位置 → 提示"已保存"、文件 App 里看得到；
    面板里取消 → 没有残留；视频通话站点弹系统摄像头/麦克风授权框
14. 第 6 轮：`mailto:` / `tel:` 链接唤起邮件/拨号，而不是失败页；地图站点弹定位授权框后能定位；
    会"自动唤起 App"的站点不弹系统的打开确认
15. 第 6 轮：自签证书站点弹"证书无效"对话框，"返回"停在原处、"继续访问"能打开（hilog `web ssl error` 有记录）

### 9.3.1 首轮真机结果（12-21 晚；自动化跑到一半停下——手机主人在用手机）

**已过（自动化证据）**：
- 0 启动不崩：修复包 `67d6d9b` 经 `device.sh start` 核对 `RUNNING`（任务在栈、UA 探针出现、无新崩溃日志）。
- 2 只有一个「前往」；9 UA 含 `Mobile`（`Mozilla/5.0 (Phone; OpenHarmony 7.0) … Chrome/144.0.0.0 … ArkWeb/7.0.0.114 Mobile`）。
- 11 的后半：手机版页面铺满屏宽（清单页横条 1248 / 1320 px）；4 的前半：强停重启后原标签恢复。标签标题随导航更新。
- 清单站点经 USB 反向转发可加载（`http://127.0.0.1` 明文也能开）；点地址栏出搜索 sheet 与最近历史。

**新发现，已改、未真机核对**（`4291b68`，构建过）：
- 点地址栏光标落在点击处、不全选——输入的字插进了旧网址中间 → 聚焦后全选（延后 60 ms，避开同一次点击落光标）。
- 标签条右上的「+」「🕶」自多标签那轮（`c9e697b`）起一直是**空圆**（截图为证）→ `padding(0)`（推测是 Button
  默认左右内边距把文字挤出去）。

**没跑**：清单其余各项（3、5–8、10、12–15，4 的无痕半项）。
**驱动方法**（已验证可用）：`uitest uiInput click / inputText / keyEvent`（Ctrl+A = `2072 2017`、退格 `2055`、
回车 `2054`）+ `dumpLayout` 读文字节点；键盘弹起要等约 1.5 s 再发按键。**手机主人在用时不驱动**——hilog 里
`osfingersense` 的触摸分类和 `minimizeAllScene gesture into home` 能分辨真手指与注入事件。

### 9.4 等你定的三件事（不阻塞今天的第 6 轮）

- ~~H0 进展~~（12-21 已答：个人开发者）→ 留下的不确定性是**上架**：个人账号能不能过浏览器类目审核未知。
  不过审也不影响自用（真机调试签名）；届时再决定要不要换赛道名目或走企业主体。
- **内容拦截**要不要进 H2：它是"干净"的支柱，但每个请求都过一次回调，值不值得要先测。
- **第 7 轮先收藏夹还是先手势**：我的建议是先收藏夹（没有它当不了主力），手势放第 8 轮。
