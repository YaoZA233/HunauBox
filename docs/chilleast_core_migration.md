# chilleast_core 接入架构说明

HUNAUBox 通过 Git 依赖引入纯 Dart SDK [`chilleast_core`](https://github.com/SoilZhu/chilleast_core)（`v0.2.0`），统一承担校园统一认证、会话管理与主流校园系统协议解析，端侧只保留宿主端口适配、UI/本地存储与独有业务。

## 1. 组合根与宿主端口

入口位于 [`lib/providers/campus_api_provider.dart`](../lib/providers/campus_api_provider.dart)：

- `SharedPreferencesKeyValueStore`：将 `shared_preferences` 适配为 `KeyValueStore`。
- `SecureStorageCredentialStore`：将 `SecureStorageHelper`（`flutter_secure_storage`）适配为 `CredentialStore`（登出时仅清理校园 SSO 的 `user` / `pwd`，保留体测与学费凭据）。
- `appCampusLogger`：将 `CampusLogLevel` 路由到 `AppLogger`。
- `campusApiProvider`：装配唯一的 `CampusApi` 组合根，并向全应用暴露 `campusSessionManagerProvider` 与 `sessionDioProvider`。

## 2. 会话与 WebView Cookie 同步

- 所有已收口的校园业务网关直接共享 `CampusApi` 内部的 `SessionDio` 与 `CampusCookieJar`。
- [`lib/services/app_cookie_manager.dart`](../lib/services/app_cookie_manager.dart) 仅保留 `CampusCookieJar`（通过 `JarBackedCookieStore`）与 `InAppWebView` 之间的双向同步能力，不再维护独立的 `PersistCookieJar`。
- 超星课程等复用统一认证的端侧独有服务直接注入 `api.sessionDio.dio`。

## 3. 职责边界

- **由 `chilleast_core` 统一承担**：CAS / 信息门户 / 超星通行证登录与子系统换票、移动教务（课表、成绩、空教室）、超星作业/考试/通知、校园卡与流水、宿舍、电费、阳光服务、报修、请假、问卷。
- **保留在 HUNAUBox 端侧**：
  - 端侧独有校园业务：体测成绩（`physical_fitness_service.dart`）、学费缴纳（`tuition_payment_service.dart`）、超星课程与消息（`chaoxing_course_service.dart`、`chaoxing_messages_service.dart`）、WebVPN 认证与地址转换（`webvpn_auth_service.dart`、`webvpn_url_converter.dart`）。
  - 纯客户端能力：离线缓存（`*_storage.dart`、`*_cache_store.dart`）、ICS 导入导出、本地调课（`timetable_adjustment_service.dart`）、课程通知与实况窗胶囊、AI Agent 与工具编排、天气/测速/应用更新。
