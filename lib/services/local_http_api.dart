import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// A GET endpoint with an explicit, bounded query contract.
class LocalCampusQueryRoute {
  LocalCampusQueryRoute({
    required Set<String> requiredParameters,
    Set<String> optionalParameters = const {},
    required this.handle,
  }) : requiredParameters = Set.unmodifiable(requiredParameters),
       optionalParameters = Set.unmodifiable(optionalParameters) {
    if (this.requiredParameters
            .intersection(this.optionalParameters)
            .isNotEmpty ||
        {
          ...this.requiredParameters,
          ...this.optionalParameters,
        }.any((name) => !RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(name))) {
      throw ArgumentError('Invalid query parameter configuration');
    }
  }
  final Set<String> requiredParameters;
  final Set<String> optionalParameters;
  final Future<Object?> Function(Map<String, String>) handle;
}

/// A JSON POST operation with a fixed set of string fields.
class LocalCampusJsonRoute {
  LocalCampusJsonRoute({
    required Set<String> requiredFields,
    Set<String> optionalFields = const {},
    required this.handle,
  }) : requiredFields = Set.unmodifiable(requiredFields),
       optionalFields = Set.unmodifiable(optionalFields) {
    if (this.requiredFields.intersection(this.optionalFields).isNotEmpty ||
        {
          ...this.requiredFields,
          ...this.optionalFields,
        }.any((name) => !RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(name))) {
      throw ArgumentError('Invalid JSON field configuration');
    }
  }
  final Set<String> requiredFields;
  final Set<String> optionalFields;
  final Future<Object?> Function(Map<String, String>) handle;
}

class LocalCampusConflict implements Exception {
  const LocalCampusConflict();
}

/// Signals that a syntactically valid query has invalid values.
class LocalCampusBadRequest implements Exception {
  const LocalCampusBadRequest();
}

/// Static content supplied by the host for a same-origin web client.
class LocalCampusWebAsset {
  LocalCampusWebAsset({required this.contentType, required List<int> bytes})
    : bytes = List.unmodifiable(bytes);
  final ContentType contentType;
  final List<int> bytes;
}

/// An opt-in local bridge for native and hosted same-origin clients.
///
/// The host supplies already configured local operations. It must keep the
/// capability secret private and close the server when the session ends.
class LocalCampusHttpApi {
  LocalCampusHttpApi._(
    this._server,
    this.accessToken,
    this._handlers,
    this._queryHandlers,
    this._jsonHandlers,
    this._onClose,
    this._webAssets,
  );

  final HttpServer _server;
  final String accessToken;
  final Map<String, Future<Object?> Function()> _handlers;
  final Map<String, LocalCampusQueryRoute> _queryHandlers;
  final Map<String, LocalCampusJsonRoute> _jsonHandlers;
  final Future<void> Function()? _onClose;
  final Map<String, LocalCampusWebAsset> _webAssets;
  final Set<Future<void>> _activeRequests = {};
  Future<void>? _closing;

  int get port => _server.port;

