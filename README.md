<img src="Assets.xcassets/AppIcon.appiconset/TasteTrace.png" alt="TasteTrace" width="88">

# TasteTrace

TasteTrace 是一款用 SwiftUI 编写的本地餐食日志。打开应用就能按日期回看每餐的照片和时间。项目希望让用户吃饭时把手机留在口袋里，由智能戒指感知进食动作，眼镜拍照，手机筛选并保存一张清晰的照片。

当前版本支持手动补记、示例回放和本机进食识别。装有 Core ML 模型的版本可以直接读取戒指 CSV，用 IMUDINO + GRU 识别进食候选。眼镜拍摄和食物判断仍用实拍样图与预设结果模拟。

[观看竖屏演示](Demo/TasteTrace-phone.mp4) · [观看横屏演示](Demo/TasteTrace-wide.mp4)

两段视频均为早期 macOS 界面实录。当前版本的演示入口已移至右上角的「…」菜单。

## 快速开始

在安装了 Xcode 和 Swift 6 的 Mac 上克隆仓库。

```bash
git clone https://github.com/aksea/TasteTrace.git
cd TasteTrace
```

只体验日志和示例回放可直接构建。要启用「用戒指 CSV 识别」，请先执行[模型准备步骤](#本机进食识别)，完成后再构建。

**iPhone**　打开 `TasteTrace.xcodeproj`，选择 TasteTrace 和运行 iOS 17 或更高版本的设备或模拟器，按 ⌘R。使用真机时，在 Signing & Capabilities 中选择自己的开发团队。若默认 Bundle Identifier 已被占用，请改用唯一标识。

**macOS**　在 macOS 14 或更高版本上，执行以下命令构建并启动本地演示版。

```bash
./build-mac.sh
open TasteTrace.app
```

**测试**　在仓库根目录执行 `./test.sh`。测试覆盖触发阈值与数据连续性、同餐去重、补拍上限、照片导入、日志持久化和演示数据隔离。

## 个人日志

- 左右滑动或点箭头换日，点日期打开日历。没有记录的日期保持空白。
- 点「补记一餐」，从相册或文件中选择照片，确认时间后保存。导入时优先读取 EXIF 拍摄时间。
- 点照片查看完整画面。确认删除后，应用会移除本地副本，原始照片仍然保留。

## 体验自动记录流程

1. 从「… → 进入演示日志」打开示例，切换到一个没有记录的日期，点「模拟拍摄」。
2. 选择第三张近景，首次判断选「画面模糊」，保持「仍在进食」开启，补拍判断选「食物清晰」。点「回放示例分数」，触发后只保存补拍的那张照片。
3. 点「再次触发同一餐」，确认没有新增照片。点「结束本餐」后，选「没有食物」再触发，日志中仍然只有第一条记录。
4. 退出演示会恢复原先浏览的日期。重新进入演示可以查看已保存的模拟记录。

示例取自 [8 张眼镜实拍图](App/Samples)。照片没有可用的原始拍摄时间，示例中的 12:34 和 18:45 为演示设定。个人记录和演示记录按来源区分，照片保存在本机的 `Application Support/TasteTrace/Meals` 目录。应用没有照片上传逻辑。

## 本机进食识别

在装有完整 Xcode 和 Python 3.11 的 Apple 芯片 Mac 上，从项目根目录执行以下命令。脚本在 `.build` 下创建独立环境，下载并校验上游文件，将两个 FP32 模型编译到 `App/Models`。导出时会比较 PyTorch 与 Core ML 的输出。模型资源共约 325 MiB，应用运行时无需联网。

```bash
./Model/prepare.sh
./test.sh
```

已有 [IMUDINO 源码](https://github.com/Cambrian-yzt/IMUDINO-Release/tree/9b5fb632429d603e18dba80e7af5bf35ba71994b) 和 [imudino.pt](https://huggingface.co/Octopus1/IMUDINO/resolve/main/imudino.pt) 时，可改用 `IMUDINO_DIR=../IMUDINO-Release ./Model/prepare.sh`。Python 路径可以通过 `PYTHON` 指定。仓库提供项目全量训练的 [GRU 分类头与归一化参数](Model/gru.pt) 和[导出代码](Model/export.py)。第三方编码器、转换产物和原始录制均未随仓库分发。

### 回放一段戒指录制

进入「… → 进入演示日志 → 模拟拍摄」。选择样图和模拟判断后，点「用戒指 CSV 识别」。应用只读取以下四列，忽略活动标签等额外列。时间为 Unix 毫秒，三轴加速度单位为 m/s²，采样率为 50 Hz。每个文件代表一次独立录制。

```csv
timestamp_unix_ms,accel_x_ms2,accel_y_ms2,accel_z_ms2
1700000000000,0.15,-0.20,9.79
1700000000020,0.14,-0.18,9.80
```

上面两行仅展示格式。首个得分需要连续 1024 点，最早触发需要 1536 点。App 显示首次触发相对录制起点的时间，照片使用面板中设定的模拟拍摄时间。未触发时仅显示窗口数和最高分。文件只在本机读取，不写入日志。未打包模型的构建仅提供「回放示例分数」。

### 传感器与拍摄接口

- 戒指适配器可将解码后的 `RingSample` 按时间顺序送入 [RingDetector.ingest](App/RingDetector.swift)。每个会话在串行后台任务里持有一个 `RingDetector(model: try CoreMLMotion())`。遇到非递增时间戳或间隔超过 100 ms 就丢弃未完成片段、历史特征和连续高分计数。
- 每 256 点计算一次 IMUDINO 特征，陀螺仪通道补零。最近 4 个 768 维向量按训练参数标准化并截断至 ±8，再送入 GRU。从第 20.48 秒左右起，每 5.12 秒输出一个得分。该值未经概率校准。
- 首次连续 3 次得分 ≥ 0.80 会发出 `.candidate`。接入眼镜时由 `MealCamera` 返回实际照片，由 `FoodVerifier` 提供清晰度与食物判断。当前 [CaptureSession](App/Capture.swift) 只写入演示日志。断线不自动开始下一餐，结束本餐后才为下一餐新建检测器。

现有跨人折外回放中，默认规则命中了 77 段进食录制中的全部 77 段，也在 77 段其他活动中误触了 53 段。这些数字按整段录制统计，无法推算全天误触率。接入真实拍摄前仍需验证触发规则、餐次边界和视觉复核。

## 实现与边界

| 模块 | 当前行为 |
| --- | --- |
| [进食事件](App/Events.swift) | 示例回放使用匿名录制 S001 的前 8 个 GRU 折外分数。示例与真实推理共用触发规则。 |
| [拍摄和判断](App/Capture.swift) | 相机和视觉判断通过独立协议接入。画面不清且仍在进食时最多补拍一次。无食物或补拍仍模糊时丢弃。 |
| [日志存储](App/Journal.swift) | 每条记录对应一张 JPEG，文件名包含毫秒时间、来源和 UUID。 |
| [照片处理](App/Photos.swift) | 导入时校正方向，限制长边为 2400 像素，重新编码并保存副本。 |

演示中的一餐由用户手动结束。演示时间默认向后拨三小时，时间差不参与去重。戒指蓝牙通信、眼镜 SDK 和视觉语言模型仍待接入。

[应用图标设计记录](Design/Icon.md)
