import 'package:echo_mpd/bloc/stats/stats_cubit.dart';
import 'package:echo_mpd/bloc/connection/connection_bloc.dart';
import 'package:echo_mpd/bloc/downloads/downloads_cubit.dart';
import 'package:echo_mpd/bloc/favorites/favorites_bloc.dart';
import 'package:echo_mpd/bloc/library/library_bloc.dart';
import 'package:echo_mpd/bloc/navigation/tab_cubit.dart';
import 'package:echo_mpd/bloc/navigation/tab_order_cubit.dart';
import 'package:echo_mpd/bloc/playback_target/playback_target_cubit.dart';
import 'package:echo_mpd/bloc/player/player_bloc.dart';
import 'package:echo_mpd/bloc/player/progress_cubit.dart';
import 'package:echo_mpd/bloc/playlists/playlists_bloc.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/data/album_art_repository.dart';
import 'package:echo_mpd/data/backend/backend_router.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:echo_mpd/screen/main_screen.dart';
import 'package:echo_mpd/screen/mpd_connection_gate_screen.dart';
import 'package:echo_mpd/service/lyrics_service.dart';
import 'package:echo_mpd/widgets/message_listener.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Root widget: provides repositories and app-wide blocs.
class EchoApp extends StatefulWidget {
  const EchoApp({
    super.key,
    this.backend,
    this.settings,
    this.albumArt,
    this.lyrics,
  });

  /// Optional overrides, mainly for tests.
  final BackendRouter? backend;
  final SettingsRepository? settings;
  final AlbumArtRepository? albumArt;
  final LyricsService? lyrics;

  @override
  State<EchoApp> createState() => _EchoAppState();
}

class _EchoAppState extends State<EchoApp> {
  late final BackendRouter _backend = widget.backend ?? BackendRouter();
  late final SettingsRepository _settings =
      widget.settings ?? SettingsRepository();
  late final AlbumArtRepository _albumArt =
      widget.albumArt ?? AlbumArtRepository(backend: _backend);
  late final LyricsService _lyrics = widget.lyrics ?? LyricsService();
  late final AppLifecycleListener _lifecycle;

  final _navigatorKey = GlobalKey<NavigatorState>();
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    // Don't keep server connections open while the app isn't visible
    // (playback on the phone continues).
    _lifecycle = AppLifecycleListener(
      onHide: _backend.pause,
      onShow: _backend.resume,
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    if (widget.backend == null) _backend.dispose();
    if (widget.lyrics == null) _lyrics.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider.value(value: _backend),
        RepositoryProvider<MusicBackend>.value(value: _backend),
        RepositoryProvider.value(value: _settings),
        RepositoryProvider.value(value: _albumArt),
        RepositoryProvider.value(value: _lyrics),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider(
            lazy: false,
            create: (_) =>
                MpdConnectionBloc(backend: _backend, settings: _settings)
                  ..add(const ConnectionStarted()),
          ),
          BlocProvider(create: (_) => PlayerBloc(backend: _backend)),
          BlocProvider(
            create: (context) =>
                ProgressCubit(player: context.read<PlayerBloc>()),
          ),
          BlocProvider(create: (_) => QueueBloc(backend: _backend)),
          BlocProvider(create: (_) => FavoritesBloc(backend: _backend)),
          BlocProvider(create: (_) => LibraryBloc(backend: _backend)),
          BlocProvider(create: (_) => PlaylistsBloc(backend: _backend)),
          BlocProvider(create: (_) => TabCubit()),
          BlocProvider(
            lazy: false,
            create: (_) => TabOrderCubit(settings: _settings),
          ),
          BlocProvider(
            lazy: false,
            create: (_) => DownloadsCubit(router: _backend),
          ),
          BlocProvider(
            create: (_) =>
                PlaybackTargetCubit(router: _backend, settings: _settings),
          ),
          BlocProvider(create: (_) => StatsCubit(backend: _backend)),
        ],
        child: MaterialApp(
          title: 'Echo',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          darkTheme: AppTheme.dark(),
          themeMode: ThemeMode.dark,
          navigatorKey: _navigatorKey,
          scaffoldMessengerKey: _messengerKey,
          builder: (context, child) => MessageListener(
            messengerKey: _messengerKey,
            child: child ?? const SizedBox.shrink(),
          ),
          home: BlocConsumer<MpdConnectionBloc, MpdConnectionState>(
            listenWhen: (a, b) => a.isInApp && !b.isInApp,
            // Leaving the app (disconnect / server change): drop pushed routes.
            listener: (context, state) =>
                _navigatorKey.currentState?.popUntil((r) => r.isFirst),
            buildWhen: (a, b) =>
                a.isInApp != b.isInApp ||
                (a.phase == ConnectionPhase.initializing) !=
                    (b.phase == ConnectionPhase.initializing),
            builder: (context, state) => state.isInApp
                ? const MainScreen()
                // Reading the saved server takes a moment; show nothing
                // rather than flashing the connection screen.
                : state.phase == ConnectionPhase.initializing
                ? const ColoredBox(color: Colors.black)
                : const MpdConnectionGateScreen(),
          ),
        ),
      ),
    );
  }
}
