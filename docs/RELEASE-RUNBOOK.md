# 发布执行清单（Release Runbook）—— 司南

> 来源：v0.3.00 首次发布过程踩过的每一个坑（2026-11-17 ~ 11-19）。
> **每次发布从上往下执行；每条后面括号里是当初踩坑的记录。**
> 上游自己的发布核对表在 [RELEASE-CHECKLIST.md](RELEASE-CHECKLIST.md)，与本清单互补。

## 0. 环境检查

- [ ] `git push fork` 直连试一次；失败立刻换 `git -c http.proxy=http://127.0.0.1:7890 push fork …`。两次失败别硬试，切换代理开/关换线路（11-19：直连与代理交替故障）
- [ ] 大文件下载（CEF/模型）用**8 段并行 Range**：`redirect_url` 拿签名链接 → 8 条 `curl -r` 并发 → `cat` 拼接 → `tar -tjf` 校验。单连接只有 ~50KB/s（142MB 要 47 分钟），并行约 1 分钟（11-17 实测：单连最差 3KB/s）
- [ ] 中途重启过机器的话 `/tmp` 会被清空——临时脚本用完即移入仓库，或按 OBS-5 的记录重建

## 1. 构建前

- [ ] **版本号三处一致**：`CRA_VERSION`、RELEASE-NOTES 文件名与正文、git tag
- [ ] **`CRA_RELEASE=1` 必须带上**——不带会删掉 SUFeedURL，用户拿到的包完全没有自动更新（v0.3.00 差点中招，11-19 发现）
- [ ] 跨架构构建带齐环境变量：`CRA_ARCH=arm64 CRA_LLAMA_BUILD=$PWD/vendor/llama.cpp/build-arm64 CRA_WHISPER_BUILD=$PWD/vendor/whisper.cpp/build-arm64`（arm64 静态库需先交叉编译：`-DCMAKE_OSX_ARCHITECTURES=arm64 -DGGML_NATIVE=OFF`）
- [ ] 构建后核对 Info.plist 三样：版本号、SUFeedURL（指向 `jerry699/sinan-browser`）、CFBundleDisplayName=司南浏览器
- [ ] `grep -nE '(crabrowser|VictorKildahl)' scripts/build.sh scripts/appcast.sh scripts/release.sh scripts/delta-bases.sh` 应无结果（曾把 Intel 更新源指到上游 appcast——用户会升级成上游 Cra，11-19 抓出的大雷；12-26 合并又从上游带回一次。上游仓库已改名 crabrowser/cra，只搜 VictorKildahl 会漏检）

## 2. 图标与品牌资源

- [ ] 新图标放进 **`resources/AppIcon.icns`**（build.sh 实际拷贝的路径；放 resources/app-icons/ 子目录不生效——0.2.02 踩坑，靠安装包与源文件的 sha256 对比抓出）
- [ ] AppIconManager 的用户选择（UserDefaults `appIcon`）会在每次启动覆盖 bundle 图标——验证新图标前 `defaults delete dk.kildahl.cra appIcon`
- [ ] 图标缓存三层全清：`rm -rf /private/var/folders/*/…/C/com.apple.iconservices` + `killall Dock Finder` + `lsregister -f` + `touch` 应用包
- [ ] **Spotlight 元数据跟随 bundle 文件名**——plist 改名不够，应用文件必须叫 司南.app（Launchpad/Dock 名称顽固时 force-with-lease 推 main 重建索引）

## 3. 打包与资产

- [ ] **发布资产一律 ASCII 文件名**（`Sinan-Intel.zip` 等）。gh CLI 会把中文文件名损坏成 `default.zip`，全站 404（v0.3.00 首传踩坑，删除重传）
- [ ] 主页/README 的下载链接与发布资产名**逐字一致**——改名后同步改 gh-pages 的 index.html（11-19 踩坑，主页链接 404）
- [ ] `scripts/package.sh` 产物名已对齐（司南→Sinan）；跨架构两轮打包后 **SHA256SUMS.txt 必须重算**
- [ ] 清掉 dist/ 里历史命名残留（Cra*.zip 等旧文件会混进校验和）
- [ ] 安装到 /Applications 用 `ditto` 不用 `cp -R`——进程未退净时 cp 批量 "Operation not permitted"（11-18 踩坑）；先 `pkill -9` 并确认 `pgrep` 清零
- [ ] dist/ 里 appcast 的 `sparkle:version` 必须大于已发布版本（CFBundleVersion 时间戳天然递增，但要核对）

