import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class AppPaths {
  const AppPaths._({required this.root});

  final Directory root;

  Directory get userDirectory => Directory(p.join(root.path, 'user'));
  Directory get contentDirectory => Directory(p.join(root.path, 'content'));
  Directory get stagingDirectory => Directory(p.join(root.path, 'staging'));
  Directory get backupDirectory => Directory(p.join(root.path, 'backups'));
  File get userDatabase => File(p.join(userDirectory.path, 'user.db'));

  Directory step1VersionDirectory(String contentVersion) => Directory(
        p.join(contentDirectory.path, 'step1', 'versions', contentVersion),
      );

  Directory assessmentVersionDirectory(int slot, String contentVersion) =>
      Directory(p.join(contentDirectory.path, 'assessment-$slot', 'versions', contentVersion));

  /// iOS may move an app's data container after a re-sign or update. Persisted
  /// absolute paths then contain an obsolete container UUID even though the
  /// files were preserved at the same relative location in the new container.
  Future<String> resolveInstalledContentPath({
    required String storedPath,
    required String contentVersion,
    int? assessmentSlot,
    String? contentKind,
  }) async {
    final kind = contentKind ??
        (assessmentSlot == null ? 'step1' : 'assessment-$assessmentSlot');
    final current = Directory(p.join(contentDirectory.path, kind,
        'versions', contentVersion));
    return await current.exists() ? current.path : storedPath;
  }

  static Future<AppPaths> create({Directory? supportDirectory}) async {
    final support = supportDirectory ?? await getApplicationSupportDirectory();
    final paths =
        AppPaths._(root: Directory(p.join(support.path, 'neo_qbank')));
    for (final directory in [
      paths.root,
      paths.userDirectory,
      paths.contentDirectory,
      paths.stagingDirectory,
      paths.backupDirectory,
    ]) {
      await directory.create(recursive: true);
    }
    return paths;
  }
}
