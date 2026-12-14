import 'dart:io' as io;

import 'package:chilleast_core/chilleast_core.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as webview;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_constants.dart';
import '../providers/campus_api_provider.dart';
import 'app_logger.dart';

final appCookieManagerProvider = Provider<AppCookieManager>((ref) {
  final api = ref.watch(campusApiProvider);
  return AppCookieManager(
    campusCookieJar: api.cookieJar,
    keyValueStore: ref.watch(keyValueStoreProvider),
    onPersist: api.sessionManager.persistCookies,
  );
});

/// Bridges [CampusCookieJar] (used by `chilleast_core` / Dio) and
/// `InAppWebView`'s native cookie store.
class AppCookieManager {
  AppCookieManager({
    required CampusCookieJar campusCookieJar,
    KeyValueStore? keyValueStore,
    Future<void> Function()? onPersist,
  }) : _campusCookieJar = campusCookieJar,
       _keyValueStore = keyValueStore,
       _onPersist = onPersist,
       dioCookieJar = JarBackedCookieStore(campusCookieJar);

  final CampusCookieJar _campusCookieJar;
  final KeyValueStore? _keyValueStore;
  final Future<void> Function()? _onPersist;
  final CookieJar dioCookieJar;

  webview.CookieManager get _webViewCookieManager =>
      webview.CookieManager.instance();

  bool _initialized = false;
  Future<void>? _initializing;
  final _logger = AppLogger.instance;

  Future<void> initialize() {
    if (_initialized) return Future.value();
    return _initializing ??= _initialize().whenComplete(() {
      _initializing = null;
    });
  }

  Future<void> _initialize() async {
    if (_campusCookieJar.isEmpty && _keyValueStore != null) {
      try {
        final raw = await _keyValueStore.getString(
          CampusSessionManager.defaultCookieStorageKey,
        );
        if (raw != null && raw.isNotEmpty) {
          final restored = CampusCookieJar.fromJsonString(raw);
          _campusCookieJar.setCookies(restored.allCookies);
        }
      } catch (e) {
        _logger.w('Failed to restore CampusCookieJar: $e');
      }
    }
    _initialized = true;
  }

  Future<void> replaceWebViewSession(List<String> urls) async {
    await initialize();
    await _clearWebViewCookies(urls);
    for (final url in urls) {
      await syncMultiDomainCookiesToWebView(url, throwOnFailure: true);
    }
  }

  Future<void> _clearWebViewCookies(Iterable<String> urls) async {
    final deleted = <String>{};
    for (final url in urls) {
      final host = Uri.parse(url).host;
      final nativeCookies = await _webViewCookieManager.getCookies(
        url: webview.WebUri(url),
      );
      for (final native in nativeCookies) {
        final paths = <String>{native.path ?? '/'};
        if (native.name == 'TGC') paths.addAll(['/', '/cas', '/cas/']);
        final scopes = <String?>{native.domain};
        if (native.domain == null) {
          scopes.addAll([host, '.$host']);
        }
        for (final path in paths) {
          for (final scope in scopes) {
            final key = '$host|$scope|$path|${native.name}';
            if (!deleted.add(key)) continue;
            await _webViewCookieManager.deleteCookie(
              url: webview.WebUri(url),
              name: native.name,
              domain: scope,
              path: path,
            );
          }
        }
      }
    }
  }

  Future<void> _publishWebViewCookie(String url, io.Cookie cookie) async {
    final saved = await _webViewCookieManager.setCookie(
      url: webview.WebUri(url),
      name: cookie.name,
      value: cookie.value,
      domain: cookie.domain,
      path: cookie.path ?? '/',
      isSecure: cookie.secure,
      isHttpOnly: cookie.httpOnly,
      expiresDate: cookie.expires?.millisecondsSinceEpoch,
      sameSite: const {
        io.SameSite.lax: webview.HTTPCookieSameSitePolicy.LAX,
        io.SameSite.strict: webview.HTTPCookieSameSitePolicy.STRICT,
        io.SameSite.none: webview.HTTPCookieSameSitePolicy.NONE,
      }[cookie.sameSite],
    );
    if (!saved) throw StateError('认证 Cookie 未能同步到 WebView');
  }

