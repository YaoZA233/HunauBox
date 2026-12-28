import 'dart:io';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Retrieves and caches the avatar belonging to the currently authenticated
/// Chaoxing UID. It never accepts an arbitrary UID from the UI.
class ChaoxingAvatarService {
  ChaoxingAvatarService({Dio? dio, CampusCookieJar? cookieJar})
    : _dio = dio,
      _cookieJar = cookieJar;

  final Dio? _dio;
  final CampusCookieJar? _cookieJar;

  static const _uidKey = 'profile.chaoxing_avatar_uid';
  static const _pathKey = 'profile.chaoxing_avatar_path';

  Future<String?> loadOrFetch() async {
    if (kIsWeb) return null;
    final uid = _currentUid();
    if (uid == null) {
      if (kDebugMode) {
        debugPrint('Chaoxing avatar: no UID cookie after WebView sync');
      }
      return null;
    }

    final prefs = await SharedPreferences.getInstance();
    final cachedUid = prefs.getString(_uidKey);
    final cachedPath = prefs.getString(_pathKey);
    if (cachedUid == uid &&
        cachedPath != null &&
        await File(cachedPath).exists()) {
      return cachedPath;
    }

    final dio = _dio;
    if (dio == null) return null;
    try {
      var uri = Uri.parse(
        'https://photo.chaoxing.com/p/${Uri.encodeComponent(uid)}_100',
      );
      for (var attempt = 0; attempt < 5; attempt++) {
        final response = await dio.get<List<int>>(
          uri.toString(),
          options: Options(
            responseType: ResponseType.bytes,
            followRedirects: false,
            validateStatus: (status) => status != null && status < 500,
          ),
        );
        if ([301, 302, 303, 307, 308].contains(response.statusCode)) {
          final location = response.headers.value('location');
          if (location == null) {
            if (kDebugMode) {
              debugPrint('Chaoxing avatar: redirect had no location');
            }
            return null;
          }
          final next = uri.resolve(location);
          if (next.scheme != 'https' ||
              next.userInfo.isNotEmpty ||
              next.host.toLowerCase() != 'photo.chaoxing.com') {
            if (kDebugMode) {
              debugPrint(
                'Chaoxing avatar: rejected redirect to an untrusted host',
              );
            }
            return null;
          }
          uri = next;
          continue;
        }
        final contentType = response.headers.value('content-type') ?? '';
        final bytes = response.data;
        if (response.statusCode != 200 ||
            !contentType.toLowerCase().startsWith('image/') ||
            bytes == null ||
            bytes.isEmpty) {
          if (kDebugMode) {
            debugPrint(
              'Chaoxing avatar: rejected response '
              'status=${response.statusCode}, contentType=$contentType, '
              'bytes=${bytes?.length ?? 0}',
            );
          }
          return null;
        }

        final directory = await getApplicationDocumentsDirectory();
        final cacheDirectory = Directory('${directory.path}/profile');
        await cacheDirectory.create(recursive: true);
        final path = '${cacheDirectory.path}/chaoxing_avatar_$uid.jpg';
        await File(path).writeAsBytes(bytes, flush: true);
        await prefs.setString(_uidKey, uid);
        await prefs.setString(_pathKey, path);
        if (kDebugMode) {
          debugPrint('Chaoxing avatar: cached image successfully');
        }
        return path;
      }
      if (kDebugMode) {
        debugPrint('Chaoxing avatar: redirect limit reached');
      }
    } catch (error) {
      // Never include URLs or cookie values in diagnostics: the URL contains UID.
      if (kDebugMode) {
        debugPrint('Chaoxing avatar: request failed (${error.runtimeType})');
      }
    }
    return null;
  }

  /// Reads the Chaoxing session cookie through the jar's URI-aware API.
  ///
  /// UID is a Chaoxing session identity, not the university SSO/TGC cookie.
  /// The login service can legitimately persist it as a host-only cookie on
  /// passport2.chaoxing.com or as a domain cookie on .chaoxing.com, so an
  /// exact `CampusCookie.domain` comparison is incorrect.
  String? _currentUid() {
    final jar = _cookieJar;
    if (jar == null) return null;
    for (final name in const ['UID', '_uid']) {
      final cookie = jar.getCookie('passport2.chaoxing.com', name);
      final value = cookie?.value.trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }

  @visibleForTesting
  static String? resolveUid(CampusCookieJar jar) {
    for (final name in const ['UID', '_uid']) {
      final cookie = jar.getCookie('passport2.chaoxing.com', name);
      final value = cookie?.value.trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }
}
