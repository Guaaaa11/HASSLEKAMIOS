# Hassle Kam iOS

把 GitHub 上那套**哈苏风格安卓相机 Hassle Kam（XPAN 65:24 / X2D II，纯 Kotlin + Camera2）**的用户可感知功能，用 Swift + SwiftUI + AVFoundation + Core Image 重写成 iOS 原生 App。

> 这是一个**独立实现**：不含原项目任何一行 Kotlin 代码，只对齐功能与交互。原项目（XPAN-MODE / Hassle Kam）的代码按其作者条款授权（个人/学习用途），若要公开分发或商用，请先确认上游许可。

---

## 1. 先看边界：哪些能移植，哪些不能

| Android 版能力 | iOS 版实现 | 说明 |
| --- | --- | --- |
| XPAN 65:24 / X2D II 4:3、16:9 双机身 | ✅ 完整 | 取景框按画幅等比裁剪，出片按画幅中心裁切 |
| 竖拍 / 横拍双布局、方向锁定 | ✅ 完整 | 横屏自动压缩甲板，设置里可锁定竖拍 |
| Tone × Color 点阵色板（7×9） | ✅ 完整 | 63 个独立 Look，支持锁定防误触、实时缩略预览 |
| 19 款胶片 / 机身色彩 | ✅ 完整 | 曲线 + 3×3 矩阵 + 饱和反差 + 光晕 + 颗粒，全部 Core Image 实时链路 |
| 导入 `.cube` 3D LUT，实时预览 | ✅ 完整 | 支持 2–64 阶，解析失败会给出明确原因 |
| 10 款相框 / 水印 | ✅ 完整 | Core Graphics 本地绘制，含机身、镜头、焦距、光圈、快门、ISO、日期 |
| 手动 ISO / 快门 / 白平衡 / 对焦 / EV | ✅ 完整 | AVFoundation 手动模式，含 AE/AF 锁定与回 AUTO |
| 多帧 HDR | ⚠️ 近似 | iOS 只能走 `AVCapturePhotoBracketSettings` 的 ±2EV 三帧，在亮度域做暗部/高光遮罩融合 |
| RAW / DNG | ✅ 支持（机型相关） | 走 `AVCapturePhotoOutput` 的 Bayer RAW；不支持的机型自动隐藏 |
| 图库 / 保存到系统相册 | ✅ 完整 | 沙盒图库 + 系统「照片」双写 |
| 多摄模组切换（14/35/85mm） | ✅ 基本对齐 | 用 `AVCaptureDevice` + 视场角换算 35mm 等效焦距 |
| **Camera2 隐藏 camera ID 全量遍历（0..99）** | ❌ 不存在 | iOS 不暴露厂商专有 camera id，第三方只能拿系统列出的后置镜头 |
| **AGC 的 Bayer 域算法**（NormalHdrPlus 16-bit、4 级金字塔配准、DCT-II Wiener merge、Sabre-lite、QuadBayer 检测、Hamilton-Adams 去马赛克） | ❌ 无法等价 | iOS 拿不到 Bayer 域与 vendor raw 管线，只能用系统 JPEG/DNG 在亮度域处理 |
| **LensCalibration**（`.gawb` 噪声模型 / AWB / 3×3 CCM / 5 通道 / Shading） | ❌ 无法等价 | 没有对应接口，iPhone 的 ISP 已固化这些校准 |
| **内置 APK 更新器 / FileProvider 安装** | ❌ 不适用 | iOS 不允许自更新安装包，改为 GitHub Actions 出 ipa + 侧载 |
| **SelfTestRunner（logcat / ApplicationExitInfo / 8 张 trace）** | 🔁 改为能力自查 | 设置页展示镜头、RAW、HDR、ISO 范围等实时能力 |

**一句话**：壳、色彩、画幅、相框、操控 100% 做了；深到 ISP/驱动的部分 iOS 上物理不存在，用等效手段替代并在这儿写清楚，不装作有。

---

## 2. 目录结构

```
HassleKamIOS/
├─ HassleKam.xcodeproj/          # Xcode 16 工程（文件系统同步组，加文件不用手动改工程）
│  └─ xcshareddata/xcschemes/HassleKam.xcscheme
├─ HassleKam/
│  ├─ App/HassleKamApp.swift      # 入口 + AppDelegate（方向锁定）
│  ├─ Model/CameraModel.swift     # 机身/画幅/镜头/调色/相框/请求模型
│  ├─ Camera/
│  │  ├─ CameraEngine.swift       # 会话、镜头、手动曝光、包围 HDR、RAW、拍摄
│  │  ├─ CapturePipeline.swift    # 拍后：融合 → 裁剪 → 降采样 → 调色 → 相框
│  │  └─ LivePreview.swift        # 取景层 + 低分辨率预览流 + 缩略图缓存
│  ├─ Color/
│  │  ├─ LookLibrary.swift        # 19 款色彩
│  │  ├─ ToneColorPalette.swift   # 7×9 点阵
│  │  ├─ LookRenderer.swift       # Core Image 链路
│  │  ├─ HDRFusion.swift          # 多帧融合
│  │  ├─ CubeLUT.swift            # .cube 解析
│  │  └─ LUTLibrary.swift         # LUT 落盘管理
│  ├─ Frames/FrameRenderer.swift  # 10 款相框
│  ├─ IO/ExifWriter.swift         # 真实 EXIF 写入
│  ├─ IO/CaptureStore.swift       # 沙盒落盘 + 系统相册
│  ├─ Gallery/GalleryView.swift   # 图库与详情
│  ├─ UI/                         # 主界面、甲板、色板、滤镜、手动、设置
│  ├─ Utils/Support.swift         # 触感、机型、配色、全局设置、方向锁
│  └─ Assets.xcassets/            # AppIcon / AccentColor
├─ project.yml                    # XcodeGen 备用配置
└─ .github/workflows/build-ipa.yml # 无 Mac 也能出未签名 ipa
```

