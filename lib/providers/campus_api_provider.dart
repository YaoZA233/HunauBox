import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_logger.dart';
import '../services/dormitory_redirect_guard.dart';
import '../services/secure_storage_helper.dart';

/// Bridges [SharedPreferences] to [KeyValueStore] from `chilleast_core`.
class SharedPreferencesKeyValueStore implements KeyValueStore {
  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  @override
  Future<String?> getString(String key) async => (await _prefs).getString(key);

  @override
  Future<void> setString(String key, String value) async {
    await (await _prefs).setString(key, value);
  }

  @override
  Future<void> remove(String key) async {
    await (await _prefs).remove(key);
  }
}

/// Bridges [SecureStorageHelper] to [CredentialStore] from `chilleast_core`.
///
/// Only touches the campus SSO keys (`user` / `pwd`), leaving tuition and
/// physical fitness credentials intact when clearing campus credentials.
class SecureStorageCredentialStore implements CredentialStore {
  SecureStorageCredentialStore(this._helper, {FlutterSecureStorage? raw})
    : _raw = raw ?? const FlutterSecureStorage();

  final SecureStorageHelper _helper;
  final FlutterSecureStorage _raw;

  @override
  Future<CampusCredentials?> readCredentials() async {
    final username = await _helper.getUsername();
    final password = await _helper.getPassword();
    if (username == null ||
        username.trim().isEmpty ||
        password == null ||
        password.isEmpty) {
      return null;
    }
    return CampusCredentials(username: username.trim(), password: password);
  }

  @override
  Future<void> saveCredentials(CampusCredentials credentials) async {
    await _helper.saveUsername(credentials.username);
    await _helper.savePassword(credentials.password);
  }

  @override
  Future<void> clearCredentials() async {
    await _raw.delete(key: 'user');
    await _raw.delete(key: 'pwd');
  }
}

/// Routes [CampusLogLevel] messages from `chilleast_core` to [AppLogger].
void appCampusLogger(CampusLogLevel level, String message) {
  final logger = AppLogger.instance;
  switch (level) {
    case CampusLogLevel.debug:
      logger.d(message);
    case CampusLogLevel.info:
      logger.i(message);
    case CampusLogLevel.warning:
      logger.w(message);
    case CampusLogLevel.error:
      logger.e(message);
  }
}

final secureStorageHelperProvider = Provider<SecureStorageHelper>(
  (ref) => SecureStorageHelper(),
);

final keyValueStoreProvider = Provider<KeyValueStore>(
  (ref) => SharedPreferencesKeyValueStore(),
);

final credentialStoreProvider = Provider<CredentialStore>(
  (ref) => SecureStorageCredentialStore(ref.watch(secureStorageHelperProvider)),
);

final campusLoggerProvider = Provider<CampusLogger>((ref) => appCampusLogger);

final authGatewayProvider = Provider<AuthGateway>((ref) {
  final logger = ref.watch(campusLoggerProvider);
  return HunauAuthGateway(
    clientFactory: (jar) => CampusHttpClient(cookieJar: jar, logger: logger),
  );
});

final campusApiProvider = Provider<CampusApi>((ref) {
  final api = CampusApi(
    keyValueStore: ref.watch(keyValueStoreProvider),
    authGateway: ref.watch(authGatewayProvider),
    credentialStore: ref.watch(credentialStoreProvider),
    logger: ref.watch(campusLoggerProvider),
  );
  api.sessionDio.dio.interceptors.insert(0, DormitoryRedirectGuard());
  return api;
});

final campusSessionManagerProvider = Provider<CampusSessionManager>(
  (ref) => ref.watch(campusApiProvider).sessionManager,
);

final sessionDioProvider = Provider<SessionDio>(
  (ref) => ref.watch(campusApiProvider).sessionDio,
);
