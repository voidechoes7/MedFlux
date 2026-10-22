import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/app_paths.dart';
import 'package:path/path.dart' as p;

void main() {
  test('rebases an iOS-style stale content path onto the current container',
      () async {
    final support = await Directory.systemTemp.createTemp('neo_paths_');
    addTearDown(() => support.delete(recursive: true));

    final paths = await AppPaths.create(supportDirectory: support);
    final current = paths.step1VersionDirectory('step1-test-version');
    await current.create(recursive: true);

    final resolved = await paths.resolveInstalledContentPath(
      storedPath:
          '/private/var/mobile/Containers/Data/Application/OLD/Library/Application Support/neo_qbank/content/step1/versions/step1-test-version',
      contentVersion: 'step1-test-version',
    );

    expect(resolved, current.path);
    expect(
      resolved,
      p.join(
        support.path,
        'neo_qbank',
        'content',
        'step1',
        'versions',
        'step1-test-version',
      ),
    );
  });

  test('keeps the stored path when no preserved local package exists', () async {
    final support = await Directory.systemTemp.createTemp('neo_paths_');
    addTearDown(() => support.delete(recursive: true));

    final paths = await AppPaths.create(supportDirectory: support);
    const stored = '/external/package/location';

    expect(
      await paths.resolveInstalledContentPath(
        storedPath: stored,
        contentVersion: 'missing-version',
      ),
      stored,
    );
  });
}
