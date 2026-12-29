# Running Monitor

跟着 Mac 负载变速的菜单栏像素蛇。内置「像素蛇」（默认，15 帧）与「方形波形」（30 帧），均为 18 × 18 pt 单色动画。用 Swift、AppKit、SwiftUI 和 Core Animation 实现。无需第三方依赖。

## 本地运行

需要 macOS 14+ 和支持 Swift 6 的 Xcode 16+。打开 RunningMonitor.xcodeproj，选择 RunningMonitor 和 My Mac，按 ⌘R。也可以在项目根目录运行以下命令。

```sh
xcodebuild -project RunningMonitor.xcodeproj -scheme RunningMonitor -configuration Debug -derivedDataPath .build/Xcode -destination 'platform=macOS' build
open .build/Xcode/Build/Products/Debug/RunningMonitor.app
```

点击菜单栏图标选择指标。设置中的「动画」可调整速度、方向和平滑，方向按指标独立保存。「监控面板」可勾选和拖动排序。面板隐藏的指标仍能驱动动画。登录启动默认关闭。

## 节能与刷新

在「设置 → 监控面板」选择排行榜刷新间隔（1、2、3 或 5 秒）。两个榜单共用一次扫描，关闭面板后停止扫描并释放视图与图标缓存。CPU 排名需要两次采样，首次显示需等一个刷新周期。

低电量模式会自动将 CPU、内存、磁盘采集周期从 1、2、60 秒调整为 2、5、120 秒，排行榜改为 5 秒，动画上限降至每秒 1 次。电池继续使用电源通知及 300 秒兜底查询。退出低电量模式后自动恢复个人设置。

## 本地安装包

运行 `scripts/release.sh` 可在 `.build/release` 生成 macOS 14+ 通用 DMG（Apple Silicon 与 Intel）。本地临时签名，未经 Apple 公证。退出正在运行的开发版，打开 DMG，将 RunningMonitor 拖到 Applications 后启动。两种构建共用设置和本机动画库。

## 自定义动画

从右上角齿轮进入「动画」，点击 [Runner Gallery](https://runcat-dev.github.io/RunnerGallery/) 下载喜欢的动画。点「导入动画…」选择 ZIP 或解压后的目录，导入成功即切换。用「动画造型」在两种内置预设和已导入的动画间切换。相同文件名前缀的动画重新导入会更新本机副本。垃圾桶只删除应用保存的副本。

自制动画可按[图库格式](https://github.com/runcat-dev/RunnerGallery/blob/main/CONTRIBUTING.md)准备 metadata.json 和 frames/名称-frame-0.png 等文件。名称使用小写字母、数字和短横线。需要 2～30 张连续编号、尺寸相同的透明 PNG，高 36 px，宽 10～100 px。monochrome 使用系统前景色，color 保留原色。动画按循环次数调速，不受帧数影响。

导入数据保存在 ~/Library/Application Support/RunningMonitor/Runners/，原始下载文件可自行保留。图库作品归各自作者所有，不随本项目分发。

## 验证

```sh
swift test
.build/Xcode/Build/Products/Debug/RunningMonitor.app/Contents/MacOS/RunningMonitor --verify
```

第一条命令运行核心逻辑和本机采样测试。第二条在独立的 Debug 实例中按 CPU、内存、磁盘、电池依次切换，约 80 秒后自行退出，不写入用户配置。固定输入 20%、80%、50%、10% 时应分别测得 0.80、1.70、1.25、1.85 次/秒。按实际经过时间计算，允许每秒误差 0.05 次。计时来自菜单栏图层本地时间，无法检测合成器丢帧。

手动验证时，在「设置 → 调试」打开模拟数据并关闭平滑。保持默认速度范围，在 CPU 模式下将 CPU 从 0% 拖到 100%，观察图层计时从 0.5 变为 2。其他滑块应不影响速度。电池默认反向。关闭模拟数据即可恢复真实采样。Release 版本不包含调试面板。

## 统计范围

- CPU 使用整机忙碌时钟占比，首次采样需等待约一秒。内存基于 VM 页数估算，扣除文件缓存和可清除页，容量以十进制 GB 显示。
- 磁盘使用用户主目录所在卷的容量与可用空间，不表示读写速率。电池读取内置电源，缺少电池时禁用。
- Top 3 默认关闭。打开面板并勾选对应项后，默认每 2 秒采集当前用户可读取的图形应用。CPU 每核 100%，内存采用物理占用估算。按最外层 .app 路径归并辅助进程，不含包外 XPC 服务。libproc 接口随系统版本可能变化。无沙盒、无提权，数据仅保存在本机。

## English

A native Swift menu bar pixel snake driven by CPU, memory, volume usage or battery charge. Open RunningMonitor.xcodeproj in Xcode and run on My Mac. Click the menu bar icon to switch metrics. Settings includes panel ordering, optional application rankings and a Debug-only metric simulator. The current interface is in Chinese.

## 致谢

参考 [RunCat Neo](https://github.com/runcat-dev/RunCatNeo) 的图层动画方案和 [SystemInfoKit](https://github.com/Kyome22/SystemInfoKit) 的系统指标采集思路。项目采用 MIT 许可证。
