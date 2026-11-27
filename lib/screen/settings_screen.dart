import 'package:echo_mpd/bloc/connection/connection_bloc.dart';
import 'package:echo_mpd/bloc/settings/settings_bloc.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/data/album_art_repository.dart';
import 'package:echo_mpd/data/mpd_repository.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:echo_mpd/service/lyrics_service.dart';
import 'package:echo_mpd/utils/time_format_utils.dart';
import 'package:echo_mpd/widgets/dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => SettingsBloc(
        mpd: context.read<MpdRepository>(),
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

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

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
                const _Section('SERVER'),
                _Tile(
                  icon: Icons.dns_outlined,
                  title: state.host == null
                      ? 'Not connected'
                      : '${state.host}:${state.port}',
                  subtitle: state.protocolVersion == null
                      ? null
                      : 'MPD protocol ${state.protocolVersion}',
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
                ListTile(
                  leading: const Icon(Icons.blur_linear, color: Colors.white70),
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
                        output.outputname ?? 'Output ${output.outputId}',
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
                      value: output.outputenabled ?? false,
                      onChanged: output.outputId == null
                          ? null
                          : (v) => bloc.add(OutputToggled(output.outputId!, v)),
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
                        'Total playtime ${_formatDuration(stats.dbPlaytime)}'
                        '${stats.dbUpdate == null ? '' : ' • updated ${stats.dbUpdate!.toLocal().toString().substring(0, 16)}'}',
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
                  onTap: state.updatingDb
                      ? null
                      : () => bloc.add(const DatabaseUpdateRequested()),
                ),
                const _Section('LYRICS'),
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
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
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
                _Tile(
                  icon: Icons.cleaning_services_outlined,
                  title: 'Clear cache',
                  subtitle:
                      'Album art and lyrics • ${_formatBytes(state.cacheBytes)}',
                  onTap: () => bloc.add(const CacheCleared()),
                ),
                const _Section('ABOUT'),
                const _Tile(
                  icon: Icons.info_outline,
                  title: 'Echo MPD',
                  subtitle:
                      'A modern MPD client. Album art from Last.fm, lyrics from LRCLIB or Musixmatch.',
                ),
              ],
            );
          },
        ),
      ),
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
