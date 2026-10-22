import 'dart:io';
import 'dart:async';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:qynx_qbank/src/data/app_paths.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/data/content_source.dart';
import 'package:qynx_qbank/src/data/remote_video_library.dart';
import 'package:qynx_qbank/src/data/video_library.dart';
import 'package:qynx_qbank/src/domain/video_catalog.dart';
import 'package:qynx_qbank/src/domain/video_resume.dart';
import 'package:qynx_qbank/src/presentation/widgets/page_frame.dart';

class VideoLibraryPage extends ConsumerStatefulWidget {
  const VideoLibraryPage({super.key});

  @override
  ConsumerState<VideoLibraryPage> createState() => _VideoLibraryPageState();
}

class _VideoLibraryPageState extends ConsumerState<VideoLibraryPage> {
  VideoLibrary? _library;
  List<LibraryVideo> _videos = [];
  final RemoteVideoLibrary _cloud = RemoteVideoLibrary();
  List<RemoteVideo> _remoteVideos = [];
  bool _cloudConnected = false;
  bool _cloudBusy = false;
  Map<String, dynamic> _playback = {};
  VideoSource? _source;
  String? _section;
  String? _topic;
  String _query = '';
  String? _error;
  String? _progress;
  bool _busy = false;
  bool _showAll = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(appControllerProvider, (previous, next) {
      if (previous?.lastSyncAt != next.lastSyncAt && next.lastSyncAt != null) {
        unawaited(_refresh());
      }
    });
    _refresh();
    _refreshCloud();
  }

  List<LibraryVideo> get _allVideos {
    final localIds = _videos.map((video) => video.id).toSet();
    return [..._videos, for (final remote in _remoteVideos)
      if (!localIds.contains(remote.video.id)) remote.video];
  }

  RemoteVideo? _remoteFor(LibraryVideo video) {
    for (final item in _remoteVideos) {
      if (item.video.id == video.id) return item;
    }
    return null;
  }

  bool _isLocal(LibraryVideo video) => _videos.any((item) => item.id == video.id);

  List<String> _sectionsFor(VideoSource source) {
    if (source != VideoSource.personal) return VideoCatalog.sections(source);
    final folders = _allVideos.where((video) => video.source == source)
        .map((video) => video.section).toSet().toList()..sort();
    final hasUnsorted = folders.remove('Needs review');
    return [...folders, if (hasUnsorted) 'Needs review'];
  }

  List<String> _topicsFor(VideoSource source, String section) {
    if (source != VideoSource.personal) return VideoCatalog.topics(source, section);
    final topics = _allVideos.where((video) =>
        video.source == source && video.section == section)
        .map((video) => video.topic).toSet().toList()..sort();
    if (topics.isEmpty) return const ['Videos'];
    return topics;
  }

  Future<void> _refreshCloud() async {
    final endpoint = await _cloud.endpoint();
    if (!mounted) return;
    setState(() { _cloudConnected = endpoint != null; _cloudBusy = endpoint != null; });
    if (endpoint == null) {
      setState(() => _remoteVideos = []);
      return;
    }
    try {
      final videos = await _cloud.catalog();
      final library = _library ?? VideoLibrary(await AppPaths.create());
      final categories = await library.remoteCategories();
      final organized = <RemoteVideo>[];
      for (final remote in videos) {
        var video = remote.video;
        final category = categories[video.id];
        if (category != null) {
          final section = category['section'];
          if (section != null && VideoCatalog.sections(video.source).contains(section)) {
            video = video.inSection(section);
          }
          final topic = category['topic'];
          if (topic != null && VideoCatalog.topics(video.source, video.section).contains(topic)) {
            video = video.inTopic(topic);
          }
        }
        organized.add(RemoteVideo(key: remote.key, video: video));
      }
      if (mounted) {
        setState(() {
          _library = library; _remoteVideos = organized; _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Private library: $error');
    } finally {
      if (mounted) setState(() => _cloudBusy = false);
    }
  }

  Future<void> _configureCloud() async {
    final saved = await _cloud.endpoint();
    if (!mounted) return;
    final endpoint = TextEditingController(text: saved?.toString() ?? '');
    final token = TextEditingController();
    final choice = await showDialog<String>(context: context, builder: (context) =>
      AlertDialog(
        title: const Text('Private video library'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Connect your private HTTPS gateway. Access stays on this device; videos stream when you press Play.'),
            const SizedBox(height: 16),
            TextField(controller: endpoint, keyboardType: TextInputType.url,
              autocorrect: false, decoration: const InputDecoration(
                labelText: 'Gateway HTTPS URL', hintText: 'https://example.workers.dev')),
            const SizedBox(height: 12),
            TextField(controller: token, obscureText: true, autocorrect: false,
              enableSuggestions: false, decoration: const InputDecoration(
                labelText: 'Private access token')),
          ])),
        actions: [
          if (saved != null) TextButton(
            onPressed: () => Navigator.pop(context, 'disconnect'),
            child: const Text('Disconnect')),
          TextButton(onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, 'connect'),
            child: const Text('Connect')),
        ],
      ));
    try {
      if (choice == 'connect') {
        await _cloud.configure(endpoint.text, token.text);
        await _refreshCloud();
      } else if (choice == 'disconnect') {
        await _cloud.disconnect();
        await _refreshCloud();
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      endpoint.dispose(); token.dispose();
    }
  }

  Future<void> _downloadRemote(LibraryVideo video) async {
    final remote = _remoteFor(video);
    if (remote == null || _library == null || _busy) return;
    final confirmed = await showDialog<bool>(context: context, builder: (context) =>
      AlertDialog(title: const Text('Keep this video offline?'),
        content: Text('This will use ${_size(video.size)} of device storage. You can remove the local copy later.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Download')),
        ]));
    if (confirmed != true || !mounted) return;
    setState(() { _busy = true; _error = null; _progress = 'Preparing private download…'; });
    try {
      final url = await _cloud.ticket(remote.key);
      await _library!.downloadRemote(video, url, onProgress: (received, total) {
        if (mounted) {
          setState(() => _progress =
            'Downloading ${_size(received)} of ${_size(total)}');
        }
      });
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = 'Offline download stopped: $error');
    } finally {
      if (mounted) setState(() { _busy = false; _progress = null; });
    }
  }

  Future<void> _refresh() async {
    try {
      final library = _library ?? VideoLibrary(await AppPaths.create());
      final videos = await library.load();
      final playback = await ref.read(appControllerProvider.notifier)
          .reconcileVideoProgress(library);
      if (mounted) {
        setState(() {
          _library = library; _videos = videos; _playback = playback;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<ContentSource?> _pickFolder() async {
    if (Platform.isAndroid) return AndroidContentSource.pick();
    if (Platform.isIOS) return IosContentSource.pick();
    final path = await FilePicker.getDirectoryPath(
        dialogTitle: 'Choose a folder of local videos');
    return path == null ? null : LocalContentSource(Directory(path));
  }

  Future<void> _import() async {
    final source = _source;
    final library = _library;
    if (source == null || library == null || _busy) return;
    String? collection;
    if (source == VideoSource.personal) {
      final name = TextEditingController();
      try {
        collection = await showDialog<String>(context: context, builder: (context) =>
          AlertDialog(
            title: const Text('Name this collection'),
            content: TextField(controller: name, autofocus: true,
              decoration: const InputDecoration(labelText: 'Collection name',
                helperText: 'Videos from the folder you choose appear here.')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context),
                child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(context, name.text.trim()),
                child: const Text('Choose folder')),
            ]));
      } finally {
        name.dispose();
      }
      if (collection == null || !mounted) return;
    }
    ContentSource? folder;
    try {
      folder = await _pickFolder();
      if (folder == null) return;
      setState(() { _busy = true; _error = null; _progress = 'Scanning folder…'; });
      final result = await library.import(source, folder, collection: collection,
        onProgress: (current, total, label) {
          if (mounted) {
            setState(() => _progress = 'Copying $current of $total · $label');
          }
        });
      folder = null; // Import closes the folder grant.
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('${result.added} added · ${result.skipped} already installed'),
        ));
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Video import stopped: $error');
    } finally {
      await folder?.close();
      if (mounted) setState(() { _busy = false; _progress = null; });
    }
  }

  Future<void> _move(LibraryVideo video, String section) async {
    try {
      if (_isLocal(video)) {
        await _library!.moveSection(video, section);
        await _refresh();
      } else {
        await _library!.saveRemoteCategory(video, section: section);
        await _refreshCloud();
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _moveTopic(LibraryVideo video, String topic) async {
    try {
      if (_isLocal(video)) {
        await _library!.moveTopic(video, topic);
        await _refresh();
      } else {
        await _library!.saveRemoteCategory(video,
          section: video.section, topic: topic);
        await _refreshCloud();
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _remove(LibraryVideo video) async {
    final confirm = await showDialog<bool>(context: context, builder: (context) =>
      AlertDialog(title: const Text('Remove local video?'),
        content: Text('Free ${_size(video.size)} by deleting “${video.title}” from this app. Your original folder and private cloud file are untouched.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true),
              child: const Text('Remove')),
        ]));
    if (confirm != true || !mounted) return;
    try {
      await _library!.remove(video, keepPlayback: true);
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not remove device copy: $error');
    }
  }

  Future<void> _manageStorage() async {
    final library = _library;
    if (library == null || _busy) return;
    final installed = List<LibraryVideo>.of(_videos);
    if (installed.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No videos are stored inside this app.')));
      return;
    }
    final selected = <String>{};
    final choice = await showDialog<List<LibraryVideo>>(context: context,
      builder: (context) => StatefulBuilder(builder: (context, update) {
        final count = installed.where((video) => selected.contains(video.id)).toList();
        final bytes = count.fold<int>(0, (sum, video) => sum + video.size);
        return AlertDialog(
          title: const Text('Device video storage'),
          content: SizedBox(width: 520, height: 420,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${installed.length} app copies · ${_size(installed.fold<int>(0, (sum, video) => sum + video.size))}'),
              const SizedBox(height: 8),
              const Text('Choose copies to remove. Originals outside this app and R2 videos stay where they are.'),
              Row(children: [
                TextButton(onPressed: () => update(() => selected.addAll(
                    installed.map((video) => video.id))), child: const Text('Select all')),
                TextButton(onPressed: () => update(selected.clear), child: const Text('Clear')),
              ]),
              Expanded(child: ListView.builder(
                itemCount: installed.length,
                itemBuilder: (context, index) {
                  final video = installed[index];
                  return CheckboxListTile(
                    dense: true,
                    value: selected.contains(video.id),
                    title: Text(video.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${video.source.label} · ${_size(video.size)}'
                        '${_remoteFor(video) == null ? '' : ' · Cloud available'}'),
                    onChanged: (checked) => update(() {
                      if (checked == true) { selected.add(video.id); }
                      else { selected.remove(video.id); }
                    }),
                  );
                })),
            ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(onPressed: count.isEmpty ? null : () => Navigator.pop(context, count),
              child: Text('Review ${_size(bytes)}')),
          ],
        );
      }));
    if (choice == null || choice.isEmpty || !mounted) return;
    final bytes = choice.fold<int>(0, (sum, video) => sum + video.size);
    final confirmed = await showDialog<bool>(context: context, builder: (context) =>
      AlertDialog(title: const Text('Remove app copies?'),
        content: Text('Remove ${choice.length} videos from this device and free about ${_size(bytes)}? Original imported files and cloud objects will remain. Playback progress is kept.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove copies')),
        ]));
    if (confirmed != true || !mounted) return;
    setState(() { _busy = true; _error = null; _progress = 'Removing app copies…'; });
    try {
      final reclaimed = await library.removeCopies(choice);
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Freed ${_size(reclaimed)} on this device.')));
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not remove device copies: $error');
    } finally {
      if (mounted) setState(() { _busy = false; _progress = null; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final source = _source;
    final scheme = Theme.of(context).colorScheme;
    final recent = _allVideos.where((video) =>
        _playback[video.id] is Map &&
        ((_playback[video.id] as Map)['position'] as num? ?? 0) > 0)
        .toList()..sort((a, b) =>
          '${(_playback[b.id] as Map)['updatedAt'] ?? ''}'.compareTo(
          '${(_playback[a.id] as Map)['updatedAt'] ?? ''}'));
    final videos = _allVideos.where((video) =>
        video.source == source &&
        (_query.isNotEmpty || _showAll || _section == null || video.section == _section) &&
        (_query.isNotEmpty || _showAll || _topic == null || video.topic == _topic) &&
        (video.title.toLowerCase().contains(_query.toLowerCase()) ||
            video.originalPath.toLowerCase().contains(_query.toLowerCase()))).toList()
      ..sort((a, b) => _videoCompare(source!, a, b));
    return PageFrame(
      title: source == null ? 'Video library' : source.label,
      subtitle: source == null
          ? 'Your local and private cloud videos, organized by source and topic.'
          : 'Stream privately or keep selected videos on this device.',
      actions: [
        TextButton.icon(onPressed: _busy ? null : _manageStorage,
          icon: const Icon(Icons.storage_outlined), label: const Text('Device storage')),
        TextButton.icon(onPressed: _cloudBusy ? null : _configureCloud,
          icon: Icon(_cloudConnected ? Icons.cloud_done_outlined : Icons.cloud_outlined),
          label: Text(_cloudConnected ? 'Cloud connected' : 'Connect cloud')),
        if (_cloudConnected) IconButton(
          tooltip: 'Refresh private video catalog',
          onPressed: _cloudBusy ? null : _refreshCloud,
          icon: const Icon(Icons.refresh_rounded)),
        if (source != null) TextButton.icon(
          onPressed: _busy ? null : () => setState(() {
            _source = null; _section = null; _topic = null; _query = ''; _showAll = false;
          }),
          icon: const Icon(Icons.arrow_back_rounded),
          label: const Text('All sources'),
        ),
        if (source != null) FilledButton.icon(
          onPressed: _busy ? null : _import,
          icon: const Icon(Icons.create_new_folder_outlined),
          label: Text(source == VideoSource.personal
              ? 'Import collection' : 'Import folder'),
        ),
      ],
      children: [
        if (_error != null) ...[
          Card(color: scheme.errorContainer,
            child: Padding(padding: const EdgeInsets.all(16),
              child: SelectableText(_error!))),
          const SizedBox(height: 16),
        ],
        if (_progress != null || _cloudBusy) ...[
          const LinearProgressIndicator(),
          const SizedBox(height: 8),
          Text(_progress ?? 'Loading private catalog…', maxLines: 2, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 18),
        ],
        if (source == null) ...[
          _glass(context, Padding(
            padding: const EdgeInsets.all(25),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.play_circle_outline_rounded, size: 38,
                    color: scheme.primary),
                const SizedBox(height: 12),
                Text('Study at your pace',
                    style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 6),
            const Text('Pathoma, Sketchy Micro and Pharm, Boards & Beyond, and your own private folders. '
                'Empty sections are ready whenever you add more videos.'),
              ]))),
          const SizedBox(height: 20),
          if (recent.isNotEmpty) ...[
            Text('Continue watching',
              style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 10),
            Card(child: ListTile(
              leading: Icon(Icons.play_circle_filled_rounded,
                color: scheme.primary, size: 38),
              title: Text(recent.first.title, maxLines: 2),
              subtitle: Text('${recent.first.source.label} · ${recent.first.topic} · ${(_videoProgress(recent.first) * 100).round()}% watched'),
              trailing: const Icon(Icons.arrow_forward_rounded),
              onTap: () => _openVideo(recent.first),
            )),
            const SizedBox(height: 18),
          ],
          LayoutBuilder(builder: (context, constraints) {
            final width = constraints.maxWidth;
            final columns = width >= 980 ? 4 : width >= 590 ? 2 : 1;
            return Wrap(spacing: 12, runSpacing: 12, children: [
              for (final entry in VideoSource.values)
                SizedBox(width: (width - 12 * (columns - 1)) / columns,
                  child: Card(clipBehavior: Clip.antiAlias,
                    child: InkWell(onTap: () => setState(() { _source = entry; _section = null; _topic = null; _showAll = false; }),
                      child: Padding(padding: const EdgeInsets.all(22),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(_icon(entry), size: 32, color: scheme.primary),
                            const SizedBox(height: 16),
                            Text(entry.label,
                                style: Theme.of(context).textTheme.titleLarge),
                            const SizedBox(height: 5),
                            Text(entry.description, maxLines: 2),
                            const SizedBox(height: 14),
                            Text('${_allVideos.where((v) => v.source == entry).length} available · ${_videos.where((v) => v.source == entry).length} offline',
                                style: TextStyle(color: scheme.primary)),
                          ]))))),
            ]);
          }),
        ] else ...[
          _glass(context, Padding(
            padding: const EdgeInsets.all(20),
            child: Row(children: [
              Icon(_icon(source), size: 34, color: scheme.primary),
              const SizedBox(width: 16),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(source.label,
                    style: Theme.of(context).textTheme.titleLarge),
                  Text('${_allVideos.where((v) => v.source == source).length} available · ${_videos.where((v) => v.source == source).length} offline',
                    style: TextStyle(color: scheme.onSurfaceVariant)),
                ])),
            ]))),
          const SizedBox(height: 18),
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Search this source',
            ),
            onChanged: (value) => setState(() { _query = value; _topic = null; }),
          ),
          const SizedBox(height: 14),
          if (_query.isEmpty) Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton(onPressed: () => setState(() {
                _section = null; _topic = null; _showAll = false;
              }), child: const Text('All topics')),
              if (_showAll) ...[
                const Icon(Icons.chevron_right_rounded, size: 18),
                Text('All videos', style: TextStyle(color: scheme.primary,
                  fontWeight: FontWeight.w700)),
              ] else if (_section != null) ...[
                const Icon(Icons.chevron_right_rounded, size: 18),
                TextButton(onPressed: () => setState(() => _topic = null),
                  child: Text(_section!)),
              ],
              if (_topic != null) ...[
                const Icon(Icons.chevron_right_rounded, size: 18),
                Text(_topic!, style: TextStyle(color: scheme.primary,
                  fontWeight: FontWeight.w700)),
              ],
            ]),
          const SizedBox(height: 10),
          if (_query.isEmpty && _section == null && !_showAll) ...[            Text('Browse ${source.label}',
              style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(source == VideoSource.personal
                ? 'Each collection under My/ appears here when it has videos.'
                : 'Choose a subject to see its study topics.',
              style: TextStyle(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            _tileGrid(context, [
              _topicCard(context, 'All videos',
                _allVideos.where((v) => v.source == source).length,
                () => setState(() { _showAll = true; _section = null; _topic = null; }),
                icon: Icons.all_inclusive_rounded),
              for (final section in _sectionsFor(source))
                _topicCard(context, section,
                  _allVideos.where((v) => v.source == source &&
                    v.section == section).length,
                  () => setState(() { _section = section; _topic = null; }),
                  icon: _sectionIcon(source, section)),
            ]),
          ] else if (_query.isEmpty && _topic == null && !_showAll) ...[
            Text(_section!, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(source == VideoSource.personal
                ? 'Browse videos in this folder and its subfolders.'
                : 'Select a topic. Unrecognized titles stay in Needs review.',
              style: TextStyle(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            _tileGrid(context, [
              for (final topic in _topicsFor(source, _section!))
                _topicCard(context, topic,
                  _allVideos.where((v) => v.source == source &&
                    v.section == _section && v.topic == topic).length,
                  () => setState(() => _topic = topic)),
            ]),
          ] else ...[
            Text(_showAll ? 'All videos' : (_query.isEmpty ? _topic! : 'Search results'),
              style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
          if (videos.isEmpty)
              Card(child: Padding(padding: const EdgeInsets.all(22),
                child: Text(_query.isEmpty
                  ? source == VideoSource.personal
                      ? 'No videos here yet. Upload to My/<folder>/ in private R2 or import a local collection.'
                      : 'No videos in this topic yet. Import a folder to add them.'
                  : 'No matching videos. Try another title.')))
            else
              for (final video in videos)
                Card(child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 7),
                  leading: CircleAvatar(backgroundColor: scheme.primaryContainer,
                    child: Icon(Icons.play_arrow_rounded,
                      color: scheme.onPrimaryContainer)),
                  title: Text(video.title, maxLines: 2,
                    overflow: TextOverflow.ellipsis),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${_isLocal(video) ? 'Offline' : 'Stream'} · ${video.section} · ${video.topic} · ${_size(video.size)} · ${(_videoProgress(video) * 100).round()}% watched',
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 5),
                      LinearProgressIndicator(
                        value: _videoProgress(video),
                        minHeight: 3,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ],
                  ),
                  onTap: () => _openVideo(video),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Organize video',
                    onSelected: (value) {
                      if (value == '_download') {
                        _downloadRemote(video);
                      } else if (value == '_remove') {
                        _remove(video);
                      } else if (value.startsWith('topic|')) {
                        _moveTopic(video, value.substring(6));
                      } else if (value.startsWith('section|')) {
                        _move(video, value.substring(8));
                      }
                    },
                    itemBuilder: (_) => [
                      if (!_isLocal(video) && _remoteFor(video) != null)
                        const PopupMenuItem(value: '_download',
                          child: Text('Download for offline use')),
                      if (source != VideoSource.personal) ...[
                        const PopupMenuItem(enabled: false,
                            child: Text('Move to topic')),
                        for (final topic in VideoCatalog.topics(source, video.section))
                          PopupMenuItem(value: 'topic|$topic', child: Text(topic)),
                        const PopupMenuDivider(),
                        const PopupMenuItem(enabled: false,
                            child: Text('Move to subject')),
                        for (final section in VideoCatalog.sections(source))
                          PopupMenuItem(value: 'section|$section', child: Text(section)),
                      ],
                      if (_isLocal(video)) ...[
                        const PopupMenuDivider(),
                        const PopupMenuItem(value: '_remove',
                            child: Text('Remove from this device')),
                      ],
                    ],
                  ),
                )),
          ],
          const SizedBox(height: 12),
          const Text('Offline videos stay on this device. Cloud videos stream only when played. '
              'Unrecognized titles appear under Needs review and can be organized here.'),
        ],
      ],
    );
  }

  double _videoProgress(LibraryVideo video) {
    final record = _playback[video.id];
    if (record is! Map) return 0;
    final position = (record['position'] as num?)?.toDouble() ?? 0;
    final duration = (record['duration'] as num?)?.toDouble() ?? 0;
    if (duration <= 0) return 0;
    return (position / duration).clamp(0.0, 1.0);
  }

  int _videoNumber(LibraryVideo video) {
    final match = RegExp(r'(?<!\d)(\d{1,4})(?!\d)')
        .firstMatch(video.title) ??
      RegExp(r'(?<!\d)(\d{1,4})(?!\d)')
        .firstMatch(video.originalPath);
    return match == null ? 1 << 30 : int.tryParse(match.group(1)!) ?? (1 << 30);
  }

  int _videoCompare(VideoSource source, LibraryVideo a, LibraryVideo b) {
    final sections = _sectionsFor(source);
    final sectionOrder = sections.indexOf(a.section).compareTo(sections.indexOf(b.section));
    if (sectionOrder != 0) return sectionOrder;
    final topicsA = _topicsFor(source, a.section);
    final topicsB = _topicsFor(source, b.section);
    final topicOrder = topicsA.indexOf(a.topic).compareTo(topicsB.indexOf(b.topic));
    if (topicOrder != 0) return topicOrder;
    final numberOrder = _videoNumber(a).compareTo(_videoNumber(b));
    if (numberOrder != 0) return numberOrder;
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  }

  Future<void> _openVideo(LibraryVideo video) async {
    try {
      Uri? streamUrl;
      if (!_isLocal(video)) {
        final remote = _remoteFor(video);
        if (remote == null) throw StateError('Video is unavailable. Refresh the catalog.');
        setState(() => _progress = 'Preparing private stream…');
        streamUrl = await _cloud.ticket(remote.key);
      }
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => _VideoPlayerPage(
          file: streamUrl == null ? _library!.fileFor(video) : null,
          streamUrl: streamUrl, video: video, library: _library!)));
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = 'Playback could not start: $error');
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  Widget _glass(BuildContext context, Widget child) {
    final scheme = Theme.of(context).colorScheme;
    final rounded = BorderRadius.circular(26);
    final surface = Container(
      decoration: BoxDecoration(
        borderRadius: rounded,
        gradient: LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [
            scheme.primaryContainer.withValues(alpha: Platform.isIOS ? .69 : .82),
            scheme.tertiaryContainer.withValues(alpha: Platform.isIOS ? .56 : .75),
          ]),
        border: Border.all(color: scheme.onSurface.withValues(alpha: .10)),
        boxShadow: [BoxShadow(color: scheme.primary.withValues(alpha: .09),
          blurRadius: 24, offset: const Offset(0, 10))],
      ),
      child: child,
    );
    return ClipRRect(borderRadius: rounded,
      child: Platform.isIOS
          ? BackdropFilter(filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: surface)
          : surface);
  }

  Widget _tileGrid(BuildContext context, List<Widget> cards) =>
      LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth >= 920 ? 3
            : constraints.maxWidth >= 580 ? 2 : 1;
        final width = (constraints.maxWidth - 12 * (columns - 1)) / columns;
        return Wrap(spacing: 12, runSpacing: 12,
          children: [for (final card in cards) SizedBox(width: width, child: card)]);
      });

  Widget _topicCard(BuildContext context, String label, int count,
      VoidCallback onTap, {IconData icon = Icons.folder_open_rounded}) {
    final scheme = Theme.of(context).colorScheme;
    return Card(clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap,
        child: Padding(padding: const EdgeInsets.all(18),
          child: Row(children: [
            Container(width: 46, height: 46,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(14)),
              child: Icon(icon, color: scheme.onPrimaryContainer)),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 3),
                Text(count == 1 ? '1 video' : '$count videos',
                  style: TextStyle(color: scheme.onSurfaceVariant)),
              ])),
            Icon(Icons.arrow_forward_ios_rounded, size: 16,
              color: scheme.primary),
          ]))));
  }

  static IconData _sectionIcon(VideoSource source, String section) {
    if (section == 'Needs review') return Icons.rule_folder_outlined;
    if (source == VideoSource.sketchyMicro) {
      return switch (section) {
        'Bacteria' => Icons.bug_report_outlined,
        'Viruses' => Icons.coronavirus_outlined,
        'Fungi' => Icons.spa_outlined,
        _ => Icons.biotech_outlined,
      };
    }
    return _icon(source);
  }

  static IconData _icon(VideoSource source) => switch (source) {
    VideoSource.pathoma => Icons.biotech_outlined,
    VideoSource.sketchyMicro => Icons.bug_report_outlined,
    VideoSource.sketchyPharm => Icons.medication_outlined,
    VideoSource.boardsBeyond => Icons.monitor_heart_outlined,
    VideoSource.personal => Icons.folder_special_outlined,
  };

  static String _size(int bytes) => bytes >= 1024 * 1024
      ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
      : '${(bytes / 1024).toStringAsFixed(0)} KB';
}

