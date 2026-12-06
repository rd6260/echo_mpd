import 'package:echo_mpd/bloc/downloads/downloads_cubit.dart';
import 'package:echo_mpd/widgets/dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Progress of saving songs for offline, floating at the top of the main
/// screen's tabs while downloads run. Tap to stop them.
class DownloadProgressBar extends StatefulWidget {
  const DownloadProgressBar({super.key});

  @override
  State<DownloadProgressBar> createState() => _DownloadProgressBarState();
}

class _DownloadProgressBarState extends State<DownloadProgressBar> {
  /// The last state with a run, shown while the bar slides away.
  DownloadsState? _shown;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return BlocBuilder<DownloadsCubit, DownloadsState>(
      buildWhen: (a, b) =>
          a.busy != b.busy ||
          a.batchProgress != b.batchProgress ||
          a.batchDone != b.batchDone ||
          a.batchTotal != b.batchTotal ||
          a.active != b.active,
      builder: (context, state) {
        final visible = state.busy && state.batchTotal > 0;
        if (visible) _shown = state;
        final shown = _shown;
        return IgnorePointer(
          ignoring: !visible,
          child: AnimatedSlide(
            offset: visible ? Offset.zero : const Offset(0, -1.5),
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            child: AnimatedOpacity(
              opacity: visible ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: shown == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: EdgeInsets.only(
                        top: top + 4,
                        left: 16,
                        right: 16,
                      ),
                      child: _Pill(state: shown),
                    ),
            ),
          ),
        );
      },
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.state});

  final DownloadsState state;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final current = (state.batchDone + 1).clamp(1, state.batchTotal);
    final title = state.active?.displayTitle;
    return Material(
      color: const Color(0xF21A1C1E),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final cubit = context.read<DownloadsCubit>();
          final ok = await showConfirmDialog(
            context,
            title: 'Stop saving',
            message:
                'Stop saving songs for offline? Songs already saved stay on this phone.',
            confirmLabel: 'Stop',
          );
          if (ok) cubit.cancel();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(Icons.download_rounded, size: 14, color: primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      title == null
                          ? 'Saving for offline'
                          : 'Saving for offline · $title',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$current of ${state.batchTotal}',
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 12,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: state.batchProgress),
                  duration: const Duration(milliseconds: 300),
                  builder: (context, value, _) => LinearProgressIndicator(
                    value: value,
                    minHeight: 3,
                    color: primary,
                    backgroundColor: Colors.white12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
