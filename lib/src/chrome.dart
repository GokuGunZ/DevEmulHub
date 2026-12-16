import 'dart:io';

String _findChrome() {
  for (final variable in ['ProgramFiles', 'ProgramFiles(x86)', 'LOCALAPPDATA']) {
    final path =
        '${Platform.environment[variable]}\\Google\\Chrome\\Application\\chrome.exe';
    if (File(path).existsSync()) return path;
  }
  throw const FileSystemException('Google Chrome non trovato');
}

/// Opens [url] in a window of its own, on a profile used only by the hub.
/// Completes when every window of that profile is closed.
Future<void> openChrome(String url, String profileDir) async {
  final process = await Process.start(_findChrome(), [
    '--app=$url',
    '--user-data-dir=$profileDir',
    '--no-first-run',
    '--no-default-browser-check',
    '--disable-background-mode',
  ]);
  process.stdout.drain<void>();
  process.stderr.drain<void>();
  await process.exitCode;
  // If that Chrome was already running, ours only handed over the URL. Chrome
  // keeps this file for as long as the profile is in use.
  while (File('$profileDir\\lockfile').existsSync()) {
    await Future<void>.delayed(const Duration(seconds: 1));
  }
}
