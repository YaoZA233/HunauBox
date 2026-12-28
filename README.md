<p align="center">
  <img src="assets/icon.png" width="128" alt="HuanuBox 应用图标">
</p>

<h1 align="center">HuanuBox</h1>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-Framework-02569B?logo=flutter&logoColor=white" alt="Flutter">
  <img src="https://img.shields.io/badge/Dart-Language-0175C2?logo=dart&logoColor=white" alt="Dart">
  <img src="https://img.shields.io/badge/Material_3-UI-6750A4" alt="Material 3">
  <img src="https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white" alt="Android">
</p>

<p align="center">
  面向湖南农业大学校园生活的移动应用，整合课表、校园卡、宿舍电费、通知、作业与常用校园服务。
</p>

<p align="center"><strong>当前版本：1.1.0+15</strong> · Android 包名：<code>com.example.smart_hunan_agri</code></p>

## 应用预览

<table>
  <tr>
    <td align="center"><img src="promotional_picture/Screenshot_20261225_163655_com_example_smart_hun.jpg" width="190" alt="首页与常用服务"><br>首页与常用服务</td>
    <td align="center"><img src="promotional_picture/Screenshot_20261225_163756_com_example_smart_hun.jpg" width="190" alt="资产与账户概览"><br>资产与账户概览</td>
    <td align="center"><img src="promotional_picture/Screenshot_20261225_163743_com_example_smart_hun.jpg" width="190" alt="周课表"><br>周课表</td>
  </tr>
  <tr>
    <td align="center"><img src="promotional_picture/Screenshot_20261225_163721_com_example_smart_hun.jpg" width="190" alt="校园通知"><br>校园通知</td>
    <td align="center"><img src="promotional_picture/Screenshot_20261225_163728_com_example_smart_hun.jpg" width="190" alt="课程作业"><br>课程作业</td>
    <td align="center"><img src="promotional_picture/Screenshot_20261225_163736_com_example_smart_hun.jpg" width="190" alt="Agent 校园助手"><br>Agent 校园助手</td>
  </tr>
  <tr>
    <td align="center"><img src="promotional_picture/Screenshot_20261225_163805_com_example_smart_hun.jpg" width="190" alt="校园功能列表"><br>校园功能</td>
    <td align="center"><img src="promotional_picture/Screenshot_20261225_163702_com_example_smart_hun.jpg" width="190" alt="关于应用"><br>关于应用</td>
    <td align="center"><img src="promotional_picture/Screenshot_20261225_163713_com_example_smart_hun.jpg" width="190" alt="个人中心"><br>个人中心</td>
  </tr>
</table>

## 功能一览

### 校园首页与账户

- 查看今日课程、下一节课、周次和学期进度。
- 自选常用服务入口，并可设置首页背景与模糊程度。
- 查看校园卡余额、消费记录和宿舍电费；支持校园卡及第三方支付充值流程。
- 概览页可查看待办、校园账户和已保存宿舍电费账户信息。

### 课表、通知与作业

- 从教务系统导入课表，按周查看课程和地点。
- 支持临时调课、停课及恢复原安排；临时修改与原课表分开保存。
- 可导出包含有效临时安排的 ICS 日历文件，并设置下一节课提醒。
- 查看校园通知、未读消息和课程作业，并进入对应详情。

### 校园服务

包括空教室、成绩、学工系统、问卷、电子校历、图书荐购、场馆预约、学生公寓、校园班车、活动广场、网络测速等入口；另提供阳光服务、请假和报修相关功能。具体可用性取决于学校服务状态及账号权限。

### Agent 校园助手

- 可选启用，并配置兼容 Chat Completions 的模型服务。
- 根据用户请求查询课程、作业、通知、问卷等校园信息，并打开相关功能。
- 可协助准备学工问卷答案；提交前展示逐题预览并要求用户在应用内确认。缺少必填信息时会先询问，不应猜测个人信息。
- 对可能改变数据的操作先展示内容并征求确认；Agent 不代替用户支付或执行扣款。
- 可管理保存在本机的 Agent 记忆。模型服务由用户自行配置；发送给模型的内容会离开设备，请勿提供不必要的敏感信息。

