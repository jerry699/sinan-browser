# macOS 12 门槛下探 · 调研结论（2026-12-01）

> 目标：司南在 macOS 12 (Monterey) Intel Mac 上可用。用户原话："进一步降低司南在 Intel Mac
> 上的门槛，让至少 macOS 12 以上是可用的。" 本文是决策依据，非实施文档。

## 一、现状基线

| 项 | 现值 | macOS 12 要求 | 差距 |
|---|---|---|---|
| 部署目标 | macOS 14.0（Package.swift / 两个 vendor 脚本） | 12.0 | **2 个大版本** |
| @Observable（Observation 框架） | 41 个文件、58 处 import | macOS 14+ 专有，12 无此框架 | **最大硬门槛** |
| Sparkle 2 | 要求 macOS 10.13+（无碍） | — | ✓ |
| CraInferenceHelper / llama.cpp | TARGET=14.0 可调 | 12 可跑（Metal 需 12+） | 只改 TARGET |
| ArkWeb 对照（鸿蒙侧） | 系统内核 M114-M144 | — | 不适用 |

## 二、结论：macOS 12 可行，但必须走"双轨编译"

@Observable 是 **编译期硬依赖**，41 个文件无法逐点 backport（改 ObservableObject/
@Published 是每文件结构级重写，等于回滚半年的状态管理架构）。可行路径：

### 路线 A：双轨（推荐）
- **main 保持 macOS 14**（现架构零动）
- **release-m12 分支**：Observation 层替换为兼容层（自写轻量 ObservableObject 桥或
  swift-backport 库），一次分叉、按月从 main 摘樱桃
- 成本：兼容层 ~3-5 天 + 每月维护半天；Intel 老机用户即时受益

### 路线 B：全量降 12（不推荐）
- 41 文件重写 + 每次上游合并都要重做映射——合并成本永久翻倍
- 除非 macOS 14 用户占比证明很小（待数据），否则不值

### 决策点（需用户拍板）
1. 接受"双轨分叉"的长期维护成本吗？
2. 兼容层自写（可控，~3-5 天）还是引第三方 backport 库（快但多个依赖）？
3. 首个 m12 版本跟随 0.3.x 还是独立 0.3-m12 通道（Sparkle 双 appcast 已具备能力）？

## 三、连带工作（走路线 A 时）
- vendor 脚本 TARGET=12.0 + CraInferenceHelper 重验（Metal API 在 12 的行为）
- 小模型档：0.5B Q4（~400MB）作为 macOS 12/8GB 机的默认档（2B 太重）——模型目录加档位判断
- CI 加 m12 job（部署目标编译验证，不必真机）
- 冒烟清单：Sparkle 升级链在 12 的全流程（老机用户唯一升级入口）

## 四、时机建议
12 月中旬做兼容层 spike（验证 @Observable→桥的可行性与工作量实数），
0.4.x 窗口发首个 m12 版。当前 0.3.05 先不动。
