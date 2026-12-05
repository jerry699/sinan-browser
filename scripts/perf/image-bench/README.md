# 图片基准（动图 / 大图加载与播放）

司南（fork）排查「微博大图/动图显示慢」用的一组小工具，2026-12-05。全部走 Chrome DevTools Protocol，
对隔离实例做同条件对比（官方 Chrome 作参照）。

| 文件 | 用途 |
|---|---|
| `gen.py` | 从一张真实照片生成 GIF / WebP 动图样本（480×640，40 帧） |
| `serve.py` | 本地静态服务器 + `POST /result` 结果落盘 |
| `bench.html` | 解码耗时（`createImageBitmap` / `ImageDecoder`）、播放帧率、长任务 |
| `view.html` | 导航后显示真实大图并记录掉帧 |
| `cdp.py` | 无依赖的 CDP 客户端：`bench` / `navtiming2` / `open` / `closetag` / `call` |
| `navbench.sh` | 一次导航 + 进程 CPU 采样 |
| `video.html` | 微博式「动图」（自动循环播放的静音 MP4）：加载、起播到首帧、播放帧率 |
| `trace.py` | 在**已打开的真实页面**里挂一个被动记录器：点击 → 图片/视频出现的时间线（请求、首字节、首帧、主线程长任务） |
| `gpu.py` | 读取引擎的 GPU / ANGLE 配置 |

`cdp.py bench` 从结果目录读页面交回的 JSON（应用会把新标签页换一个调试目标，盯着原来的目标不可靠）。
`serve.py` 支持字节范围请求（`<video>` 需要）。

启动隔离实例（不碰正在使用的配置）：

    CRA_DATA_DIR=/tmp/sinan-profile "/Applications/司南.app/Contents/MacOS/司南" --remote-debugging-port=9334
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --user-data-dir=/tmp/chrome-profile --remote-debugging-port=9333

基线结论（旧引擎 159.0.8154.45 对 Chrome 158，2026-12-05）：12MP JPEG 解码 110–125 ms、GIF 2.5–3.4 ms/帧、
WebP 6 ms/帧、播放 60 fps、视频（H.264 MP4）加载 37 ms / 首帧 1–30 ms / 32 fps、微博图床网络分段、
GPU（ANGLE Metal）——**全部持平**。即引擎在隔离环境下不是瓶颈；用户在真实微博页面感到的慢要在真实会话里录：

    司南带调试端口重启后，在该页面打开时：python3 scripts/perf/image-bench/trace.py 9336 weibo.com 40，然后点一次缩略图。

冷启动主线程采样：`scripts/perf/launch-sample.sh [app] [秒]`。
