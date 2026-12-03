# 验收清单
1. `make check`：检查 macOS SDK 编译、单测、签名。
2. `make run`：检查仅一组交通灯，标题栏与工具栏同一行，深浅主题下无额外灰条。
3. Finder 打开 JPEG、PNG、HEIC、WebP、AVIF、RAW、GIF；记录系统版本、格式、错误。
4. 含 10000 张文件的目录：连续切换、排序、网格滚动、切换目录、增删改文件。
5. Retina 1:1、旋转、翻转、双击、滚轮、捏合、大图缩放、两个窗口互不干扰。
6. GIF/APNG：帧顺序、暂停、切换图片时停止、播放速度和导出。
7. 使用临时文件测试重命名、复制、移动、废纸篓、导出，确认原始文件不被覆盖。
8. Instruments 测量启动、解码、内存和帧率。当前无实测性能数据。

## 1.2 专项验收
- 两个窗口打开同一文件，使用 Instruments Points of Interest 查看 ImageDecode 区间是否减少。
- 连续按方向键、快速切换文件夹，确认无过期图片覆盖。
- Finder 中新增、删除、重命名文件，检查约 350ms 合并后列表刷新；原地修改等待补充扫描。
- 循环播放 GIF，查看内存是否趋稳；缓存预算不是进程内存上限。
- 在同一机器、同一文件集对比 1.1/1.2 的冷启动、翻页延迟和峰值内存。

## 1.2.1 生命周期验收（macOS）
- 单窗口：红色按钮或 Command-W 后检查进程退出。
- 双窗口：关闭第一个不退出，关闭最后一个退出。
- 最小化不退出；浏览最后一张不退出。
- 设置中关闭自动退出后，关闭所有窗口仍驻留；重新开启后恢复默认行为。
- 设置窗口与图片窗口同时打开时检查 AppKit 的实际退出时机。

## 2.0 regression checks on Mac
- Test all zoom modes, rotate and flip using an asymmetric image; move between Retina and non-Retina screens. Check color and clipping.
- Rapidly navigate across directories, verify selection and no stale results. Open multiple windows; check close-last-window preference.
- Toggle animation playback, switch applications, return, step frames. Check memory with several animation windows.
- Open thumbnail grid of large folder; clear disk cache; inspect v3 index and verify transparent thumbnails.
- Install in Applications; use association settings and test Finder double-click while app is closed and open.
- Use Instruments Points of Interest / Time Profiler / Allocations to measure actual startup, decode, memory and interaction. Core benchmark is not a substitute for GUI measurements.

## 2.1 concentrated macOS validation
1. `make check && make run` (macOS 12.7+, Swift 6 toolchain).
2. Open a folder, modify a child JPEG in place, add/delete/rename images, verify refresh; test nested directory changes do not alter the immediate-folder list.
3. Rapidly switch from a large image to an empty directory; confirm old image never reappears. Resize and zoom during decoding; confirm correct fit.
4. Generate thumbnails, exit, remove one cache file under the app's v3 cache directory, restart and browse; verify regeneration. Do not modify original images for this test.
5. Run `make benchmark-images` and optionally `./Scripts/benchmark-images.sh /path/to/representative.jpg /path/to/large.png`; save reports for comparison.
6. Review Settings > Performance statistics after 100 flips and large-image zoom. Verify last-window quit and default app setting are unchanged.

## macOS 12.7 兼容性验收

- 在 macOS 12.7 启动应用，从 Finder 打开图片，确认只出现一个主窗口。
- 在设置中关闭「关闭最后一个窗口时退出软件」，分别从 Dock 和 Finder 重新打开已关闭的主窗口，检查窗口尺寸恢复、工具栏和浏览快捷键。
- 关闭缩略图栏和自动播放后，将鼠标移入和移出画布底部，检查控制栏的显示和隐藏。打开动图后重复检查。
- 在 macOS 13 或更新版本上重复窗口重开和鼠标悬停测试。
