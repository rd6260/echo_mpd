import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/bloc/playlists/playlists_bloc.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Asks for a single line of text. Returns `null` when cancelled.
Future<String?> showTextInputDialog(
  BuildContext context, {
  required String title,
  String initialValue = '',
  String hint = '',
  String confirmLabel = 'Save',
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => _TextInputDialog(
      title: title,
      initialValue: initialValue,
      hint: hint,
      confirmLabel: confirmLabel,
    ),
  );
}

class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({
    required this.title,
    required this.initialValue,
    required this.hint,
    required this.confirmLabel,
  });

  final String title;
  final String initialValue;
  final String hint;
  final String confirmLabel;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) return;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text(widget.title, style: const TextStyle(color: Colors.white)),
      content: TextField(
        controller: _controller,
        autofocus: true,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          hintText: widget.hint,
          border: const UnderlineInputBorder(),
          focusedBorder: const UnderlineInputBorder(
            borderSide: BorderSide(color: AppColors.primary),
          ),
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel', style: TextStyle(color: Colors.white70)),
        ),
        TextButton(
          onPressed: _submit,
          child: Text(
            widget.confirmLabel,
            style: const TextStyle(color: AppColors.primary),
          ),
        ),
      ],
    );
  }
}

/// Yes/no confirmation. Returns `true` when confirmed.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Delete',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text(title, style: const TextStyle(color: Colors.white)),
      content: Text(message, style: const TextStyle(color: Colors.white70)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel', style: TextStyle(color: Colors.white70)),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(
            confirmLabel,
            style: const TextStyle(color: AppColors.primary),
          ),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Lets the user pick (or create) a playlist and adds [songs] to it.
Future<void> showAddToPlaylistSheet(
  BuildContext context,
  List<Track> songs,
) async {
  final bloc = context.read<PlaylistsBloc>();
  final name = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (context) =>
        BlocProvider.value(value: bloc, child: const _PlaylistPickerSheet()),
  );
  if (name == null || !context.mounted) return;
  bloc.add(SongsAddedToPlaylist(name, songs));
}

class _PlaylistPickerSheet extends StatelessWidget {
  const _PlaylistPickerSheet();

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.7,
      ),
      decoration: const BoxDecoration(
        color: Color(0xFF0D0D0D),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Text(
                'Add to playlist',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            ListTile(
              leading: const _PlaylistIcon(icon: Icons.add),
              title: const Text(
                'New playlist',
                style: TextStyle(color: Colors.white),
              ),
              onTap: () async {
                final name = await showTextInputDialog(
                  context,
                  title: 'New playlist',
                  hint: 'Playlist name',
                  confirmLabel: 'Create',
                );
                if (name != null && context.mounted) {
                  Navigator.of(context).pop(name);
                }
              },
            ),
            const Divider(height: 1, color: AppColors.divider),
            Flexible(
              child: BlocBuilder<PlaylistsBloc, PlaylistsState>(
                builder: (context, state) {
                  if (!state.loaded) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  return ListView(
                    shrinkWrap: true,
                    children: [
                      // Rule-based playlists choose their own tracks.
                      for (final p in state.playlists.where(
                        (p) => !p.isRuleBased,
                      ))
                        ListTile(
                          leading: const _PlaylistIcon(icon: Icons.queue_music),
                          title: Text(
                            p.name,
                            style: const TextStyle(color: Colors.white),
                          ),
                          onTap: () => Navigator.of(context).pop(p.name),
                        ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _PlaylistIcon extends StatelessWidget {
  const _PlaylistIcon({required this.icon});
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, color: Colors.white70),
    );
  }
}

class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.only(top: 8),
        width: 36,
        height: 4,
        decoration: BoxDecoration(
          color: const Color(0xFF444444),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}
