import 'package:echo_mpd/bloc/connection/connection_bloc.dart';
import 'package:echo_mpd/bloc/downloads/downloads_cubit.dart';
import 'package:echo_mpd/bloc/navigation/tab_cubit.dart';
import 'package:echo_mpd/bloc/navigation/tab_order_cubit.dart';
import 'package:echo_mpd/bloc/settings/settings_bloc.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/data/album_art_repository.dart';
import 'package:echo_mpd/data/backend/backend_router.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:echo_mpd/service/lyrics_service.dart';
import 'package:echo_mpd/screen/tab_order_screen.dart';
import 'package:echo_mpd/utils/time_format_utils.dart';
import 'package:echo_mpd/widgets/dialogs.dart';
import 'package:echo_mpd/widgets/playback_target_toggle.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => SettingsBloc(
        backend: context.read<BackendRouter>(),
        albumArt: context.read<AlbumArtRepository>(),
        lyrics: context.read<LyricsService>(),
        settings: context.read<SettingsRepository>(),
      ),
      child: const _SettingsView(),
    );
  }
}

class _SettingsView extends StatelessWidget {
  const _SettingsView();

  String _formatTime(DateTime t) => t.toLocal().toString().substring(0, 16);

  String _formatDuration(Duration? d) {
    if (d == null) return '—';
    if (d.inHours >= 24) return '${d.inDays}d ${d.inHours % 24}h';
    return secondsToTimeString(d.inSeconds);
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<SettingsBloc, SettingsState>(
      listenWhen: (a, b) => b.message != null && a.message != b.message,
      listener: (context, state) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(state.message!.text),
          backgroundColor: state.message!.isError
              ? AppColors.primary
              : AppColors.surfaceHigh,
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(title: const Text('Settings')),
        body: BlocBuilder<SettingsBloc, SettingsState>(
          builder: (context, state) {
            final bloc = context.read<SettingsBloc>();
            final stats = state.stats;
            return ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                const _Section('PLAY ON'),
                const PlaybackTargetToggle(),
                const _Section('SERVER'),
                _Tile(
                  icon: Icons.dns_outlined,
                  title: state.host == null
                      ? 'Not connected'
                      : '${state.host}:${state.port}',
                  subtitle: [
                    if (state.offline) 'Offline',
                    if (state.protocolVersion != null)
                      state.kind == BackendKind.mpd
                          ? 'MPD protocol ${state.protocolVersion}'
                          : state.protocolVersion!
                    else
                      state.kind.label,
                  ].join(' • '),
                ),
                _Tile(
                  icon: Icons.swap_horiz,
                  title: 'Change server',
                  onTap: () => context.read<MpdConnectionBloc>().add(
                    const DisconnectRequested(),
                  ),
                ),
                _Tile(
                  icon: Icons.logout,
                  title: 'Disconnect and forget server',
                  onTap: () async {
                    final ok = await showConfirmDialog(
                      context,
                      title: 'Forget server',
                      message:
                          'Disconnect and remove the saved server address?',
                      confirmLabel: 'Forget',
                    );
                    if (ok && context.mounted) {
                      context.read<MpdConnectionBloc>().add(
                        const DisconnectRequested(forgetServer: true),
                      );
                    }
                  },
                ),
                const _Section('PLAYBACK'),
                SwitchListTile(
                  secondary: const Icon(
                    Icons.playlist_remove,
                    color: Colors.white70,
                  ),
                  title: const Text(
                    'Consume mode',
                    style: TextStyle(color: Colors.white),
                  ),
                  subtitle: const Text(
                    'Remove songs from the queue after playing',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  value: state.consume,
                  onChanged: (v) => bloc.add(ConsumeToggled(v)),
                ),
                if (state.capabilities.crossfade)
                  ListTile(
                    leading: const Icon(
                      Icons.blur_linear,
                      color: Colors.white70,
                    ),
                    title: const Text(
                      'Crossfade',
                      style: TextStyle(color: Colors.white),
                    ),
                    subtitle: Slider(
                      value: state.crossfade.clamp(0, 15).toDouble(),
                      max: 15,
                      divisions: 15,
                      label: '${state.crossfade}s',
                      onChanged: (v) => bloc.add(CrossfadeChanged(v.round())),
                    ),
                    trailing: Text(
                      '${state.crossfade}s',
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                if (state.outputs.isNotEmpty) ...[
                  const _Section('AUDIO OUTPUTS'),
                  for (final output in state.outputs)
                    SwitchListTile(
                      secondary: const Icon(
                        Icons.speaker_outlined,
                        color: Colors.white70,
                      ),
                      title: Text(
                        output.name,
                        style: const TextStyle(color: Colors.white),
                      ),
                      subtitle: output.plugin == null
                          ? null
                          : Text(
                              output.plugin!,
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 12,
                              ),
                            ),
                      value: output.enabled,
                      onChanged: (v) => bloc.add(OutputToggled(output.id, v)),
                    ),
                ],
                const _Section('LIBRARY'),
                if (stats != null)
                  _Tile(
                    icon: Icons.library_music_outlined,
                    title:
                        '${stats.songs ?? 0} songs • ${stats.albums ?? 0} albums'
                        ' • ${stats.artists ?? 0} artists',
                    subtitle:
                        'Total playtime ${_formatDuration(stats.playtime)}'
                        '${stats.lastUpdate == null ? '' : ' • updated ${_formatTime(stats.lastUpdate!)}'}',
                  ),
                _Tile(
                  icon: Icons.sync,
                  title: state.updatingDb
                      ? 'Updating database…'
                      : 'Update database',
                  subtitle: 'Rescan the music directory for changes',
                  trailing: state.updatingDb
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : null,
                  onTap: state.updatingDb || state.offline
                      ? null
                      : () => bloc.add(const DatabaseUpdateRequested()),
                ),
                if (state.capabilities.fullRescan)
                  _Tile(
                    icon: Icons.restart_alt,
                    title: 'Full rescan',
                    subtitle:
                        'Re-read every file: tags, covers, lyrics and links',
                    onTap: state.updatingDb || state.offline
                        ? null
                        : () async {
                            final ok = await showConfirmDialog(
                              context,
                              title: 'Full rescan',
                              message:
                                  'Re-read every file in the library? This can take a while for large libraries.',
                              confirmLabel: 'Rescan',
                            );
                            if (ok) {
                              bloc.add(
                                const DatabaseUpdateRequested(full: true),
                              );
                            }
                          },
                  ),
                if (state.kind == BackendKind.echo)
                  _Tile(
                    icon: Icons.cloud_sync_outlined,
                    title: state.syncing ? 'Syncing…' : 'Sync now',
                    subtitle: state.lastSync == null
                        ? 'Keep an offline copy of the library'
                        : 'Offline copy updated ${_formatTime(state.lastSync!)}',
                    trailing: state.syncing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : null,
                    onTap: state.syncing || state.offline
                        ? null
                        : () => bloc.add(const SyncRequested()),
                  ),
                if (state.capabilities.scrobbleSync) ...[
                  const _Section('SCROBBLING'),
                  _Tile(
                    icon: Icons.history,
                    title: state.pendingScrobbles == 0
                        ? 'All plays reported'
                        : '${state.pendingScrobbles} play${state.pendingScrobbles == 1 ? '' : 's'} waiting',
                    subtitle:
                        'Songs played on this phone are sent to the server '
                        'when it is reachable',
                  ),
                  if (state.lastfm != null) _LastfmTile(state.lastfm!),
                ],
                const _Section('NAVIGATION'),
                BlocBuilder<TabOrderCubit, List<MainTab>>(
                  builder: (context, order) => _Tile(
                    icon: Icons.reorder_rounded,
                    title: 'Tab order',
                    subtitle: order.map(TabOrderScreen.title).join(' · '),
                    trailing: const Icon(
                      Icons.chevron_right_rounded,
                      color: Colors.white54,
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const TabOrderScreen(),
                      ),
                    ),
                  ),
                ),
                const _Section('LYRICS'),
                if (state.kind == BackendKind.echo)
                  const ListTile(
                    leading: Icon(Icons.lyrics_outlined, color: Colors.white70),
                    title: Text(
                      'Lyrics provider',
                      style: TextStyle(color: Colors.white),
                    ),
                    subtitle: Text(
                      'The Echo server first (lyrics in your files, then '
                      'LRCLIB), LRCLIB directly when it is offline',
                      style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                    trailing: Text(
                      'Echo',
                      style: TextStyle(color: Colors.white),
                    ),
                  )
                else
                  ListTile(
                    leading: const Icon(
                      Icons.lyrics_outlined,
                      color: Colors.white70,
                    ),
                    title: const Text(
                      'Lyrics provider',
                      style: TextStyle(color: Colors.white),
                    ),
                    subtitle: Text(
                      state.lyricsSource == LyricsSource.lrclib
                          ? 'Free, open lyrics database'
                          : 'Unofficial Musixmatch API',
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 12,
                      ),
                    ),
                    trailing: DropdownButton<LyricsSource>(
                      value: state.lyricsSource,
                      dropdownColor: AppColors.surfaceHigh,
                      underline: const SizedBox.shrink(),
                      style: const TextStyle(color: Colors.white),
                      items: [
                        for (final source in LyricsSource.values)
                          DropdownMenuItem(
                            value: source,
                            child: Text(source.label),
                          ),
                      ],
                      onChanged: (source) {
                        if (source != null) {
                          bloc.add(LyricsSourceChanged(source));
                        }
                      },
                    ),
                  ),
                const _Section('STORAGE'),
                const _DownloadsTile(),
                _Tile(
                  icon: Icons.cleaning_services_outlined,
                  title: 'Clear cache',
                  subtitle:
                      'Album art and lyrics • ${formatBytes(state.cacheBytes)}',
                  onTap: () => bloc.add(const CacheCleared()),
                ),
                const _Section('ABOUT'),
                const _Tile(
                  icon: Icons.info_outline,
                  title: 'Echo',
                  subtitle:
                      'A client for MPD and the Echo Music Daemon. Album art from the server or Last.fm, lyrics from the server, LRCLIB or Musixmatch.',
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

class _LastfmTile extends StatelessWidget {
  const _LastfmTile(this.lastfm);
  final Map<String, dynamic> lastfm;

  @override
  Widget build(BuildContext context) {
    final enabled = lastfm['enabled'] == true;
    final error = lastfm['error'] as String?;
    final pending = (lastfm['pending'] as num?)?.toInt() ?? 0;
    final failed = (lastfm['failed'] as num?)?.toInt() ?? 0;
    final String subtitle;
    if (!enabled) {
      subtitle = 'Not configured on the server';
    } else if (error != null) {
      subtitle = error;
    } else {
      subtitle = [
        if (lastfm['username'] != null) 'as ${lastfm['username']}',
        if (pending > 0) '$pending queued',
        if (failed > 0) '$failed failed',
        if (pending == 0 && failed == 0) 'up to date',
      ].join(' • ');
    }
    return ListTile(
      leading: const Icon(Icons.podcasts, color: Colors.white70),
      title: const Text(
        'Last.fm (server)',
        style: TextStyle(color: Colors.white),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          color: error != null ? AppColors.primary : Colors.white54,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _DownloadsTile extends StatelessWidget {
  const _DownloadsTile();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DownloadsCubit, DownloadsState>(
      builder: (context, state) {
        final count = state.downloaded.length;
        final active = state.active;
        return ListTile(
          leading: const Icon(
            Icons.download_done_outlined,
            color: Colors.white70,
          ),
          title: Text(
            count == 0 ? 'No downloads' : '$count downloaded songs',
            style: const TextStyle(color: Colors.white),
          ),
          subtitle: Text(
            active != null
                ? 'Downloading ${active.displayTitle} '
                      '(${(state.progress * 100).round()}%, '
                      '${state.queued.length} waiting)'
                : 'For offline playback • ${formatBytes(state.totalBytes)}',
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
          trailing: active != null
              ? IconButton(
                  tooltip: 'Cancel downloads',
                  icon: const Icon(Icons.close, color: Colors.white70),
                  onPressed: context.read<DownloadsCubit>().cancel,
                )
              : count == 0
              ? null
              : IconButton(
                  tooltip: 'Remove all downloads',
                  icon: const Icon(Icons.delete_outline, color: Colors.white70),
                  onPressed: () async {
                    final ok = await showConfirmDialog(
                      context,
                      title: 'Remove downloads',
                      message:
                          'Delete all $count downloaded songs from this phone?',
                      confirmLabel: 'Remove',
                    );
                    if (ok && context.mounted) {
                      await context.read<DownloadsCubit>().removeAll();
                    }
                  },
                ),
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
      child: Text(
        text,
        style: const TextStyle(
          color: AppColors.primary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: Colors.white70),
      title: Text(title, style: const TextStyle(color: Colors.white)),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
      trailing: trailing,
      onTap: onTap,
    );
  }
}
