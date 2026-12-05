import 'package:echo_mpd/app.dart';
import 'package:flutter/widgets.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/mock_backend.dart';

void main() {
  setUpAll(() => registerFallbackValue(const ServerConfig(host: '', port: 0)));

  testWidgets('shows the connection dialog when no server is saved', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final mpd = MockBackend(connected: false);
    await tester.pumpWidget(
      EchoApp(backend: mpd, settings: SettingsRepository()),
    );
    await tester.pump(); // load settings
    await tester.pump(const Duration(milliseconds: 400)); // dialog delay
    await tester.pump(const Duration(milliseconds: 400)); // dialog animation

    expect(find.text('Connect'), findsWidgets);
  });

  testWidgets('enters the main screen after connecting', (tester) async {
    SharedPreferences.setMockInitialValues({'mpd_ip': 'box', 'mpd_port': 6600});
    final mpd = MockBackend();
    when(() => mpd.connect(any())).thenAnswer((_) async {});
    when(() => mpd.allSongs()).thenAnswer((_) async => []);
    when(() => mpd.favorites()).thenAnswer((_) async => []);
    when(() => mpd.listPlaylists()).thenAnswer((_) async => []);

    await tester.pumpWidget(
      EchoApp(backend: mpd, settings: SettingsRepository()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Nothing playing'), findsOneWidget);
    expect(find.text('QUEUE'), findsOneWidget);
    verify(
      () => mpd.connect(const ServerConfig(host: 'box', port: 6600)),
    ).called(1);

    // Unmount to dispose timers/streams.
    await tester.pumpWidget(const SizedBox());
  });
}
