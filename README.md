# 相机防抖 Camera Stabilizer

让任何 App 或插件调用摄像头时，默认开启视频防抖。

- 挂钩 `AVCaptureConnection` 与 `AVCaptureSession`：连接支持防抖时设为 `Auto`（由系统按格式和帧率选择模式）；App 请求关闭防抖时提升为 `Auto`；旧接口 `enablesVideoStabilizationWhenAvailable` 一律打开。
- 全局生效：过滤器覆盖所有加载 UIKit 的进程（一切 App），以及 SpringBoard 与系统相机。
- 设置 ▸ 相机防抖 里有「默认开启视频防抖」开关，默认打开；关闭后插件不再改动任何相机连接。
- 不链接 AVFoundation，只用 Objective-C 运行时调用，注入到不碰相机的 App 也不会把框架拉起来。
- 相机格式本身不支持防抖时（部分高帧率 / 高分辨率格式），系统保持关闭。

## 结构

| 路径 | 内容 |
| --- | --- |
| `Sources/Tweak.m` | 插件本体：钩子、设置开关、日志 |
| `Sources/Prefs/CameraStabilizerPrefs.m` | 设置面板控制器 |
| `Resources/Root.plist` | 设置面板的开关行 |
| `Packaging/entry.plist` | PreferenceLoader 入口 |
| `tools/icon-gen.c` | 图标生成器（CoreGraphics + ImageIO），产出 `apelin-icon.png`、`Icons/`、`Resources/icon*.png` |
| `Icons/` | 仓库里的一套图标，包 control 的 `Icon` 引用 `Icons/icon-256.png` |

## 构建

用 Apelin 在设备上构建（`apelin-project.json`），roothide 与 rootless 各出一份。

- 包 id：com.404.camerastabilizer
- 作者：404
- 版本：0.2.0

## 重新生成图标

```sh
clang -arch arm64 -O2 tools/icon-gen.c -o tools/icon-gen \
  -framework CoreGraphics -framework ImageIO -framework CoreFoundation
ldid -Stools/Tool.entitlements tools/icon-gen
./tools/icon-gen 1024:apelin-icon.png 1024:Icons/icon-1024.png 512:Icons/icon-512.png \
  256:Icons/icon-256.png 128:Icons/icon-128.png 87:Icons/icon-87.png \
  29:Resources/icon.png 58:Resources/icon@2x.png 87:Resources/icon@3x.png
```
