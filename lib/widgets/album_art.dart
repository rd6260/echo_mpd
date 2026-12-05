import 'dart:io';

import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/album_art_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Cover art for [song]'s album, with a placeholder while loading or missing.
class AlbumArt extends StatefulWidget {
  const AlbumArt({
    super.key,
    required this.song,
    this.size,
    this.borderRadius = 4,
    this.fit = BoxFit.cover,
    this.placeholderIconSize,
    this.showPlaceholderLabel = false,
  });

  final Track? song;

  /// Expected logical size, used to decode the image at a lower resolution.
  final double? size;
  final double borderRadius;
  final BoxFit fit;
  final double? placeholderIconSize;
  final bool showPlaceholderLabel;

  @override
  State<AlbumArt> createState() => _AlbumArtState();
}

class _AlbumArtState extends State<AlbumArt> {
  File? _file;
  String? _key;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(AlbumArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    _resolve();
  }

  void _resolve() {
    final song = widget.song;
    if (song == null) {
      _key = null;
      _file = null;
      return;
    }
    final key = AlbumArtRepository.keyFor(song);
    if (key == _key) return;
    _key = key;

    final repo = context.read<AlbumArtRepository>();
    if (repo.isResolved(song)) {
      _file = repo.cached(song);
      return;
    }
    _file = null;
    repo.artFor(song).then((file) {
      if (mounted && _key == key) setState(() => _file = file);
    });
  }

  @override
  Widget build(BuildContext context) {
    final file = _file;
    final Widget child;
    if (file == null) {
      child = _Placeholder(
        iconSize: widget.placeholderIconSize,
        showLabel: widget.showPlaceholderLabel,
      );
    } else {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final cacheSize = widget.size == null
          ? null
          : (widget.size! * dpr).round();
      child = Image.file(
        file,
        key: ValueKey(file.path),
        fit: widget.fit,
        width: double.infinity,
        height: double.infinity,
        cacheWidth: cacheSize,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _Placeholder(
          iconSize: widget.placeholderIconSize,
          showLabel: widget.showPlaceholderLabel,
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: child,
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({this.iconSize, this.showLabel = false});

  final double? iconSize;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final shortest = constraints.biggest.shortestSide;
        final size =
            iconSize ??
            (shortest.isFinite ? (shortest * 0.4).clamp(16, 64) : 24)
                .toDouble();
        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Colors.grey[850]!, Colors.grey[900]!],
            ),
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.music_note, size: size, color: Colors.white38),
                if (showLabel) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'No Album Art',
                    style: TextStyle(color: Colors.white38, fontSize: 16),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