## 4. 签名与更新源

- [ ] **发版用固定自签证书（12-27 起，用户已批准）**：`build.sh` 在 `CRA_RELEASE=1` 且钥匙串有 "Sinan Local Signing" 时默认用它——防火墙按证书锚定身份认应用，用户首装允许一次后跨更新不再弹。ad-hoc 的指纹每次构建都变，用户每次升级都被防火墙重新审问一遍（12-26 用户反馈"不要再弹了"）。换新证书（2036 到期或提前滚动）会让用户再弹最后一轮，属预期。**构建输出若出现 "WARNING: release without the Sinan Local Signing certificate" 必须停下查明**——那意味着用户拿到的包每次更新都弹。
- [ ] **升级到证书签名版的老用户（0.3.12 ad-hoc → 0.3.13）会最后弹一轮**（身份切换），发行说明里写一句"首次更新会问一次网络权限，允许后不再问"。Engine 升级若改变 helper 的 bundle 标识符也会各弹一次。
- [ ] **CloudKit 权利（12-28 决定）**：签名用自签证书（无 Apple 团队）→ 发版必须带
  `CRA_SKIP_ENTITLEMENTS="自签证书发布：无 Apple 开发者账号则无法携带 CloudKit 权利；与 0.3.12 ad-hoc 行为一致，iCloud 同步在正式版保持关闭"`。
  这是长期状态不是临时绕过——Developer ID + profile 到位那天删掉此行并恢复权利，iCloud 同步在正式版启用。
- [ ] **签名账户是 `cra-fork`**（不是默认 cra）：`SPARKLE_ACCOUNT=cra-fork scripts/appcast.sh …`。参数缺失会静默写出旧 appcast——生成后 grep 核对内容版本号（11-19 踩坑）
- [ ] appcast.sh 的 URL 默认已指向 sinan-browser；**任何 CRA_UPDATE_URL 覆盖都不得指向上游**（v0.3.00 前把 Intel SUFeedURL 指到上游 appcast——用户会升级成上游 Cra）
- [ ] 双架构 appcast 分开生成：Intel 走 `appcast-intel.xml`（build.sh 给 x86_64 设置的通道），ARM 走 `appcast.xml`
- [ ] 发布资产 8 件套：两 zip、两 dmg、两 appcast、SHA256SUMS.txt、RELEASE-NOTES

## 5. 发布与发布后

- [ ] `gh release create` 后 `gh release view` 核对资产名与大小
- [ ] 发布后 30 分钟验证 `releases/latest/download/<资产名>` 302→200（11-19：主页链接 404 教训）
- [ ] 旧用户从 Cra.app 原地升级：文件名保持 Cra.app 属正常——发布说明保留「手动重装换名」提示
- [ ] 数据目录迁移（Cra→司南）失败时回退旧目录并记日志——发布后第一天关注 cra.log 的 `migrated` 行
- [ ] 大版本发布后 48 小时盯 Issues 和模型下载失败反馈（新手第一坎：设置 ▸ Max 下载）

## 6. 本机调试注意

- [ ] 覆盖安装：`pkill -9` 清零进程后用 `ditto`
- [ ] Launchpad 名称顽固：`defaults write com.apple.dock ResetLaunchPadFolders -bool true; killall Dock`
- [ ] 非 release 构建没有 SUFeedURL 键属正常（dev 不自动更新）
- [ ] `log show` 谓词查询在本机经常返回 0 行——诊断走 CDP 抓包（`--remote-debugging-port=9222`）或 cra.log；CDP 事件名是 `requestWillBeSentExtraInfo`（参数 `requestId`，不是 associatedRequestId）
- [ ] `NSLog` 写 stderr + 统一日志，**不写 cra.log**；stderr 要重定向到文件才有据可查

## 7. 面向国内用户的已知边界（写进发布说明）

- [ ] 阿里系站点不要叠加 uBlock 等第三方拦截器（规则会拦支付风控脚本，毒化设备档案 → 拒单）；内置拦截器已做支付豁免
- [ ] huggingface 直连不可达属正常（自动降级 ModelScope/镜像）
- [ ] GitHub Releases 在国内时通时不通——Gitee 镜像上线后加进下载渠道

