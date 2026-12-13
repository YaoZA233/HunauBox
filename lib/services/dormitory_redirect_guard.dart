import 'package:dio/dio.dart';

/// Keep the dormitory OAuth redirect chain within its expected HTTPS origins.
/// The core's OAuth implementation follows redirects manually with a Referer.
class DormitoryRedirectGuard extends Interceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    String? referer;
    for (final entry in options.headers.entries) {
      if (entry.key.toLowerCase() == 'referer') {
        referer = entry.value?.toString();
        break;
      }
    }
    final from = Uri.tryParse(referer ?? '');
    final fromDorm = from?.host == 'gy.hunau.edu.cn';
    final fromDormOAuth =
        from?.host == 'auth.chaoxing.com' &&
        from?.path == '/connect/oauth2/authorize' &&
        from?.queryParameters['appid'] == '38dd1e4799a442628765c36f825e9a31';
    if (fromDorm || fromDormOAuth) {
      final target = options.uri;
      final trusted =
          target.scheme == 'https' &&
          target.port == 443 &&
          target.userInfo.isEmpty &&
          const {'auth.chaoxing.com', 'gy.hunau.edu.cn'}.contains(target.host);
      if (!trusted) {
        handler.reject(
          DioException(
            requestOptions: options,
            error: StateError('拒绝宿舍认证跳转到非预期地址'),
          ),
        );
        return;
      }
    }
    handler.next(options);
  }
}
