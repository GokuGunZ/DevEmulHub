import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'git.dart';
import 'models.dart';
import 'static_server.dart';

enum JobStatus { queued, building, failed }

class _Job {
  JobStatus status = JobStatus.queued;
  bool cancelled = false;
  Process? process;
  final log = StringBuffer('In attesa del proprio turno...\n');
}

class _Cancelled implements Exception {}

/// Error whose message is meant for the person using the hub.
class HubError implements Exception {
  HubError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Installed versions, their local servers and the build queue.
class Hub {
  Hub(this.store, this.port) {
    for (final p in store.projects) {
      _repos[p.id] = GitRepo(p, store.repoDir(p), store.workDir(p));
    }
  }

  final Store store;
  final int port;
  final _repos = <String, GitRepo>{};
  final _branches = <String, List<Branch>>{};
  final _behind = <int, int?>{};
  final _projectErrors = <String, String>{};
  final _jobs = <int, _Job>{};
  final _servers = <int, List<HttpServer>>{};
  final _serverErrors = <int, String>{};
  Future<void> _queue = Future.value();

  Future<void> start() async {
    for (final v in _installed) {
      await _serve(v);
    }
    unawaited(refresh());
    Timer.periodic(const Duration(minutes: 2), (_) => refresh());
  }

  Iterable<Version> get _installed => store.versions.where((v) =>
      v.installed && store.projects.any((p) => p.id == v.project));

  Project _project(String id) => store.projects.firstWhere((p) => p.id == id,
      orElse: () => throw HubError('Progetto sconosciuto'));

  Version _version(int port) => _installed.firstWhere((v) => v.port == port,
      orElse: () => throw HubError('Versione non installata'));

  Future<void> _serve(Version v) async {
    if (_servers.containsKey(v.port)) return;
    try {
      _servers[v.port] = await listenLocal(v.port, (request) {
        // Only the hub may embed the apps.
        request.response.headers.set('content-security-policy',
            'frame-ancestors http://localhost:$port');
        return serveFile(request, store.buildDir(v));
      });
      _serverErrors.remove(v.port);
    } on SocketException {
      _serverErrors[v.port] =
          'Porta ${v.port} occupata o riservata da Windows.';
    }
  }

  Future<void> refresh() =>
      Future.wait([for (final p in store.projects) _refreshProject(p)]);

  Future<void> _refreshProject(Project p) async {
    try {
      final repo = _repos[p.id]!;
      await repo.fetch();
      final branches = _branches[p.id] = await repo.branches();
      for (final v in _installed.where((v) => v.project == p.id).toList()) {
        final head = branches.where((b) => b.name == v.branch).firstOrNull;
        _behind[v.port] = head == null || v.commit == null
            ? null
            : await repo.commitsBetween(v.commit!, head.commit);
      }
      _projectErrors.remove(p.id);
    } catch (e) {
      _projectErrors[p.id] = '$e'.replaceFirst('Exception: ', '');
    }
  }

  Map<String, dynamic> state() => {
        'projects': [
          for (final p in store.projects)
            {
              'id': p.id,
              'name': p.name,
              'error': _projectErrors[p.id],
              'branches': _branches[p.id],
              'versions': [
                for (final v in _installed.where((v) => v.project == p.id))
                  {
                    ...v.toJson(),
                    'behind': _behind[v.port],
                    'job': _jobs[v.port]?.status.name,
                    'error': _serverErrors[v.port],
                  },
              ],
            },
        ],
      };

  String log(int port) => _jobs[port]?.log.toString() ?? '';

  /// Installs [branch] if needed and queues a build of its latest commit.
  Future<int> build(String projectId, String branch) async {
    final project = _project(projectId);
    final known = _branches[projectId] ?? const [];
    if (!known.any((b) => b.name == branch)) {
      throw HubError('Il branch "$branch" non esiste più');
    }
    final version = await store.install(project, branch, port + 1, isPortFree);
    await _serve(version);
    final current = _jobs[version.port]?.status;
    if (current != JobStatus.queued && current != JobStatus.building) {
      final job = _jobs[version.port] = _Job();
      // One at a time: builds share the checkout and are heavy.
      _queue = _queue.then((_) => _run(project, version, job));
    }
    return version.port;
  }

