import 'package:echo_mpd/app.dart';
import 'package:echo_mpd/data/backend/backend_router.dart';
import 'package:echo_mpd/service/media_session.dart';
import 'package:flutter/material.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final backend = BackendRouter();
  // The media session and notification, for playback on the phone and on
  // the server alike; it also keeps the phone playing in the background.
  await MediaSession.start(backend);
  runApp(EchoApp(backend: backend));
}
