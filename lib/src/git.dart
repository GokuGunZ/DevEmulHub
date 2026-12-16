import 'dart:convert';
import 'dart:io';

import 'models.dart';

class Branch {
  Branch(this.name, this.commit, this.date, this.subject);
  final String name;
  final String commit;
  final String date;
  final String subject;

  Map<String, dynamic> toJson() =>
      {'name': name, 'commit': commit, 'date': date, 'subject': subject};
}

/// The hub's own bare copy of a project plus one checkout used for builds.
/// The user's working folder is only ever read.
class GitRepo {
  GitRepo(this.project, this.repoDir, this.workDir);

  final Project project;
  final String repoDir;
  final String workDir;
  Future<void> _lastFetch = Future.value();

  Future<String> _git(String dir, List<String> args) async {
    final result = await Process.run(
      'git',
      ['-C', dir, '-c', 'core.longpaths=true', ...args],
      environment: {'GIT_TERMINAL_PROMPT': '0'},
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (result.exitCode != 0) {
      throw Exception('git ${args.first}: ${(result.stderr as String).trim()}');
    }
    return (result.stdout as String).trim();
  }

  /// Fetches never overlap: git would fail on its own lock files.
  Future<void> fetch() {
    final next = _lastFetch.catchError((_) {}).then((_) => _fetch());
    _lastFetch = next;
    return next;
  }

  Future<void> _fetch() async {
    if (!File('$repoDir/HEAD').existsSync()) {
      Directory(repoDir).createSync(recursive: true);
      await _git(repoDir, ['init', '--bare', '-q']);
    }
    await _git(repoDir, [
      'fetch', '--prune', '--no-tags', '-q', '--', //
      project.source, '+refs/heads/*:refs/heads/*',
    ]);
  }

  Future<List<Branch>> branches() async {
    final out = await _git(repoDir, [
      'for-each-ref', '--sort=-committerdate', 'refs/heads', //
      '--format=%(refname:lstrip=2)%09%(objectname)%09'
          '%(committerdate:iso-strict)%09%(contents:subject)',
    ]);
    return [
      for (final line in const LineSplitter().convert(out))
        if (line.split('\t') case [final n, final c, final d, ...final s])
          Branch(n, c, d, s.join('\t')),
    ];
  }

  /// Commits in [to] missing from [from]; null if [from] no longer exists.
  Future<int?> commitsBetween(String from, String to) async {
    try {
      return int.parse(
          await _git(repoDir, ['rev-list', '--count', '$from..$to']));
    } catch (_) {
      return null;
    }
  }

  /// Puts the build checkout on [commit]. Ignored files stay, so later builds
  /// reuse the toolchain caches.
  Future<void> checkout(String commit) async {
    if (File('$workDir/.git').existsSync()) {
      await _git(workDir, ['checkout', '-q', '--force', '--detach', commit]);
      await _git(workDir, ['clean', '-fdq']);
    } else {
      await _git(repoDir, ['worktree', 'prune']);
      await _git(repoDir, [
        'worktree', 'add', '--force', '--detach', workDir, commit, //
      ]);
    }
  }
}
