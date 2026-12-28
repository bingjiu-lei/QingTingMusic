# 晴听音乐 Android 原型封存与开发环境说明

> **分支定位**：本分支 `feat/android-mobile` 用于封存 Android 端原型适配、构建脚本与环境踩坑记录，暂不合并到主分支 `main`。日常 Windows 桌面端开发与发版请始终留在 `main` 分支。

---

## 一、换电脑极简环境搭建（无需开 Android Studio）

如果后续在另一台 Windows 电脑重启 Android 开发，不需要安装笨重的 Android Studio 界面或模拟器，只需准备以下命令行环境：

### 1. 基础软件
- **Flutter SDK**：与项目 `pubspec.yaml` 中 `environment.sdk` 兼容的版本（本机验证版本：`Flutter 3.52.0-0.2.pre` / `Dart 3.12.0`）。
- **JDK 17 或 JDK 21**：
  - 如果机器上曾经装过 Android Studio，可直接复用自带的 `<Android Studio>\jbr`（本机为 OpenJDK 21.0.9），无需另装 JDK。
- **Android Command-line Tools + SDK 组件**：
  - `cmdline-tools;latest`
  - `platform-tools`（提供 `adb`）
  - `platforms;android-35`
  - `platforms;android-36`
  - `build-tools;35.0.0`
  - `cmake;3.22.1`
  - `ndk;28.2.13676358`

### 2. 环境变量与协议确认
- 设置 `ANDROID_HOME` 指向 Android SDK 目录（例如 `D:\mydev\Android\Sdk`）。
- 将 `%ANDROID_HOME%\platform-tools` 与 `%ANDROID_HOME%\cmdline-tools\latest\bin` 加入 `PATH`。
- 如需指定 JDK，设置 `JAVA_HOME` 指向 JDK 17/21 目录（或通过 `flutter config --jdk-dir "<JDK路径>"`）。
- 接受 SDK 许可协议：
  ```powershell
  flutter doctor --android-licenses
  flutter doctor
  ```

---

## 二、国内镜像与代理提速方案（本分支已预置）

首次打 Android 包时海外默认源较慢，本分支已直接配好国内镜像：

1. **Gradle 分发包镜像**（`android/gradle/wrapper/gradle-wrapper.properties`）：
   ```properties
   distributionUrl=https\://mirrors.cloud.tencent.com/gradle/gradle-8.14-all.zip
   ```
   > 若本机已有 `gradle-8.14-all.zip` 缓存，可确认 `%USERPROFILE%\.gradle\wrapper\dists\gradle-8.14-all\<hash>\` 中存在 `.ok` 文件，避免重复下载。

2. **Maven 依赖镜像**（`android/settings.gradle.kts` & `android/build.gradle.kts`）：
   - `https://maven.aliyun.com/repository/google`
   - `https://maven.aliyun.com/repository/public`
   - `https://maven.aliyun.com/repository/gradle-plugin`
   - `https://storage.flutter-io.cn/download.flutter.io`

3. **`sdkmanager` 下载 NDK 28c 卡在 0 字节时的速通方法**：
   若自动安装 `ndk;28.2.13676358` 卡住，可走本地 HTTP 代理（按实际端口替换 `10808`）直接用 `curl.exe` 下载并解压到 `%ANDROID_HOME%\ndk\28.2.13676358`：
   ```powershell
   $zip = "$env:ANDROID_HOME\.temp\android-ndk-r28c-windows.zip"
   $dest = "$env:ANDROID_HOME\ndk\28.2.13676358"
   $extract = "$env:ANDROID_HOME\.temp\ndk_extract"
   New-Item -ItemType Directory -Force -Path "$env:ANDROID_HOME\.temp" | Out-Null
   curl.exe -L --retry 3 -x http://127.0.0.1:10808 -o $zip "https://dl.google.com/android/repository/android-ndk-r28c-windows.zip"
   Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $extract
   Expand-Archive -Path $zip -DestinationPath $extract -Force
   $inner = Get-ChildItem $extract -Directory | Select-Object -First 1
   Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $dest
   Move-Item -Path $inner.FullName -Destination $dest
   Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $extract, $zip
   Get-Content "$dest\source.properties"
   ```
   > 确认 `%ANDROID_HOME%\ndk\28.2.13676358\source.properties` 存在且显示 `Pkg.Revision = 28.2.13676358` 即表示安装完整。

---

## 三、Windows 中文用户名 Kotlin 2.2 编译避坑

- **故障现象**：当 Windows 用户目录包含中文字符（例如 `C:\Users\雷云`）时，Kotlin 2.2 编译器会将其转义成错误路径 `C:\Users\u96F7u4E91\...`，导致 `compileReleaseKotlin` 报错 `source file or directory not found` 或 `Could not close incremental caches`。
- **已预置修复**（`android/gradle.properties`）：
  ```properties
  org.gradle.jvmargs=-Xmx8G -XX:MaxMetaspaceSize=4G -XX:ReservedCodeCacheSize=512m -XX:+HeapDumpOnOutOfMemoryError -Dfile.encoding=UTF-8
  android.useAndroidX=true
  kotlin.incremental=false
  kotlin.compiler.execution.strategy=in-process
  ```
  > 原理：`in-process` 避免把包含中文路径的 `@argfile` 写入磁盘触发转义；`kotlin.incremental=false` 避免 Kotlin 2.2 增量缓存关闭异常。

---

## 四、一键打包与真机安装

### 1. 使用封装脚本（推荐）
在 `feat/android-mobile` 分支根目录执行：
```powershell
# 打 arm64-v8a Release APK（主流安卓手机自用推荐）
.\scripts\build_android.ps1

# 跳过 pub get（依赖未变动时更快）
.\scripts\build_android.ps1 -SkipPubGet

# 打包后自动通过 adb 覆盖安装到已连接的手机
.\scripts\build_android.ps1 -Install

# 打 Debug 包（仅排查问题时使用）
.\scripts\build_android.ps1 -DebugBuild

# 打全架构通用包（体积更大）
.\scripts\build_android.ps1 -TargetPlatform all
```

