part of 'stats_screen.dart';

/// Albums the server sends at most (its stats `limit` cap).
const _chartMaxAlbums = 200;

/// The period's top albums as a framed grid of covers, like a Last.fm chart,
/// with its size and options above it. A section of More stats.
class _AlbumChartSection extends StatefulWidget {
  const _AlbumChartSection({required this.state, required this.generation});

  /// The period and source to chart.
  final StatsState state;

  /// Changes when More stats is refreshed: load again.
  final int generation;

  @override
  State<_AlbumChartSection> createState() => _AlbumChartSectionState();
}

/// An album in the chart and its cover (null: none found).
class _ChartAlbum {
  const _ChartAlbum(this.entry, this.track, this.cover);
  final StatsEntry entry;

  /// A library track of the album, or a stand-in carrying its name and
  /// artist for the cover lookup.
  final Track track;
  final File? cover;
}

class _AlbumChartSectionState extends State<_AlbumChartSection> {
  static const _presets = [3, 4, 5, 6, 8, 10];

  int _rows = 3;
  int _cols = 3;
  bool _titles = true;
  bool _plays = false;
  bool _skipMissing = false;
  late Future<List<_ChartAlbum>> _albums = _load();

  StatsState get _s => widget.state;

  @override
  void didUpdateWidget(_AlbumChartSection old) {
    super.didUpdateWidget(old);
    if (old.generation != widget.generation) _albums = _load();
  }

  Future<List<_ChartAlbum>> _load() async {
    final backend = context.read<BackendRouter>();
    final art = context.read<AlbumArtRepository>();
    final songs = {
      for (final s in context.read<LibraryBloc>().state.songs)
        if (s.echoId != null) s.echoId!: s,
    };
    final (stats, cached: _) = await backend.scrobbleStats(
      _s.range.serverName,
      from: _s.from(DateTime.now()),
      to: _s.to,
      lastfm: _s.source == StatsSource.lastfm,
      limit: _chartMaxAlbums,
    );
    return Future.wait([
      for (final e in stats.topAlbums)
        () async {
          final track =
              songs[e.trackId] ??
              Track(
                file: '',
                album: e.name,
                albumArtist: e.subtitle,
                artist: e.subtitle,
              );
          return _ChartAlbum(e, track, await art.artFor(track));
        }(),
    ]);
  }

  bool get _custom => _rows != _cols || !_presets.contains(_rows);

