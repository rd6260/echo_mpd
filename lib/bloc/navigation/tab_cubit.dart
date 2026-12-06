import 'package:flutter_bloc/flutter_bloc.dart';

enum MainTab {
  home('HOME'),
  queue('QUEUE'),
  tracks('TRACKS'),
  playlists('PLAYLISTS'),
  albums('ALBUMS'),
  artists('ARTISTS'),
  stats('STATS');

  const MainTab(this.label);
  final String label;
}

/// Selected tab of the main screen.
class TabCubit extends Cubit<MainTab> {
  TabCubit() : super(MainTab.home);

  void select(MainTab tab) {
    if (tab != state) emit(tab);
  }
}
