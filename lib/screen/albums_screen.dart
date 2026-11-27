import 'package:echo_mpd/bloc/library/library_bloc.dart';
import 'package:echo_mpd/widgets/album_card.dart';
import 'package:echo_mpd/widgets/library_state_builder.dart';
import 'package:echo_mpd/widgets/tab_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class AlbumsScreen extends StatefulWidget {
  const AlbumsScreen({super.key});

  @override
  State<AlbumsScreen> createState() => _AlbumsScreenState();
}

class _AlbumsScreenState extends State<AlbumsScreen>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return LibraryStateBuilder(
      title: 'Albums',
      isEmpty: (s) => s.albums.isEmpty,
      emptyMessage: 'No albums in the library',
      builder: (context, state) => TabPage(
        title: 'Albums',
        subtitle: '${state.albums.length} albums',
        onRefresh: () async => context.read<LibraryBloc>().add(
          const LibraryRequested(force: true),
        ),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 200,
                mainAxisSpacing: 16,
                crossAxisSpacing: 16,
                childAspectRatio: 0.78,
              ),
              itemCount: state.albums.length,
              itemBuilder: (context, index) =>
                  AlbumCard(album: state.albums[index]),
            ),
          ),
        ],
      ),
    );
  }
}
