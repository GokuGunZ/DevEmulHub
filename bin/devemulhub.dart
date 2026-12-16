import 'dart:convert';
import 'dart:io';

import 'package:devemulhub/src/chrome.dart';
import 'package:devemulhub/src/hub.dart';
import 'package:devemulhub/src/hub_server.dart';
import 'package:devemulhub/src/models.dart';

/// Usage: devemulhub [--root=DIR] [--port=N] [--no-browser]
/// Versions take the ports after the hub's own.
Future<void> main(List<String> args) async {
  String option(String name, String fallback) => args
      .firstWhere((a) => a.startsWith('--$name='), orElse: () => '--$name=$fallback')
      .substring(name.length + 3);

  final root = option('root', '${Platform.environment['USERPROFILE']}\\DevEmulHub');
  final port = int.parse(option('port', '8800'));
  final url = 'http://localhost:$port/';

  try {
    final store = Store(root)..load();
    final hub = Hub(store, port);
    try {
      await startHubServer(hub, _webDir());
    } on SocketException {
      if (!await _isHub(url)) {
        throw HubError('La porta $port è occupata o riservata da Windows. '
            'Il README spiega come cambiarla.');
      }
      await openChrome(url, store.chromeProfile);
      exit(0);
    }
    await hub.start();
    if (args.contains('--no-browser')) {
      stdout.writeln('DevEmulHub: $url');
      return;
    }
    await openChrome(url, store.chromeProfile);
    await hub.stop();
    exit(0);
  } catch (e) {
    stderr.writeln(e);
    if (!args.contains('--no-browser')) await _showError('$e');
    exit(1);
  }
}

/// `web/` sits next to the installed exe, or in the package when run by dart.
String _webDir() {
  final exe = File(Platform.resolvedExecutable);
  final compiled = exe.uri.pathSegments.last != 'dart.exe';
  return compiled
      ? '${exe.parent.path}\\web'
      : File.fromUri(Platform.script.resolve('../web')).path;
}

Future<bool> _isHub(String url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
  try {
    final response =
        await (await client.getUrl(Uri.parse('${url}api/ping'))).close();
    return await utf8.decodeStream(response) == '"devemulhub"';
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}

/// The hub runs without a console, so startup errors need a dialog.
Future<void> _showError(String message) => Process.run(
      'powershell',
      [
        '-NoProfile',
        '-Command',
        'Add-Type -AssemblyName System.Windows.Forms; [void]'
            "[System.Windows.Forms.MessageBox]::Show(\$env:DEVEMULHUB_ERROR, 'DevEmulHub', 'OK', 'Error')",
      ],
      environment: {'DEVEMULHUB_ERROR': message},
    );
