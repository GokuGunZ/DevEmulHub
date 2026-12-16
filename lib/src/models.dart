import 'dart:convert';
import 'dart:io';

import 'project_type.dart';

/// A project listed by the user in `projects.json`.
class Project {
  Project({
    required this.id,
    required this.name,
    required this.type,
    required this.source,
    required this.files,
  });

  factory Project.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String;
    if (!RegExp(r'^[a-z0-9][a-z0-9-]*$').hasMatch(id)) {
      throw FormatException('id non valido: "$id" (usa a-z, 0-9 e -)');
    }
    final typeName = json['type'] as String;
    final type = projectTypes[typeName];
    if (type == null) {
      throw FormatException('$id: tipo "$typeName" non supportato');
    }
    return Project(
      id: id,
      name: json['name'] as String? ?? id,
      type: type,
      source: json['source'] as String,
      files: Map<String, String>.from(json['files'] as Map? ?? const {}),
    );
  }

  final String id;
  final String name;
  final ProjectType type;

  /// Anything `git fetch` accepts: a GitHub URL or a local repository path.
  final String source;

  /// Files that are not in git (such as `.env`): path in the project -> origin.
  final Map<String, String> files;
}

/// A branch installed in the hub. The port is its identity: browsers tie
/// session and cache to it, so it never changes for a given branch.
class Version {
  Version({required this.project, required this.branch, required this.port});

  factory Version.fromJson(Map<String, dynamic> json) => Version(
        project: json['project'] as String,
        branch: json['branch'] as String,
        port: json['port'] as int,
      )
        ..installed = json['installed'] as bool
        ..commit = json['commit'] as String?
        ..appVersion = json['appVersion'] as String?
        ..builtAt = json['builtAt'] as String?;

  final String project;
  final String branch;
  final int port;

  /// False once removed: the entry stays so the branch gets its port back.
  bool installed = true;
  String? commit;
  String? appVersion;
  String? builtAt;

  Map<String, dynamic> toJson() => {
        'project': project,
        'branch': branch,
        'port': port,
        'installed': installed,
        'commit': commit,
        'appVersion': appVersion,
        'builtAt': builtAt,
      };
}

/// Files and folders under the hub data directory.
class Store {
  Store(this.root);

  final String root;
  List<Project> projects = [];
  List<Version> versions = [];

  File get _projectsFile => File('$root/projects.json');
  File get _stateFile => File('$root/state.json');
  String get chromeProfile => '$root\\chrome-profile'.replaceAll('/', r'\');
  String repoDir(Project p) => '$root/repos/${p.id}.git';
  String workDir(Project p) => '$root/work/${p.id}';
  String buildDir(Version v) => '$root/builds/${v.project}/${v.port}';

  void load() {
    if (!_projectsFile.existsSync()) {
      _projectsFile
        ..createSync(recursive: true)
        ..writeAsStringSync('[]\n');
    }
    projects = [
      for (final p in _readList(_projectsFile)) Project.fromJson(p),
    ];
    if (projects.map((p) => p.id).toSet().length != projects.length) {
      throw const FormatException('projects.json contiene id duplicati');
    }
    if (_stateFile.existsSync()) {
      versions = [for (final v in _readList(_stateFile)) Version.fromJson(v)];
    }
  }

  List<Map<String, dynamic>> _readList(File file) {
    // Windows editors may add a BOM, which the JSON parser rejects.
    final text = file.readAsStringSync().replaceFirst('﻿', '');
    return (jsonDecode(text) as List).cast<Map<String, dynamic>>();
  }

  void save() {
    final temp = File('${_stateFile.path}.tmp')
      ..writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(versions));
    temp.renameSync(_stateFile.path);
  }

  /// New branches get the first port from [firstPort] that [isFree] accepts.
  Future<Version> install(Project project, String branch, int firstPort,
      Future<bool> Function(int) isFree) async {
    for (final v in versions) {
      if (v.project == project.id && v.branch == branch) {
        v.installed = true;
        save();
        return v;
      }
    }
    final used = versions.map((v) => v.port).toSet();
    var port = firstPort;
    while (used.contains(port) || !await isFree(port)) {
      port++;
    }
    final version = Version(project: project.id, branch: branch, port: port);
    versions.add(version);
    save();
    return version;
  }
}
