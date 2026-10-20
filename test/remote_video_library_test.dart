import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/app_paths.dart';
import 'package:qynx_qbank/src/data/remote_video_library.dart';
import 'package:qynx_qbank/src/data/video_library.dart';
import 'package:qynx_qbank/src/domain/video_catalog.dart';

void main() {
  test('remote and local copies share an ID and inferred topic', () {
    final entries = RemoteVideoLibrary.parseCatalog([
      {'key': 'videos/pathoma/81 Ischemic Heart Disease.mp4', 'size': 123},
      {'key': 'videos/boardsBeyond/Cardiology/Atrial fibrillation.mp4', 'size': 456},
      {'key': 'Sketchy/Micro/Bacteria/Neisseria meningitidis.mp4', 'size': 100},
      {'key': 'Sketchy/Pharm/Cardiovascular/Antiarrhythmics.mp4', 'size': 200},
      {'key': 'Pathoma/81 Ischemic Heart Disease.mp4', 'size': 123},
      {'key': 'Boards and Beyond/Cardiology/Atrial fibrillation.mp4', 'size': 456},
      {'key': 'My/Clinical lectures/Cardiology/Heart sounds.mp4', 'size': 500},
      {'key': 'videos/personal/ECG practice/12 lead.mp4', 'size': 400},
    ]);
    expect(entries, hasLength(8));
    expect(entries.first.video.id,
        LibraryVideo.idFor(VideoSource.pathoma, '81 Ischemic Heart Disease.mp4'));
    expect(entries.first.video.section, VideoCatalog.pathoma[7]);
    expect(entries[1].video.section, 'Cardiology');
    expect(entries[1].video.topic, 'ECG & arrhythmias');
    expect(entries[2].video.source, VideoSource.sketchyMicro);
    expect(entries[2].video.section, 'Bacteria');
    expect(entries[3].video.source, VideoSource.sketchyPharm);
    expect(entries[4].video.source, VideoSource.pathoma);
    expect(entries[5].video.source, VideoSource.boardsBeyond);
    expect(entries[6].video.source, VideoSource.personal);
    expect(entries[6].video.section, 'Clinical lectures');
    expect(entries[6].video.topic, 'Cardiology');
    expect(entries[7].video.section, 'ECG practice');
    expect(entries[7].video.topic, 'Videos');
  });

  test('malformed and unrecognized keys are excluded from the catalog', () {
    final entries = RemoteVideoLibrary.parseCatalog([
      {'key': 'videos/pathoma/../secret.mp4', 'size': 1},
      {'key': 'private/secret.mp4', 'size': 1},
      {'key': 'videos/unknown/video.mp4', 'size': 1},
      {'key': 'videos/pathoma/notes.txt', 'size': 1},
      {'key': 'videos/sketchyMicro/Bacteria/Untitled.mp4', 'size': -1},
      {'key': 'Sketchy/../secret.mp4', 'size': 1},
      {'key': 'Sketchy/notes.txt', 'size': 1},
      {'key': 'sketchy/Neisseria.mp4', 'size': 1},
      {'key': 'My/unfiled.mp4', 'size': 1},
      {'key': 'videos/personal/unfiled.mp4', 'size': 1},
      {'key': 'videos/sketchyMicro/Bacteria/Neisseria.mp4', 'size': 5},
    ]);
    expect(entries, hasLength(1));
    expect(entries.single.video.section, 'Bacteria');
  });

  test('remote category corrections persist without storing video bytes', () async {
    final temp = await Directory.systemTemp.createTemp('neo-remote-categories-');
    try {
      final paths = await AppPaths.create(
          supportDirectory: Directory('${temp.path}/support'));
      final video = RemoteVideoLibrary.parseCatalog([
        {'key': 'videos/sketchyMicro/Unknown lecture.mp4', 'size': 1000000},
      ]).single.video;
      final library = VideoLibrary(paths);
      expect(video.section, 'Needs review');
      await library.saveRemoteCategory(video,
          section: 'Bacteria', topic: 'Gram-positive cocci');
      final saved = await VideoLibrary(paths).remoteCategories();
      expect(saved[video.id], {
        'section': 'Bacteria', 'topic': 'Gram-positive cocci',
      });
      expect(await library.load(), isEmpty);
    } finally {
      await temp.delete(recursive: true);
    }
  });
}