### 2. 原始 Flutter 命令
```powershell
flutter build apk --release --target-platform android-arm64
```
- 默认产物路径：`build\app\outputs\flutter-apk\app-release.apk`
- 本机首次完整验证产物大小：`31.91 MB`（应用名：`晴听音乐`，包名：`com.qingting.music`）。

### 3. 真机测试建议（以 iQOO Z10x / OriginOS 为例）
- 主流近五六年安卓手机均为 `arm64-v8a`，自用只需打 `android-arm64` 包，体积最小、运行最流畅。
- 无需插数据线也能测试：把 `.apk` 发到手机点开安装即可。
- 国产系统若锁屏/切后台被杀进程，在「应用信息 → 耗电管理」里开启 **允许后台高耗电** 与 **自启动**。
- 重点验证项：登录态持久化、单击播歌与歌词滚动、锁屏/通知栏/蓝牙耳机控歌、全面屏状态栏与底部手势条避让。

---

## 五、本分支已完成的适配清单

### 跨平台服务与 Android 工程
- `android/` 工程初始化、`mipmap-*/ic_launcher.png` 图标生成（由 `assets/images/app_icon_light.webp` 缩放生成）。
- `android/app/src/main/AndroidManifest.xml`：声明网络、唤醒锁、前台媒体播放权限（`FOREGROUND_SERVICE_MEDIA_PLAYBACK`）、`usesCleartextTraffic="true"`，注册 `AudioServiceActivity`、`AudioService`、`MediaButtonReceiver`。
- `pubspec.yaml`：新增 `path_provider`、`just_audio_background`。
- `lib/main.dart`：`JustAudioMediaKit` 仅在 Windows 初始化；Android 初始化 `JustAudioBackground` 并开启全面屏 `edgeToEdge`。
- `lib/services/app_storage_service.dart`：路径分隔符改为 `Platform.pathSeparator`；非 Windows 使用 `getApplicationSupportDirectory()/userdata`，Windows 保留 `D:\QingTingMusic\userdata`。
- `lib/services/audio_player_service.dart`：修复缓存路径分隔符，Android 播放时附加 `MediaItem` 元数据。
- `lib/services/secure_session_storage.dart`：Windows 保留 DPAPI；非 Windows 使用沙盒私有目录 `session.json`。
- `lib/services/recent_songs_service.dart`：解除仅限 Windows 加载最近播放记录的限制。
- `lib/services/app_update_service.dart`：非 Windows 跳过桌面安装器与 `cmd`/`open` 调用。

### 响应式手机端 UI（`width < 600`）
- `lib/pages/music_shell.dart`：`PopScope` 安卓返回键处理、顶部品牌栏与账号胶囊、底部 MiniPlayer、4 Tab 底部导航栏、底部队列弹窗锚定。
- `lib/widgets/play_queue_panel.dart`：手机端底部抽屉弹窗与常显移出队列按钮。
- `lib/widgets/song_row.dart` & `lib/widgets/song_panel.dart`：单击播歌、隐藏序号/专辑/时长列、常显 `⋮` 底部操作菜单。
- `lib/widgets/now_playing_page.dart`：顶部收起按钮、非 Windows 隐藏桌面歌词开关、双行播放控制栏。
- `lib/pages/library_page.dart`、`collection_detail_page.dart`、`search_page.dart`、`recommendation_page.dart`、`settings_page.dart`：横向滚动标签栏、防窄屏溢出、隐藏桌面专属设置、关闭手机端搜索页自动弹键盘。
- `lib/widgets/login_dialog.dart`、`app_dialog.dart`、`app_notice.dart`：软键盘滚动防溢出、状态栏/挖孔屏避让。

---

## 六、未来重启 Android 开发的架构建议

本分支目前采用的是**“同文件响应式兼容”**（在桌面端页面文件里写 `if (isMobile)` 分支），适合快速验证效果，但**不适合长期双端并行迭代**——否则后续精细调整手机手势或桌面大屏交互时容易互相误伤。

未来若决定正式长期维护 Android 版，建议第一步先做 **UI 物理分离**：
```text
lib/
├── controllers/       # 共享：播放、歌单、搜索、推荐、账号、主题
├── data/              # 共享：仓库层
├── models/            # 共享：数据模型
├── services/          # 共享：音源 API、音频播放、存储、歌词
├── theme/             # 共享：主题色与明暗模式
├── pages/ & widgets/  # 仅 Windows 桌面端 UI（恢复干净）
└── mobile/            # 独立 Android 手机端 UI（按原生手游/音乐手感独立设计）
```
在 `lib/app.dart` 中根据平台分流到 `mobile/mobile_shell.dart` 或 `pages/music_shell.dart`，即可实现“底层逻辑改一次两端生效，UI 改动互不干扰”。

---

## 七、本次封存前的验证记录

- `dart format`：19 个改动文件全部格式化完成。
- `flutter analyze --no-pub`：改动文件 0 错误（仅原有 `lib/widgets/glass.dart:271` 存在 1 条 `info` 提示）。
- 核心单测：`test/player_controller_test.dart` 与 `test/storage_test.dart` **35/35 全部通过**。
- Windows 回归构建：`cmd /c "scripts\build_windows.bat --no-pause"` 通过（`EXIT_CODE=0`）。
- Android 打包：`flutter build apk --release --target-platform android-arm64` 通过，生成 `build/app/outputs/flutter-apk/app-release.apk`（`31.91 MB`）。
