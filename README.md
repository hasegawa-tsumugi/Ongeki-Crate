# Ongeki Crate · 0.3.0 公开源码预览

本快照以已公开的 `public-beta3-source` 快照为基线，再应用 0.3.0 的公开界面与功能。它不是正式 APK：使用独立 Android application ID，不包含机台协议、读卡、在线账号登录、凭据存储和原始响应导出。既有公开 Git 历史未重写。

内置 12 首虚构曲目（覆盖各版本标签、难度与角色）、合成定数和曲目编号。进入「我的 → 加载合成示例」，可在本机体验资料卡、B50、达成进度与全局面板。示例不代表真实曲库或真实 Rating。图标、启动画面、纹理、段位牌、称号、版本标志、评级/徽章/星标和 Rating 图形均为原创占位。保留 Josefin Sans、M PLUS 1p 的 OFL 许可和 `third_party/fluid_glass` 的许可及通知；未分发 MiSans 或 SEGA 描摹字体。

源码白名单：构建清单和 Android 脚手架、应用 Dart 源（成绩目录只保留数据模型）、`fluid_glass` 源码及许可、合成资源、筛选后的离线测试。私用工具、真实账号或机台样本、抓包、截图基准和外部数据包不纳入。普通公开查询不涉及账号。

装好 Flutter、Android SDK/NDK 和 JDK 后运行：

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64
```

不配置 release 签名。构建产物、缓存、本地 SDK 路径、签名和凭据均不得暂存。