### 个性化与安全

- 支持浅色、深色和跟随系统主题，以及多种主题配色。
- 登录信息使用 `flutter_secure_storage` 保存；部分页面数据按功能需要缓存到本机。
- 可选开启新通知和作业提醒。
- API Key、密码、验证码、Cookie 等凭据不要提交到仓库或反馈信息中。

## 技术栈

- **客户端**：Flutter / Dart、Material 3、Riverpod
- **校园业务**：统一管理校园登录会话，并提供课表、成绩、通知、作业、宿舍、电费和问卷等功能
- **网络与网页**：Dio、Cookie 管理、Flutter WebView
- **本地能力**：安全存储、Shared Preferences、文件与图片选择、通知、定位、二维码扫描、分享

## 项目结构

```text
lib/
├── models/       # 数据模型与常量
├── pages/        # 页面和业务界面
├── providers/    # Riverpod 状态与服务组合
├── services/     # 网络、缓存、通知、Agent 等服务
├── utils/        # 日期、文件及课表工具
└── widgets/      # 共享组件
assets/           # 图片、图标等资源
docs/             # 专题文档
test/             # Flutter 测试
android/          # Android 工程
```

更多专题说明见 [`docs/README.md`](docs/README.md)。

## 开发环境

- Flutter SDK 及其附带的 Dart SDK（项目 Dart 约束见 `pubspec.yaml`）
- Android Studio / Android SDK，或启用 USB 调试的 Android 设备
- Android 工程使用 Java 17 编译

检查本机环境：

```bash
flutter doctor -v
flutter --version
```

## 获取依赖并运行

在仓库根目录执行：

```bash
flutter pub get
flutter devices
flutter run
```

也可以指定设备：`flutter run -d <device-id>`。首次使用需要在应用中登录学校统一身份认证；依赖校园个人数据的服务需要可用网络和相应账号权限。

## 构建

### Android APK

默认推荐按 ABI 拆分，避免一个 APK 同时携带多种 CPU 架构的 Flutter 原生库：

```bash
flutter build apk --release --split-per-abi \
  --split-debug-info=release-symbols/1.1.0+15
```

输出到 `build/app/outputs/flutter-apk/`，分别为 `app-arm64-v8a-release.apk`、
`app-armeabi-v7a-release.apk` 和 `app-x86_64-release.apk`。大多数较新的安卓手机
安装 `arm64-v8a` 版本即可。若确实需要单个兼容多架构的 APK，可运行：

```bash
flutter build apk --release
```

`--split-debug-info` 会把 Dart 调试符号移到 APK 外，减小发布包体积。请按版本保留
`release-symbols/` 下生成的符号文件，并与对应 APK 一起归档；没有对应符号文件时，Dart
崩溃堆栈将无法还原为可读的函数名。升级应用版本后，也应更新命令里的目录名。

### Android App Bundle

```bash
flutter build appbundle --release
```

输出：`build/app/outputs/bundle/release/app-release.aab`

### 其他平台

仓库包含 Web、Linux、macOS 和 Windows 工程；目标平台是否可构建取决于开发主机及依赖插件支持：

```bash
flutter build web
flutter build linux
flutter build macos
flutter build windows
```

Android Release 需要配置长期使用的签名密钥。可参考 `android/key.properties.example` 配置本地 `android/key.properties`；密钥文件与配置不应提交到 Git，并应在安全位置备份。应用分发后不要随意更换包名或签名密钥。

## 检查与测试

```bash
flutter analyze
flutter test
```

## 免责声明与致谢

本项目依赖学校及第三方校园服务，接口、认证流程或网页结构变化可能影响部分功能。请遵守相关平台规则并保护个人账号信息。

- 部分校园业务实现参考了 [SoilZhu/ChillEast](https://github.com/SoilZhu/ChillEast)，感谢原作者的开源分享。
- 首页设计灵感来自 [YumeYucca/YumeBox](https://github.com/YumeYucca/YumeBox)，感谢其设计思路。
