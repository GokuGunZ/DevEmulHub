import 'dart:io';

/// What the hub must know about a technology to build it. Supporting another
/// one means adding an implementation here and registering it below.
abstract class ProjectType {
  const ProjectType();

  /// Command run in the checkout. It must leave a static site in [outDir].
  List<String> buildCommand(String outDir);

  /// Version declared by the checkout in [dir], if there is one.
  String? readVersion(String dir);
}

class FlutterProject extends ProjectType {
  const FlutterProject();

  @override
  List<String> buildCommand(String outDir) => [
        'flutter', 'build', 'web', '--release',
        // A service worker would keep serving the previous build.
        '--pwa-strategy=none',
        '--no-web-resources-cdn',
        '-o', outDir,
      ];

  @override
  String? readVersion(String dir) {
    final file = File('$dir/pubspec.yaml');
    if (!file.existsSync()) return null;
    return RegExp(r'^version:\s*(\S+)', multiLine: true)
        .firstMatch(file.readAsStringSync())
        ?.group(1);
  }
}

const projectTypes = <String, ProjectType>{'flutter': FlutterProject()};