  Future<void> syncMultiDomainCookiesFromWebView([
    String? currentUrl,
    List<String>? onlyUrls,
  ]) async {
    await initialize();
    final domains =
        onlyUrls?.toList() ??
        <String>[
          AppConstants.ssoBaseUrl,
          '${AppConstants.ssoBaseUrl}/cas/',
          AppConstants.ssoLoginUrl,
          '${AppConstants.ssoBaseUrl}/authn/',
          AppConstants.ssoMainPage,
          AppConstants.xgxtBaseUrl,
          AppConstants.xgxtWapUrl,
          AppConstants.xgxtQuestionnaireListUrl,
          AppConstants.portalBaseUrl,
          AppConstants.webvpnBaseUrl,
          AppConstants.sunshineBaseUrl,
          '${AppConstants.sunshineBaseUrl}/form.aspx',
          'https://bxpt.hunau.edu.cn',
          'https://bxpt.hunau.edu.cn/relax/',
          'https://passport2.chaoxing.com',
          'https://auth.chaoxing.com',
          'https://notice.chaoxing.com',
          'https://hd.chaoxing.com',
          'https://office.chaoxing.com',
          'https://mooc1.chaoxing.com',
          'https://mooc1-api.chaoxing.com',
          'https://mooc-res2.chaoxing.com',
          'https://reserve.chaoxing.com',
          'https://v1.chaoxing.com',
          'https://photo.chaoxing.com',
          'https://p.cldisk.com',
          'https://ananas.chaoxing.com',
          'https://fin-serv.hunau.edu.cn',
        ];

    if (onlyUrls == null && currentUrl != null && currentUrl.isNotEmpty) {
      final host = Uri.parse(currentUrl).host;
      domains.removeWhere((url) => Uri.parse(url).host != host);
    }

    if (currentUrl != null &&
        currentUrl.isNotEmpty &&
        !domains.contains(currentUrl)) {
      domains.add(currentUrl);
    }

    for (final domain in domains) {
      try {
        final cookies = await _webViewCookieManager.getCookies(
          url: webview.WebUri(domain),
        );
        for (final cookie in cookies) {
          final dioCookie = io.Cookie(cookie.name, cookie.value)
            ..domain = cookie.domain
            ..path = cookie.path ?? (cookie.name == 'TGC' ? '/cas' : '/')
            ..secure = cookie.isSecure ?? false
            ..httpOnly = cookie.isHttpOnly ?? false;
          if (cookie.expiresDate != null) {
            dioCookie.expires = DateTime.fromMillisecondsSinceEpoch(
              cookie.expiresDate!,
              isUtc: true,
            );
          }
          if (Uri.parse(domain).host ==
                  Uri.parse(AppConstants.ssoBaseUrl).host &&
              dioCookie.name == 'TGC' &&
              dioCookie.path!.startsWith('/cas')) {
            final previous = await dioCookieJar.loadForRequest(
              Uri.parse(AppConstants.ssoLoginUrl),
            );
            for (final old in previous) {
              if (old.name != 'TGC' ||
                  (old.path == dioCookie.path &&
                      old.domain == dioCookie.domain)) {
                continue;
              }
              final expired = io.Cookie(old.name, '')
                ..domain = old.domain
                ..path = old.path ?? '/'
                ..maxAge = 0
                ..expires = DateTime.utc(1970);
              await dioCookieJar.saveFromResponse(
                Uri.parse(AppConstants.ssoLoginUrl),
                [expired],
              );
            }
          }
          await dioCookieJar.saveFromResponse(Uri.parse(domain), [dioCookie]);

          if (domain.contains('webvpn.hunau.edu.cn') &&
              (cookie.name.contains('vpn_ticket') ||
                  cookie.name.contains('webvpn_key'))) {
            final mirroredCookie = io.Cookie(cookie.name, cookie.value)
              ..domain = 'portal.hunau.edu.cn'
              ..path = '/'
              ..httpOnly = true;
            await dioCookieJar.saveFromResponse(
              Uri.parse(AppConstants.portalBaseUrl),
              [mirroredCookie],
            );
          }
        }
      } catch (e) {
        _logger.w('Failed to sync cookies from $domain: $e');
      }
    }

    await _onPersist?.call();
  }

