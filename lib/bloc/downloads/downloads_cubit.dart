import 'dart:async';
import 'dart:io';

import 'package:echo_mpd/data/backend/backend_router.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class DownloadsState extends Equatable {
  const DownloadsState({
    this.downloaded = const {},
    this.queued = const [],
    this.active,
    this.progress = 0,
    this.totalBytes = 0,
    this.batchTotal = 0,
    this.batchDone = 0,
    this.message,
  });

  /// Files (Track.file) available offline.
  final Set<String> downloaded;
  final List<Track> queued;
  final Track? active;

  /// 0..1 for [active].
  final double progress;
  final int totalBytes;

  /// Songs in the current run of downloads (everything queued since the
  /// queue was last empty), and how many of them are finished or failed.
  final int batchTotal;
  final int batchDone;
  final UiMessage? message;

  bool get busy => active != null || queued.isNotEmpty;

  /// 0..1 over the whole run, counting the active song's progress.
  double get batchProgress => batchTotal == 0
      ? 0
      : ((batchDone + (active != null ? progress : 0)) / batchTotal).clamp(
          0.0,
          1.0,
        );

  bool isDownloaded(Track t) => downloaded.contains(t.file);
  bool isPending(Track t) =>
      active?.file == t.file || queued.any((q) => q.file == t.file);

  DownloadsState copyWith({
    Set<String>? downloaded,
    List<Track>? queued,
    Track? Function()? active,
    double? progress,
    int? totalBytes,
    int? batchTotal,
    int? batchDone,
    UiMessage? message,
  }) => DownloadsState(
    downloaded: downloaded ?? this.downloaded,
    queued: queued ?? this.queued,
    active: active != null ? active() : this.active,
    progress: progress ?? this.progress,
    totalBytes: totalBytes ?? this.totalBytes,
    batchTotal: batchTotal ?? this.batchTotal,
    batchDone: batchDone ?? this.batchDone,
    message: message,
  );

  @override
  List<Object?> get props => [
    downloaded,
    queued,
    active,
    progress,
    totalBytes,
    batchTotal,
    batchDone,
    message,
  ];
}

/// Downloads songs for offline playback (tracks, albums, artists, playlists).
class DownloadsCubit extends Cubit<DownloadsState> {
  DownloadsCubit({required BackendRouter router, http.Client? client})
    : _router = router,
      _http = client ?? http.Client(),
      super(const DownloadsState()) {
    _storeSub = router.storeChanges.listen((_) => reload());
    reload();
  }

  final BackendRouter _router;
  final http.Client _http;
  late final StreamSubscription<void> _storeSub;
  bool _running = false;
  bool _cancelled = false;

  Future<void> reload() async {
    final records = await _router.store?.downloads() ?? const [];
    _cancelled = true;
    emit(
      DownloadsState(
        downloaded: _router.downloads.keys.toSet(),
        totalBytes: records.fold(0, (sum, r) => sum + r.size),
      ),
    );
  }

  bool get canDownload => _router.capabilities.streaming && _router.isConnected;

  /// Queues [tracks] (skipping those already downloaded or queued).
  void download(List<Track> tracks) {
    if (!canDownload) {
      emit(
        state.copyWith(
          message: UiMessage(
            'Downloads need a connection to a server that can stream',
            isError: true,
          ),
        ),
      );
      return;
    }
    final fresh = [
      for (final t in tracks)
        if (!state.isDownloaded(t) && !state.isPending(t)) t.withoutQueueInfo,
    ];
    if (fresh.isEmpty) {
      emit(state.copyWith(message: UiMessage('Already downloaded')));
      return;
    }
    // A new run starts when nothing is pending; otherwise the songs join it.
    final newRun = !state.busy;
    emit(
      state.copyWith(
        queued: [...state.queued, ...fresh],
        batchTotal: (newRun ? 0 : state.batchTotal) + fresh.length,
        batchDone: newRun ? 0 : state.batchDone,
        message: UiMessage(
          'Downloading ${fresh.length == 1 ? fresh.first.displayTitle : '${fresh.length} songs'}',
        ),
      ),
    );
    _run();
  }