  Future<void> _run(Project project, Version version, _Job job) async {
    final outDir = '${store.buildDir(version)}.new';
    void check() {
      if (job.cancelled) throw _Cancelled();
    }

    try {
      check();
      job.status = JobStatus.building;
      final repo = _repos[project.id]!;
      final work = store.workDir(project);

      job.log.writeln('Scarico ${version.branch}...');
      await repo.fetch();
      final branches = _branches[project.id] = await repo.branches();
      final head = branches.where((b) => b.name == version.branch).firstOrNull;
      if (head == null) throw HubError('Il branch non esiste più');
      check();
      await repo.checkout(head.commit);
      for (final MapEntry(key: target, value: origin)
          in project.files.entries) {
        if (!File(origin).existsSync()) {
          throw HubError('File mancante: $origin');
        }
        File('$work/$target').parent.createSync(recursive: true);
        File(origin).copySync('$work/$target');
      }
      await _delete(outDir);
      Directory(outDir).parent.createSync(recursive: true);
      check();

      final command = project.type.buildCommand(outDir);
      job.log.writeln('> ${command.join(' ')}');
      final process = job.process = await Process.start(
          command.first, command.sublist(1),
          workingDirectory: work, runInShell: true);
      await process.stdin.close();
      const decoder = Utf8Decoder(allowMalformed: true);
      await Future.wait([
        process.stdout.transform(decoder).forEach(job.log.write),
        process.stderr.transform(decoder).forEach(job.log.write),
      ]);
      final exitCode = await process.exitCode;
      check();
      if (exitCode != 0 || !File('$outDir/index.html').existsSync()) {
        throw HubError('Build fallita (codice $exitCode)');
      }

      await _delete(store.buildDir(version));
      await _retry(() => Directory(outDir).rename(store.buildDir(version)));
      version
        ..commit = head.commit
        ..appVersion = project.type.readVersion(work)
        ..builtAt = DateTime.now().toUtc().toIso8601String();
      store.save();
      _behind[version.port] = 0;
      if (_jobs[version.port] == job) _jobs.remove(version.port);
    } on _Cancelled {
      if (_jobs[version.port] == job) _jobs.remove(version.port);
    } catch (e) {
      job.status = JobStatus.failed;
      job.log.writeln('\n${'$e'.replaceFirst('Exception: ', '')}');
    }
  }

  Future<void> cancel(int port) async {
    final job = _jobs[port];
    if (job == null || job.status == JobStatus.failed) return;
    job.cancelled = true;
    final process = job.process;
    if (process != null) {
      // Flutter runs several child processes: end the whole tree.
      await Process.run('taskkill', ['/PID', '${process.pid}', '/T', '/F']);
    }
  }

  /// Drops the build but keeps the port, hence session and cache.
  Future<void> remove(int port) async {
    final version = _version(port);
    final status = _jobs[port]?.status;
    if (status == JobStatus.queued || status == JobStatus.building) {
      throw HubError('Annulla prima la build in corso');
    }
    _jobs.remove(port);
    for (final server in _servers.remove(port) ?? const <HttpServer>[]) {
      await server.close(force: true);
    }
    await _delete(store.buildDir(version));
    version
      ..installed = false
      ..commit = null
      ..appVersion = null
      ..builtAt = null;
    store.save();
  }

  Future<void> stop() async {
    for (final port in _jobs.keys.toList()) {
      await cancel(port);
    }
  }

  Future<void> _delete(String dir) async {
    if (Directory(dir).existsSync()) {
      await _retry(() => Directory(dir).delete(recursive: true));
    }
  }

  /// Windows refuses to move or delete files that are being served.
  Future<void> _retry(Future<void> Function() action) async {
    for (var attempt = 1;; attempt++) {
      try {
        return await action();
      } on FileSystemException {
        if (attempt == 10) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
  }
}