  Future<void> syncMultiDomainCookiesToWebView(
    String url, {
    bool throwOnFailure = false,
  }) async {
    await initialize();
    try {
      final requestedUri = Uri.parse(url);
      final urls = <String>{url};
      if (requestedUri.host == Uri.parse(AppConstants.ssoBaseUrl).host) {
        urls.addAll([
          '${AppConstants.ssoBaseUrl}/cas/',
          AppConstants.ssoLoginUrl,
          '${AppConstants.ssoBaseUrl}/authn/',
          AppConstants.ssoMainPage,
        ]);
      }
      final written = <String>{};
      for (final targetUrl in urls) {
        final cookies = await dioCookieJar.loadForRequest(Uri.parse(targetUrl));
        for (final cookie in cookies) {
          final key = '${cookie.domain}|${cookie.path}|${cookie.name}';
          if (!written.add(key)) continue;
          await _publishWebViewCookie(targetUrl, cookie);
        }
      }
    } catch (e) {
      _logger.w('Failed to sync cookies to WebView for $url: $e');
      if (throwOnFailure) rethrow;
    }
  }

  Future<void> injectAllChaoxingCookies() async {
    await initialize();
    const domains = [
      'http://chaoxing.com',
      'https://chaoxing.com',
      'https://passport2.chaoxing.com',
      'https://auth.chaoxing.com',
      'https://notice.chaoxing.com',
      'http://notice.chaoxing.com',
      'https://hd.chaoxing.com',
      'http://hd.chaoxing.com',
      'https://office.chaoxing.com',
      'http://office.chaoxing.com',
      'https://mooc1.chaoxing.com',
      'http://mooc1.chaoxing.com',
      'https://mooc1-api.chaoxing.com',
      'https://mooc-res2.chaoxing.com',
      'https://photo.chaoxing.com',
      'https://p.cldisk.com',
      'https://ananas.chaoxing.com',
      'https://fin-serv.hunau.edu.cn',
    ];
    for (final domain in domains) {
      await syncMultiDomainCookiesToWebView(domain);
    }
  }

  Future<void> clearAllCookies() async {
    await initialize();
    await dioCookieJar.deleteAll();
    await _webViewCookieManager.deleteAllCookies();
    await _onPersist?.call();
  }

  Future<String?> getCookieValue(String url, String name) async {
    try {
      final cookies = await dioCookieJar.loadForRequest(Uri.parse(url));
      for (final cookie in cookies) {
        if (cookie.name == name) return cookie.value;
      }
    } catch (e) {
      _logger.w('Failed to get cookie $name for $url: $e');
    }
    return null;
  }

  /// Returns the session cookie only for Chaoxing image hosts. The URL is
  /// validated here so callers cannot accidentally forward these credentials
  /// to an unrelated image server.
  Future<String?> getChaoxingImageCookieHeader(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https') return null;
    final host = uri.host.toLowerCase();
    final allowedHost =
        host == 'chaoxing.com' ||
        host.endsWith('.chaoxing.com') ||
        host == 'cldisk.com' ||
        host.endsWith('.cldisk.com');
    if (!allowedHost) return null;

    try {
      await initialize();
      final cookies = await dioCookieJar.loadForRequest(uri);
      if (cookies.isEmpty) return null;
      return cookies
          .map((cookie) => '${cookie.name}=${cookie.value}')
          .join('; ');
    } catch (e) {
      _logger.w('Failed to load Chaoxing image cookies for $host: $e');
      return null;
    }
  }
}
