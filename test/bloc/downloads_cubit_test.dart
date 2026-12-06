import 'dart:async';
import 'dart:io';

import 'package:echo_mpd/bloc/downloads/downloads_cubit.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/local/local_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/mock_backend.dart';

class _MockStore extends Mock implements LocalStore {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late MockBackend router;
  late _MockStore store;

  /// One gate per file: the server answers once the test completes it.
  late Map<String, Completer<void>> gates;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('echo_downloads_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => tmp.path,
        );
    router = MockBackend(kind: BackendKind.echo);
    store = _MockStore();
    registerFallbackValue(song('x'));
    when(() => router.store).thenReturn(store);
    when(() => router.httpHeaders).thenReturn(const {});
    when(() => router.streamUri(any())).thenAnswer(
      (i) => Uri.parse(
        'http://echo/${(i.positionalArguments.first as Track).file}',
      ),
    );
    when(() => store.downloads()).thenAnswer((_) async => const []);
    when(() => store.addDownload(any(), any(), any())).thenAnswer((_) async {});
    gates = {};
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  DownloadsCubit cubit() => DownloadsCubit(
    router: router,
    client: MockClient.streaming((req, _) async {
      final file = req.url.pathSegments.last;
      await (gates[file] ??= Completer()).future;
      return http.StreamedResponse(
        Stream.value(List.filled(10, 0)),
        200,
        contentLength: 10,
      );
    }),
  );

  Future<void> finish(String file) async {
    (gates[file] ??= Completer()).complete();
    await pumpEventQueue();
  }

  test('counts a run, including songs added while it runs', () async {
    final c = cubit();
    await pumpEventQueue();
    c.download([song('a.flac'), song('b.flac'), song('c.flac')]);
    await pumpEventQueue();
    expect(c.state.busy, isTrue);
    expect((c.state.batchDone, c.state.batchTotal), (0, 3));
    expect(c.state.active?.file, 'a.flac');

    await finish('a.flac');
    expect((c.state.batchDone, c.state.batchTotal), (1, 3));
    expect(c.state.batchProgress, closeTo(1 / 3, 1e-9));

    // Joins the running batch.
    c.download([song('d.flac')]);
    await pumpEventQueue();
    expect((c.state.batchDone, c.state.batchTotal), (1, 4));

    await finish('b.flac');
    await finish('c.flac');
    expect((c.state.batchDone, c.state.batchTotal), (3, 4));
    await finish('d.flac');
    expect(c.state.busy, isFalse);
    expect((c.state.batchDone, c.state.batchTotal), (0, 0));
    expect(c.state.downloaded, {'a.flac', 'b.flac', 'c.flac', 'd.flac'});

    // The next download starts a new run.
    c.download([song('e.flac')]);
    await pumpEventQueue();
    expect((c.state.batchDone, c.state.batchTotal), (0, 1));
    await finish('e.flac');
    await c.close();
  });

  test('cancel clears the run without reporting failures', () async {
    final c = cubit();
    await pumpEventQueue();
    final messages = <String>[];
    final sub = c.stream.listen((s) {
      if (s.message case final m?) messages.add(m.text);
    });
    c.download([song('a.flac'), song('b.flac')]);
    await pumpEventQueue();
    c.cancel();
    expect(c.state.busy, isFalse);
    expect(c.state.batchTotal, 0);

    // Queued again while the cancelled song is still stopping.
    c.download([song('c.flac')]);
    await finish('a.flac');
    expect((c.state.batchDone, c.state.batchTotal), (0, 1));
    expect(c.state.active?.file, 'c.flac');
    await finish('c.flac');
    expect(c.state.busy, isFalse);
    expect(c.state.downloaded, {'c.flac'});
    expect(messages.where((m) => m.contains('failed')), isEmpty);
    await sub.cancel();
    await c.close();
  });
}
