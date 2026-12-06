import 'package:bloc_test/bloc_test.dart';
import 'package:echo_mpd/bloc/connection/connection_bloc.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/mock_backend.dart';

class MockSettingsRepository extends Mock implements SettingsRepository {}

void main() {
  setUpAll(() {
    registerFallbackValue(const ServerConfig(host: '', port: 0));
  });

  late MockBackend mpd;
  late MockSettingsRepository settings;

  setUp(() {
    mpd = MockBackend(connected: false);
    settings = MockSettingsRepository();
    when(() => settings.saveServer(any())).thenAnswer((_) async {});
    when(() => settings.clearServer()).thenAnswer((_) async {});
    when(() => mpd.disconnect()).thenAnswer((_) async {});
    when(() => settings.loadLocalMode()).thenAnswer((_) async => false);
  });

  MpdConnectionBloc build() =>
      MpdConnectionBloc(backend: mpd, settings: settings);

  blocTest<MpdConnectionBloc, MpdConnectionState>(
    'goes idle when no server is saved',
    setUp: () =>
        when(() => settings.loadServer()).thenAnswer((_) async => null),
    build: build,
    act: (b) => b.add(const ConnectionStarted()),
    expect: () => [
      const MpdConnectionState(phase: ConnectionPhase.initializing),
      const MpdConnectionState(phase: ConnectionPhase.idle),
    ],
  );

  blocTest<MpdConnectionBloc, MpdConnectionState>(
    'auto-connects with the saved server',
    setUp: () {
      when(() => settings.loadServer()).thenAnswer(
        (_) async => const ServerConfig(host: '10.0.0.2', port: 6600),
      );
      when(
        () => mpd.connect(const ServerConfig(host: '10.0.0.2', port: 6600)),
      ).thenAnswer((_) async {});
    },
    build: build,
    act: (b) => b.add(const ConnectionStarted()),
    expect: () => [
      const MpdConnectionState(phase: ConnectionPhase.initializing),
      // The app opens while it connects.
      isA<MpdConnectionState>()
          .having((s) => s.phase, 'phase', ConnectionPhase.connecting)
          .having((s) => s.resuming, 'resuming', true)
          .having((s) => s.isInApp, 'isInApp', true),
      const MpdConnectionState(
        phase: ConnectionPhase.connected,
        host: '10.0.0.2',
        port: 6600,
        resuming: true,
      ),
    ],
  );

  blocTest<MpdConnectionBloc, MpdConnectionState>(
    'reports a readable error and does not save on failure',
    setUp: () => when(
      () => mpd.connect(const ServerConfig(host: 'box', port: 6600)),
    ).thenThrow(Exception('SocketException: Connection refused')),
    build: build,
    act: (b) => b.add(const ConnectionRequested(host: ' box ', port: 6600)),
    expect: () => [
      const MpdConnectionState(
        phase: ConnectionPhase.connecting,
        host: 'box',
        port: 6600,
      ),
      isA<MpdConnectionState>()
          .having((s) => s.phase, 'phase', ConnectionPhase.failure)
          .having((s) => s.errorMessage, 'error', contains('refused')),
    ],
    verify: (_) => verifyNever(() => settings.saveServer(any())),
  );

  blocTest<MpdConnectionBloc, MpdConnectionState>(
    'rejects an invalid port without connecting',
    build: build,
    act: (b) => b.add(const ConnectionRequested(host: 'box', port: 70000)),
    expect: () => [
      isA<MpdConnectionState>().having(
        (s) => s.phase,
        'phase',
        ConnectionPhase.failure,
      ),
    ],
    verify: (_) => verifyNever(() => mpd.connect(any())),
  );

  blocTest<MpdConnectionBloc, MpdConnectionState>(
    'mirrors reconnecting / connected from the repository while in app',
    build: build,
    seed: () => const MpdConnectionState(phase: ConnectionPhase.connected),
    act: (b) async {
      mpd.connection.add(BackendConnectionStatus.reconnecting);
      await Future<void>.delayed(Duration.zero);
      mpd.connection.add(BackendConnectionStatus.connected);
    },
    expect: () => [
      const MpdConnectionState(phase: ConnectionPhase.reconnecting),
      const MpdConnectionState(phase: ConnectionPhase.connected),
    ],
  );

  blocTest<MpdConnectionBloc, MpdConnectionState>(
    'disconnect with forget clears saved settings',
    build: build,
    seed: () => const MpdConnectionState(phase: ConnectionPhase.connected),
    act: (b) => b.add(const DisconnectRequested(forgetServer: true)),
    expect: () => [const MpdConnectionState(phase: ConnectionPhase.idle)],
    verify: (_) {
      verify(() => mpd.disconnect()).called(1);
      verify(() => settings.clearServer()).called(1);
    },
  );
}
