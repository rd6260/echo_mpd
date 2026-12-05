import 'package:echo_mpd/app.dart';
import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Playback on the phone keeps running in the background with a
  // media notification.
  await JustAudioBackground.init(
    androidNotificationChannelId: 'dev.echo.mpd.playback',
    androidNotificationChannelName: 'Playback',
    androidNotificationOngoing: true,
  );
  runApp(const EchoApp());
}
