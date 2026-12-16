import 'dart:convert';
import 'dart:io';

import 'hub.dart';
import 'static_server.dart';

/// Serves the hub page and its API.
Future<void> startHubServer(Hub hub, String webDir) async {
  final origin = 'http://localhost:${hub.port}';

  await listenLocal(hub.port, (request) async {
    final response = request.response;
    final path = request.uri.path;
    response.headers
      ..set('x-frame-options', 'DENY')
      ..set('content-security-policy',
          "default-src 'self'; frame-src http://localhost:*");

    if (!path.startsWith('/api/')) return serveFile(request, webDir);

    response.headers.contentType = ContentType.json;
    void reply(Object? body) => response.write(jsonEncode(body));

    if (request.method == 'GET') {
      switch (path) {
        case '/api/ping':
          return reply('devemulhub');
        case '/api/state':
          return reply(hub.state());
        case '/api/log':
          return reply(hub.log(
              int.tryParse(request.uri.queryParameters['port'] ?? '') ?? 0));
      }
    } else if (request.method == 'POST') {
      // Only the hub page may act: not websites, nor the apps it hosts.
      if (request.headers.value('origin') != origin) {
        response.statusCode = HttpStatus.forbidden;
        return reply({'error': 'Origine non consentita'});
      }
      try {
        final body = jsonDecode(await utf8.decodeStream(request))
            as Map<String, dynamic>;
        switch (path) {
          case '/api/build':
            return reply({
              'port': await hub.build(
                  body['project'] as String, body['branch'] as String),
            });
          case '/api/cancel':
            await hub.cancel(body['port'] as int);
            return reply({});
          case '/api/remove':
            await hub.remove(body['port'] as int);
            return reply({});
          case '/api/refresh':
            await hub.refresh();
            return reply({});
        }
      } on HubError catch (e) {
        response.statusCode = HttpStatus.conflict;
        return reply({'error': e.message});
      }
    }
    response.statusCode = HttpStatus.notFound;
    reply({'error': 'Non trovato'});
  });
}