## 8. 0.3.03 双架构发布步骤（2026-11-22，Chromium 159 首发）

两个已验证的 app 直接重打包，**不重新构建**（用户验收的就是这两个二进制）：

```bash
# ① Intel（build/司南.app，本机已装已验证）
scripts/package.sh build/司南.app                 # → build/dist/司南-Intel.zip/.dmg
# ② arm64（build/arm64/司南.app，结构已验证、无实机测试）
scripts/package.sh build/arm64/司南.app           # → build/dist/司南.zip/.dmg

# ③ ASCII 改名（gh CLI 损坏中文名，见 §3）
cd build/dist && mv 司南-Intel.zip Sinan-Intel.zip && mv 司南-Intel.dmg Sinan-Intel.dmg
mv 司南.zip Sinan.zip && mv 司南.dmg Sinan.dmg && cd ../..

# ④ 双 appcast（签名账户 cra-fork；enclosure URL 与资产名逐字一致）
CRA_UPDATE_URL="https://github.com/jerry699/sinan-browser/releases/download/v0.3.03/Sinan-Intel.zip" \
  SPARKLE_ACCOUNT=cra-fork scripts/appcast.sh build/dist/Sinan-Intel.zip build/司南.app
CRA_UPDATE_URL="https://github.com/jerry699/sinan-browser/releases/download/v0.3.03/Sinan.zip" \
  SPARKLE_ACCOUNT=cra-fork scripts/appcast.sh build/dist/Sinan.zip build/arm64/司南.app
# → appcast-intel.xml（Intel 通道）+ appcast.xml（ARM 通道），grep 核对版本与 URL

# ⑤ SHA256SUMS 重算（两轮打包后）
cd build/dist && shasum -a 256 Sinan-*.zip Sinan-*.dmg appcast*.xml > SHA256SUMS.txt && cd ../..

# ⑥ 发布（8 资产：两 zip、两 dmg、两 appcast、SHA256SUMS、RELEASE-NOTES）
gh release create v0.3.03 --repo jerry699/sinan-browser --title "v0.3.03" \
  --notes-file docs/RELEASE-NOTES-0.3.03.md \
  build/dist/Sinan-Intel.zip build/dist/Sinan-Intel.dmg \
  build/dist/Sinan.zip build/dist/Sinan.dmg \
  build/dist/appcast-intel.xml build/dist/appcast.xml \
  build/dist/SHA256SUMS.txt

# ⑦ 验证 302→200（§5）
```

- [ ] **arm64 无实机测试**：发布说明标注「Apple Silicon 版为首次构建，反馈问题请开 Issue」
- [ ] 本机安装的是 Intel 版——发布后 Sparkle 从 appcast-intel.xml 收到的是同一版本（0.3.03），确认 up-to-date 不误升


## 9. 性能守则：流畅度是浏览的第一位（2026-11-30 铁律）

> 用户原话："随着合并代码和自行开发的量增大，我们的逻辑和环节都会变得复杂。这点在设计程序
> 和优化程序时必须加以考虑和优化。流畅度是浏览的第一位。不能因为好的功能丧失了基本的流畅。"

新功能/新合并落地前必答四问：

1. **这段代码跑在哪个线程？** 后台维护类（索引、嵌入、整理、同步、写盘）一律不进主线程。
   `DispatchQueue.global(qos: .utility)` / actor / 后台 Task 是默认位。
2. **每多久跑一次？数据量多大？** 周期任务必须带冷却（cooldown）+ 水位（变化才跑）+ 限批
   （每轮上限）。反面教材：嵌入无限重建循环——textVersion 随每次浏览 bump，重建永远追不平，
   882 条/轮烧 3.5 核（61ecae94 修复）。
3. **按 O(N²) 审视每键/每 tick 路径**。历史 1241 条、语义索引 1156 文档是当前量级，会继续涨；
   每键敲下的代码路径里不得出现线性扫（`first(where:)` 套循环）——用预建字典。
4. **合并与功能落地后抓一次主线程**：`sample 司南 5 -file /tmp/s.txt`，tick 链
   （ChinaFeatures/EmbeddingService/TidyTabs）出现在主线程栈里即黄灯，立即处理。

案例全套：`git show 61ecae94`（打字卡顿两层根因）。