class _VideoPlayerPage extends ConsumerStatefulWidget {
  const _VideoPlayerPage({required this.file, required this.streamUrl, required this.video,
      required this.library});
  final File? file;
  final Uri? streamUrl;
  final LibraryVideo video;
  final VideoLibrary library;
  @override
  ConsumerState<_VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends ConsumerState<_VideoPlayerPage>
    with WidgetsBindingObserver {
  late final Player _player;
  late final VideoController _videoController;
  late final AppController _appController;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Timer? _checkpoint;
  String? _playbackError;
  bool _opening = true;
  bool _readyToSave = false;
  bool _observedPlaybackPosition = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appController = ref.read(appControllerProvider.notifier);
    _player = Player();
    _videoController = VideoController(_player);
    _subscriptions.add(_player.stream.error.listen((error) {
      if (mounted) setState(() => _playbackError = error);
    }));
    _subscriptions.add(_player.stream.playing.listen((_) {
      if (!_player.state.playing) _savePosition();
      if (mounted) setState(() {});
    }));
    _subscriptions.add(_player.stream.position.listen((position) {
      if (_readyToSave && position > Duration.zero) {
        _observedPlaybackPosition = true;
      }
    }));
    unawaited(_open());
    _checkpoint = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_player.state.playing) _savePosition();
    });
  }

  Future<void> _open() async {
    try {
      final saved = await widget.library.playback();
      if (!mounted) return;
      final source = widget.streamUrl?.toString() ?? widget.file!.path;
      await _player.open(Media(source), play: false);
      if (!mounted) return;
      // Give the video surface a frame to attach before seeking. A seek made
      // while the decoder or surface is still initializing can be lost.
      await WidgetsBinding.instance.endOfFrame;
      var duration = _player.state.duration;
      if (duration == Duration.zero) {
        try {
          duration = await _player.stream.duration
              .firstWhere((value) => value > Duration.zero)
              .timeout(const Duration(seconds: 8));
        } on TimeoutException {
          // Some files do not report their duration; use the saved duration.
        }
      }
      if (!mounted) return;
      final record = saved[widget.video.id];
      final resume = VideoResume.position(record is Map ? record : null, duration);
      if (resume != null) {
        await _player.seek(resume);
      }
      if (!mounted) return;
      await _player.play();
      if (!mounted) return;
      _readyToSave = true;
      setState(() => _opening = false);
    } catch (error) {
      if (mounted) {
        setState(() {
          _opening = false;
          _playbackError = '$error';
        });
      }
    }
  }

  void _savePosition() {
    if (!_readyToSave || _player.state.duration == Duration.zero) return;
    // Opening a stream may briefly report zero even after a successful seek.
    // Never overwrite an existing resume point with that transient value.
    if (_player.state.position == Duration.zero &&
        !_observedPlaybackPosition) {
      return;
    }
    _appController.recordVideoProgress(
        widget.video.id, _player.state.position, _player.state.duration);
    unawaited(widget.library.savePlayback(widget.video,
      _player.state.position, _player.state.duration));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _savePosition();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _checkpoint?.cancel();
    _savePosition();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.video.title,
          maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200),
        child: Padding(padding: const EdgeInsets.all(18),
          child: Column(mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min, children: [
              ClipRRect(borderRadius: BorderRadius.circular(20),
                child: AspectRatio(aspectRatio: 16 / 9,
                  child: ColoredBox(color: Colors.black,
                    child: Stack(fit: StackFit.expand, children: [
                      Video(controller: _videoController),
                      if (_opening)
                        const ColoredBox(color: Colors.black54,
                          child: Center(child: CircularProgressIndicator())),
                    ])))),
              const SizedBox(height: 16),
              if (_playbackError != null)
                Card(color: scheme.errorContainer,
                  child: Padding(padding: const EdgeInsets.all(16),
                    child: Text('This video could not play on this device: '
                      '$_playbackError\nTry the offline copy if the source format is unsupported.')))
              else
                Text(widget.streamUrl == null
                  ? 'Playing a local copy · Seek, speed and fullscreen controls are on the video.'
                  : 'Streaming privately · Seek, speed and fullscreen controls are on the video.',
                  style: TextStyle(color: scheme.onSurfaceVariant)),
            ])))),
    );
  }
}
