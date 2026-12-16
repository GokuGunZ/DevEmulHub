import 'dart:io';

const _mimeTypes = {
  'html': 'text/html; charset=utf-8',
  'js': 'text/javascript; charset=utf-8',
  'mjs': 'text/javascript; charset=utf-8',
  'json': 'application/json; charset=utf-8',
  'css': 'text/css; charset=utf-8',
  'wasm': 'application/wasm',
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'webp': 'image/webp',
  'svg': 'image/svg+xml',
  'ico': 'image/x-icon',
  'ttf': 'font/ttf',
  'otf': 'font/otf',
  'woff2': 'font/woff2',
};

/// False if [port] is taken, or in a range that Windows reserves for itself.
Future<bool> isPortFree(int port) async {
  try {
    await (await ServerSocket.bind(InternetAddress.loopbackIPv4, port)).close();
    return true;
  } on SocketException {
    return false;
  }
}

/// Listens on loopback only, on both IPv4 and IPv6 because `localhost` may
/// resolve to either.
Future<List<HttpServer>> listenLocal(
    int port, Future<void> Function(HttpRequest) handler) async {
  final servers = [await HttpServer.bind(InternetAddress.loopbackIPv4, port)];
  try {
    servers.add(await HttpServer.bind(InternetAddress.loopbackIPv6, port,
        v6Only: true));
  } on SocketException {
    // IPv6 is off or the port is taken there: IPv4 is enough.
  }
  for (final server in servers) {
    // Dart forbids framing by default; each handler sets its own rule instead.
    server.defaultResponseHeaders.removeAll('x-frame-options');
    server.listen((request) async {
      try {
        // Refuse other host names, so no website can reach us through DNS.
        if (request.headers.value('host') != 'localhost:$port') {
          request.response.statusCode = HttpStatus.misdirectedRequest;
        } else {
          await handler(request);
        }
      } catch (_) {
        try {
          request.response.statusCode = HttpStatus.internalServerError;
        } catch (_) {
          // Headers already sent.
        }
      }
      try {
        await request.response.close();
      } catch (_) {
        // The browser gave up on this request.
      }
    });
  }
  return servers;
}

Future<void> serveFile(HttpRequest request, String rootDir) async {
  final response = request.response;
  final List<String> segments;
  try {
    segments = [...request.uri.pathSegments];
  } on FormatException {
    response.statusCode = HttpStatus.badRequest;
    return;
  }
  if (segments.isEmpty) segments.add('');
  if (segments.last.isEmpty) segments.last = 'index.html';
  final unsafe = segments.any((s) =>
      s == '..' || s.contains('/') || s.contains(r'\') || s.contains(':'));
  final file = File('$rootDir/${segments.join('/')}');
  final stat = unsafe ? null : file.statSync();
  if (stat == null || stat.type != FileSystemEntityType.file) {
    response.statusCode = HttpStatus.notFound;
    return;
  }

  // Always revalidated, so a new build shows up on the next load.
  final etag = '"${stat.size}-${stat.modified.millisecondsSinceEpoch}"';
  response.headers
    ..set('cache-control', 'no-cache')
    ..set('etag', etag);
  if (request.headers.value('if-none-match') == etag) {
    response.statusCode = HttpStatus.notModified;
    return;
  }
  final extension = segments.last.split('.').last.toLowerCase();
  response.headers.set('content-type',
      _mimeTypes[extension] ?? 'application/octet-stream');
  response.contentLength = stat.size;
  if (request.method != 'HEAD') await response.addStream(file.openRead());
}