  Future<void> _pickCustom() async {
    final picked = await showDialog<(int, int)>(
      context: context,
      builder: (_) => _CustomSizeDialog(rows: _rows, cols: _cols),
    );
    if (picked case (final rows, final cols)) {
      setState(() {
        _rows = rows;
        _cols = cols;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _options(),
        FutureBuilder(
          future: _albums,
          builder: (context, snap) {
            if (snap.hasError) {
              final e = snap.error;
              return _message(
                e is BackendException ? e.message : 'Couldn\'t load the chart',
                action: TextButton(
                  onPressed: () => setState(() => _albums = _load()),
                  child: const Text('Retry'),
                ),
              );
            }
            final all = snap.data;
            if (all == null) {
              return const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final albums = [
              for (final a in all)
                if (!_skipMissing || a.cover != null) a,
            ].take(_rows * _cols).toList();
            if (albums.isEmpty) return _message('No albums in this period');
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _frame(albums),
                if (albums.length < _rows * _cols)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: Text(
                      'Only ${albums.length} albums'
                      '${_skipMissing ? ' with covers' : ''} in this period',
                      style: const TextStyle(
                        color: Colors.white38,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _message(String text, {Widget? action}) => Padding(
    padding: const EdgeInsets.all(24),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white54),
          ),
          ?action,
        ],
      ),
    ),
  );

  Widget _options() {
    Widget chip(String label, bool on, ValueChanged<bool> onChanged) =>
        FilterChip(
          label: Text(label),
          selected: on,
          onSelected: (v) => setState(() => onChanged(v)),
          showCheckmark: false,
          selectedColor: AppColors.primary,
          backgroundColor: AppColors.surfaceHigh,
          side: BorderSide.none,
          labelStyle: TextStyle(
            color: on ? Colors.white : Colors.white70,
            fontSize: 13,
          ),
        );
    // Presets, then Custom (showing the custom size once chosen).
    const custom = -1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: _Segmented<int>(
              values: const [..._presets, custom],
              selected: _custom ? custom : _rows,
              label: (n) => n != custom
                  ? '$n×$n'
                  : _custom
                  ? '$_rows×$_cols'
                  : 'Custom',
              onChanged: (n) {
                if (n == custom) {
                  _pickCustom();
                } else {
                  setState(() => _rows = _cols = n);
                }
              },
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              chip('Titles', _titles, (v) => _titles = v),
              chip('Plays', _plays, (v) => _plays = v),
              chip(
                'Skip albums without covers',
                _skipMissing,
                (v) => _skipMissing = v,
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// The grid inside one border, with a margin around it.
  Widget _frame(List<_ChartAlbum> albums) {
    final library = context.read<LibraryBloc>().state;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white24),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final tile = constraints.maxWidth / _cols;
            final px = (tile * MediaQuery.devicePixelRatioOf(context)).round();
            return GridView.count(
              crossAxisCount: _cols,
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (final a in albums)
                  GestureDetector(
                    onTap: () {
                      final album = a.track.echoId == null
                          ? null
                          : library.albumForSong(a.track);
                      if (album != null) AppNavigator.album(context, album);
                    },
                    child: _ChartTile(
                      album: a,
                      tile: tile,
                      cacheWidth: px,
                      titles: _titles,
                      plays: _plays,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Picks rows × columns, up to [_chartMaxAlbums] albums in all.
class _CustomSizeDialog extends StatefulWidget {
  const _CustomSizeDialog({required this.rows, required this.cols});
  final int rows;
  final int cols;

  @override
  State<_CustomSizeDialog> createState() => _CustomSizeDialogState();
}

class _CustomSizeDialogState extends State<_CustomSizeDialog> {
  static const _max = 20;
  late int _rows = widget.rows.clamp(1, _max);
  late int _cols = widget.cols.clamp(1, _max);

  @override
  Widget build(BuildContext context) {
    final total = _rows * _cols;
    final ok = total <= _chartMaxAlbums;
    Widget slider(String label, int value, ValueChanged<int> onChanged) => Row(
      children: [
        SizedBox(width: 72, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.toDouble(),
            min: 1,
            max: _max.toDouble(),
            divisions: _max - 1,
            label: '$value',
            onChanged: (v) => setState(() => onChanged(v.round())),
          ),
        ),
        SizedBox(width: 24, child: Text('$value', textAlign: TextAlign.end)),
      ],
    );
    return AlertDialog(
      title: const Text('Chart size'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          slider('Rows', _rows, (v) => _rows = v),
          slider('Columns', _cols, (v) => _cols = v),
          const SizedBox(height: 8),
          Text(
            ok
                ? '$_rows×$_cols · $total albums'
                : '$total albums: at most $_chartMaxAlbums',
            style: TextStyle(color: ok ? Colors.white70 : Colors.redAccent),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: ok ? () => Navigator.pop(context, (_rows, _cols)) : null,
          child: const Text('Show'),
        ),
      ],
    );
  }
}

/// A cover with the album, artist and plays over its bottom edge.
class _ChartTile extends StatelessWidget {
  const _ChartTile({
    required this.album,
    required this.tile,
    required this.cacheWidth,
    required this.titles,
    required this.plays,
  });

  final _ChartAlbum album;

  /// Logical width of the tile; the text scales with it.
  final double tile;
  final int cacheWidth;
  final bool titles;
  final bool plays;

  @override
  Widget build(BuildContext context) {
    final e = album.entry;
    final cover = album.cover;
    final font = (tile * 0.085).clamp(6.0, 13.0);
    TextStyle small() =>
        TextStyle(color: Colors.white70, fontSize: font * 0.9, height: 1.15);
    final lines = [
      if (titles) ...[
        Text(
          e.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white,
            fontSize: font,
            fontWeight: FontWeight.w700,
            height: 1.15,
          ),
        ),
        if (e.subtitle case final artist? when artist.isNotEmpty)
          Text(
            artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: small(),
          ),
      ],
      if (plays)
        Text(
          '${_count(e.plays)} ${e.plays == 1 ? 'play' : 'plays'}',
          maxLines: 1,
          style: small(),
        ),
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        if (cover != null)
          Image.file(cover, fit: BoxFit.cover, cacheWidth: cacheWidth)
        else
          ColoredBox(
            color: AppColors.background,
            child: Icon(
              Icons.album_rounded,
              color: Colors.white24,
              size: tile * 0.4,
            ),
          ),
        // Small tiles have no room for text.
        if (lines.isNotEmpty && tile >= 40)
          Align(
            alignment: Alignment.bottomCenter,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black87],
                ),
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  tile * 0.05,
                  tile * 0.15,
                  tile * 0.05,
                  tile * 0.04,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final l in lines)
                      SizedBox(width: double.infinity, child: l),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