  static Future<LocalCampusHttpApi> start({
    required Map<String, Future<Object?> Function()> handlers,
    Map<String, LocalCampusQueryRoute> queryHandlers = const {},
    Map<String, LocalCampusJsonRoute> jsonHandlers = const {},
    Future<void> Function()? onClose,
    Map<String, LocalCampusWebAsset> webAssets = const {},
  }) async {
    if (handlers.keys.any(queryHandlers.containsKey)) {
      throw ArgumentError('Duplicate API path');
    }
    for (final path in [
      ...handlers.keys,
      ...queryHandlers.keys,
      ...jsonHandlers.keys,
    ]) {
      if (!RegExp(r'^/v1/[a-z][a-z0-9-]*$').hasMatch(path)) {
        throw ArgumentError.value(path, 'handlers', 'Invalid API path');
      }
    }
    for (final path in webAssets.keys) {
      if (path == '/v1' ||
          path.startsWith('/v1/') ||
          !RegExp(
            r'^/(?:[a-zA-Z0-9_-]+(?:\.[a-zA-Z0-9_-]+)?(?:/[a-zA-Z0-9_-]+(?:\.[a-zA-Z0-9_-]+)?)*)?$',
          ).hasMatch(path)) {
        throw ArgumentError.value(path, 'webAssets', 'Invalid asset path');
      }
    }
    final random = Random.secure();
    final token = base64UrlEncode(
      List<int>.generate(32, (_) => random.nextInt(256)),
    ).replaceAll('=', '');
    final server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
      shared: false,
    );
    final api = LocalCampusHttpApi._(
      server,
      token,
      Map.unmodifiable(handlers),
      Map.unmodifiable(queryHandlers),
      Map.unmodifiable(jsonHandlers),
      onClose,
      Map.unmodifiable(webAssets),
    );
    server.listen((request) {
      late final Future<void> operation;
      operation = api._handle(request).catchError((Object _, StackTrace __) {
        // Closing the listener can interrupt the response stream.
      });
      api._activeRequests.add(operation);
      operation.then((_) => api._activeRequests.remove(operation));
    });
    return api;
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.headers.set('X-Content-Type-Options', 'nosniff');
    try {
      final host = request.headers.value(HttpHeaders.hostHeader);
      final origin = request.headers.value('origin');
      final sameOrigin = origin == 'http://127.0.0.1:$port';
      if (host != '127.0.0.1:$port' ||
          (origin != null && !(_webAssets.isNotEmpty && sameOrigin))) {
        response.statusCode = HttpStatus.forbidden;
        response.write(jsonEncode({'error': 'forbidden'}));
      } else if (request.method == 'GET' &&
          !request.uri.hasQuery &&
          _webAssets.containsKey(request.uri.path)) {
        final asset = _webAssets[request.uri.path]!;
        response.headers.contentType = asset.contentType;
        response.headers.set(
          'Content-Security-Policy',
          "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'",
        );
        response.headers.set('X-Frame-Options', 'DENY');
        response.headers.set('Referrer-Policy', 'no-referrer');
        response.add(asset.bytes);
      } else if (request.headers.value(HttpHeaders.authorizationHeader) !=
          'Bearer $accessToken') {
        response.statusCode = HttpStatus.unauthorized;
        response.write(jsonEncode({'error': 'unauthorized'}));
      } else if (request.method == 'POST' &&
          _jsonHandlers.containsKey(request.uri.path)) {
        final route = _jsonHandlers[request.uri.path]!;
        if (request.uri.hasQuery ||
            request.headers.contentType?.mimeType != 'application/json') {
          throw const LocalCampusBadRequest();
        }
        var tooLarge = request.contentLength > 4096;
        final bytes = await request
            .fold<List<int>>([], (buffer, chunk) {
              if (buffer.length + chunk.length > 4096) tooLarge = true;
              if (!tooLarge) buffer.addAll(chunk);
              return buffer;
            })
            .timeout(
              const Duration(seconds: 10),
              onTimeout: () => throw const LocalCampusBadRequest(),
            );
        if (tooLarge) throw const LocalCampusBadRequest();
        final Object? decoded;
        try {
          decoded = jsonDecode(utf8.decode(bytes));
        } catch (_) {
          throw const LocalCampusBadRequest();
        }
        if (decoded is! Map<String, dynamic>) {
          throw const LocalCampusBadRequest();
        }
        final Map<String, dynamic> body = decoded;
        final allowed = {...route.requiredFields, ...route.optionalFields};
        if (body.keys.any((key) => !allowed.contains(key)) ||
            route.requiredFields.any((key) => !body.containsKey(key)) ||
            body.values.any(
              (value) =>
                  value is! String ||
                  value.trim().isEmpty ||
                  value.length > 256,
            )) {
          throw const LocalCampusBadRequest();
        }
        final data = await route.handle(
          Map.unmodifiable(body.cast<String, String>()),
        );
        response.write(jsonEncode({'data': data}));
      } else if (request.method != 'GET') {
        response.statusCode = HttpStatus.methodNotAllowed;
        response.headers.set(
          HttpHeaders.allowHeader,
          _jsonHandlers.containsKey(request.uri.path) ? 'POST' : 'GET',
        );
        response.write(jsonEncode({'error': 'method_not_allowed'}));
      } else if (_queryHandlers[request.uri.path] case final route?) {
        final query = request.uri.queryParametersAll;
        final allowed = {
          ...route.requiredParameters,
          ...route.optionalParameters,
        };
        if (request.uri.query.length > 2048 ||
            query.keys.any((key) => !allowed.contains(key)) ||
            route.requiredParameters.any((key) => !query.containsKey(key)) ||
            query.values.any(
              (values) =>
                  values.length != 1 ||
                  values.single.trim().isEmpty ||
                  values.single.length > 256,
            )) {
          throw const LocalCampusBadRequest();
        }
        final data = await route.handle(
          Map.unmodifiable(
            query.map((key, values) => MapEntry(key, values.single)),
          ),
        );
        response.write(jsonEncode({'data': data}));
      } else if (request.uri.hasQuery ||
          !_handlers.containsKey(request.uri.path)) {
        response.statusCode = HttpStatus.notFound;
        response.write(jsonEncode({'error': 'not_found'}));
      } else {
        final data = await _handlers[request.uri.path]!();
        response.write(jsonEncode({'data': data}));
      }
    } on LocalCampusConflict {
      response.statusCode = HttpStatus.conflict;
      response.write(jsonEncode({'error': 'operation_in_progress'}));
    } on LocalCampusBadRequest {
      response.statusCode = HttpStatus.badRequest;
      response.write(jsonEncode({'error': 'invalid_request'}));
    } catch (_) {
      response.statusCode = HttpStatus.internalServerError;
      response.write(jsonEncode({'error': 'operation_failed'}));
    } finally {
      try {
        await response.close();
      } catch (_) {
        // A forced shutdown may have already closed the client connection.
      }
    }
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    await _server.close(force: true);
    try {
      await Future.wait(_activeRequests.toList());
    } finally {
      await _onClose?.call();
    }
  }
}