  Future<void> _run() async {
    if (_running) return;
    _running = true;
    _cancelled = false;
    var failures = 0;
    try {
      while (state.queued.isNotEmpty && !_cancelled) {
        final track = state.queued.first;
        emit(
          state.copyWith(
            queued: state.queued.sublist(1),
            active: () => track,
            progress: 0,
          ),
        );
        try {
          await _download(track);
        } catch (e) {
          if (_cancelled) break;
          failures++;
          debugPrint('Download of ${track.file} failed: $e');
        }
        if (!_cancelled) {
          emit(state.copyWith(batchDone: state.batchDone + 1, progress: 0));
        }
      }
    } finally {
      _running = false;
      final message = failures > 0
          ? UiMessage('$failures download(s) failed', isError: true)
          : null;
      if (_cancelled && state.queued.isNotEmpty) {
        // Songs were queued again after a cancel, while the cancelled song
        // was still stopping: they are a new run.
        if (message != null) emit(state.copyWith(message: message));
        _run();
      } else {
        emit(
          state.copyWith(
            active: () => null,
            progress: 0,
            batchTotal: 0,
            batchDone: 0,
            message: message,
          ),
        );
      }
    }
  }

  Future<Directory> _dir() async {
    final base = await getApplicationSupportDirectory();
    final key = _router.config == null
        ? 'default'
        : BackendRouter.storeKey(_router.config!);
    final dir = Directory(
      p.join(
        base.path,
        'downloads',
        key.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_'),
      ),
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> _download(Track track) async {
    final uri = _router.streamUri(track);
    final store = _router.store;
    if (uri == null || store == null) {
      throw const BackendException('cannot stream');
    }
    final ext = p.extension(track.file);
    final name = track.echoId != null
        ? '${track.echoId}$ext'
        : '${track.file.hashCode.toUnsigned(32)}$ext';
    final dir = await _dir();
    final file = File(p.join(dir.path, name));
    final tmp = File('${file.path}.part');

    final req = http.Request('GET', uri)..headers.addAll(_router.httpHeaders);
    final resp = await _http.send(req);
    if (resp.statusCode != 200) {
      throw BackendException('HTTP ${resp.statusCode}');
    }
    final total = resp.contentLength ?? 0;
    var received = 0;
    final sink = tmp.openWrite();
    var lastEmit = DateTime.now();
    try {
      await for (final chunk in resp.stream) {
        if (_cancelled) throw const BackendException('cancelled');
        sink.add(chunk);
        received += chunk.length;
        if (total > 0 &&
            DateTime.now().difference(lastEmit).inMilliseconds > 250) {
          lastEmit = DateTime.now();
          emit(state.copyWith(progress: received / total));
        }
      }
      await sink.close();
    } catch (_) {
      await sink.close();
      if (await tmp.exists()) await tmp.delete();
      rethrow;
    }
    await tmp.rename(file.path);
    await store.addDownload(track, file.path, received);
    _router.downloads[track.file] = file.path;
    emit(
      state.copyWith(
        downloaded: {...state.downloaded, track.file},
        totalBytes: state.totalBytes + received,
      ),
    );
  }

  Future<void> remove(List<Track> tracks) async {
    final store = _router.store;
    if (store == null) return;
    final downloaded = {...state.downloaded};
    var freed = 0;
    for (final t in tracks) {
      final path = _router.downloads.remove(t.file);
      if (path == null) continue;
      final f = File(path);
      if (await f.exists()) {
        freed += await f.length();
        await f.delete();
      }
      await store.removeDownload(t.file);
      downloaded.remove(t.file);
    }
    emit(
      state.copyWith(
        downloaded: downloaded,
        totalBytes: (state.totalBytes - freed).clamp(0, 1 << 62),
        message: UiMessage('Removed from downloads'),
      ),
    );
  }

  Future<void> removeAll() async {
    final records = await _router.store?.downloads() ?? const [];
    await remove([for (final r in records) r.track]);
  }

  void cancel() {
    _cancelled = true;
    emit(
      state.copyWith(
        queued: const [],
        active: () => null,
        progress: 0,
        batchTotal: 0,
        batchDone: 0,
      ),
    );
  }

  @override
  Future<void> close() {
    _storeSub.cancel();
    _http.close();
    return super.close();
  }
}