---

## 3. 三种构建方式

### 方式 A：有 Mac（最省事）

```bash
open HassleKam.xcodeproj
```

1. 选中 `HassleKam` target → **Signing & Capabilities**
2. `Team` 选你自己的 Apple ID（免费账号也行，7 天有效）
3. `Bundle Identifier` 改成一个你能占用的，例如 `com.你的名字.hasslekan`
4. 连上 iPhone → Run（⌘R）

> 免费账号的限制：7 天要重新签名；不能开 App Groups / iCloud 之类的能力（本项目也没用到）。

### 方式 B：XcodeGen（工程文件打不开时）

```bash
brew install xcodegen
cd HassleKamIOS
xcodegen generate
open HassleKam.xcodeproj
```

### 方式 C：没有 Mac，用 GitHub Actions 出 ipa

1. 把本目录推到 GitHub 仓库（保留 `.github/workflows/build-ipa.yml`）
2. Actions 会自动跑 `build-ipa`，产物在 **Artifacts → HassleKam-unsigned-ipa**
3. 下载 `HassleKam-unsigned.ipa`，用 **Sideloadly / AltStore / TrollStore（视系统版本）** 侧载到 iPhone
   - 未签名 ipa 必须有签名工具配 Apple ID 才能装，这是 iOS 的机制，不是项目限制

---

## 4. 怎么用

**机身**：顶部 `XPAN` / `X2D II` 切换。XPAN 固定 65:24；X2D II 可在 4:3 / 16:9 之间切。

**Tone × Color**：X2D II 甲板上的 9 点条是当前色调行；点「色板」展开完整的 7×9 点阵。右上角小锁可以锁住整块色板，避免拇指误触（对应安卓版的 palette 锁定）。

**滤镜**：点甲板上的滤镜胶囊 → 每个滤镜都带当前画面的实时缩略图；最后一组「自定义」里可以导入 `.cube`。

**相框**：10 款，选择后出片时会实时合成；EXIF 行内容取自真实拍摄参数。

**手动**：`自动/手动` 胶囊进面板；ISO、快门（1/8000–2s，按机身支持的区间裁剪）、白平衡、手动对焦都可调，另有 AE/AF 锁定。EV 标尺直接在取景框底部拖动，1/3 档吸附。

**HDR / RAW**：顶部两个开关。HDR 会走 ±2EV 三帧包围（机型不支持时自动退回单帧）；RAW 在支持的机型上同时产出 `.dng` 与 JPEG。

**图库**：左下角缩略图进图库，可查看、分享、删除。照片同时写入系统「照片」（可在设置里关）。

---

## 5. 已知限制

- **取景器本身不带调色**：取景用的是 `AVCaptureVideoPreviewLayer`（零延迟、对焦准确），色调只体现在滤镜条缩略图、色板小图和最终成片里。安卓版的实时 LUT 取景是 GLRenderer 直出；iOS 要做到同样效果需要一条 `AVCaptureVideoDataOutput → Metal` 的取景管线（见第 6 节）。
- **必须先有真机**：Core Image 的调色链在模拟器上能跑，但相机（AVCaptureSession）在模拟器不可用，只能看到一个「需要相机权限」的占位。
- **HDR 观感不如安卓 AGC**：没有 Bayer 域配准，手抖时多帧融合会有轻微重影，暗部噪点也压不过 AGC 的 16-bit 管线。
- **RAW 的解拜耳由系统完成**：`CIImage` 读 DNG 走的是 Core Image 的 RAW 解码，可调空间没有 Phocus 那么大。
- **方向锁定**：用了 `requestGeometryUpdate`，在 iPad 分屏下行为受限。
- **颗粒是程序化噪声**：不是按 ISO 建表的真实银盐颗粒模型，观感接近但放大看纹理不同。

## 6. 后续可以接着做的

- 把取景换成 `AVCaptureVideoDataOutput → CIContext(MTKView)` 的实时调色管线，做到所见即所得（当前是「取景原始、成片调色」）
- 接入 `CoreMotion` 把水平仪做成真实读数（现在是一条参考线）
- 把颗粒换成按 ISO 分档的真实扫描纹理
- 加 `ProRAW`（`isAppleProRAWSupported` 机型）与 14-bit 直方图
- 负片/正片双模式、长曝光堆栈（`AVCapturePhotoOutput` 的 multi-frame 长曝光）
- iCloud 同步与 WidgetKit 小组件（安卓版有桌面小部件）
