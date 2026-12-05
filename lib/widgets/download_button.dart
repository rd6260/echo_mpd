import 'package:echo_mpd/bloc/downloads/downloads_cubit.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/widgets/dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Downloads [tracks] for offline playback, or removes them when all are
/// already downloaded. Shows progress while some are pending.
class DownloadButton extends StatelessWidget {
  const DownloadButton({
    super.key,
    required this.tracks,
    this.color = Colors.white,
  });

  final List<Track> tracks;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DownloadsCubit, DownloadsState>(
      buildWhen: (a, b) =>
          a.downloaded != b.downloaded ||
          a.queued != b.queued ||
          a.active != b.active,
      builder: (context, state) {
        final cubit = context.read<DownloadsCubit>();
        final done = tracks.where(state.isDownloaded).length;
        final pending = tracks.any(state.isPending);
        final all = tracks.isNotEmpty && done == tracks.length;

        if (pending) {
          return IconButton(
            tooltip: 'Downloading ($done/${tracks.length})',
            onPressed: null,
            icon: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: color,
                value: tracks.isEmpty ? null : done / tracks.length,
              ),
            ),
          );
        }
        return IconButton(
          tooltip: all
              ? 'Downloaded — tap to remove'
              : done > 0
              ? 'Download the rest (${tracks.length - done})'
              : 'Download for offline',
          onPressed: tracks.isEmpty
              ? null
              : () async {
                  if (!all) return cubit.download(tracks);
                  final ok = await showConfirmDialog(
                    context,
                    title: 'Remove download',
                    message: tracks.length == 1
                        ? 'Remove "${tracks.first.displayTitle}" from this phone?'
                        : 'Remove these ${tracks.length} songs from this phone?',
                    confirmLabel: 'Remove',
                  );
                  if (ok) await cubit.remove(tracks);
                },
          icon: Icon(
            all
                ? Icons.download_done
                : done > 0
                ? Icons.downloading
                : Icons.download_outlined,
            color: color,
          ),
        );
      },
    );
  }
}
