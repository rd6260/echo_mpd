<div align="center" style="padding: 40px 0;">
  <img src="src/echo_mpd_logo_inverted.svg" alt="description" width="140"/>
</div>

# 🎵 Echo MPD - A Modern MPD Mobile Client

A clean, modern, and feature-rich mobile remote for [MPD (Music Player Daemon)](https://www.musicpd.org/), built with a focus on simplicity, design, and usability. Think **MPDroid** or **MALP**, but reimagined for 2025.

> ⚠️ This project is in **early development** – feedback and ideas are welcome!

---

## 📸 Screenshots

> Early preview –

![App Preview Screenshot](src/screenshots/app_preview.png)



## ✨ Features

- Modern UI with smooth transitions
- Intuitive browsing by artist, album, genre, and playlist
- High quality album art support (last.fm)



## 🏗️ Architecture

State management uses [flutter_bloc](https://pub.dev/packages/flutter_bloc):

- `lib/data/` – repositories. `MpdRepository` owns the MPD connections (a command
  connection plus an `idle` connection that streams server changes), auto-reconnects
  and pauses while the app is in the background. `AlbumArtRepository` resolves covers
  (disk cache → Last.fm → embedded art via MPD).
- `lib/bloc/` – one bloc per concern: connection, player (+ `ProgressCubit` ticker),
  queue, favorites, library, playlists, playlist detail, search, lyrics, settings.
- `lib/screen/`, `lib/widgets/` – UI only; no direct MPD access.

### Tests

```sh
flutter test                                    # unit, bloc and widget tests
MPD_TEST_PORT=6611 flutter test test/integration  # against a disposable MPD server
```

## 📝 TODOs & 🐞 Known Issues

### 🧩 Features & Improvements
- ✅ Missing screens (tracks, albums, artists, playlists, search, settings)
- ✅ Playlist management (create, rename, delete, reorder, add/remove songs)
- ✅ Consistent theme (`lib/core/theme.dart`)
- 🔜 Media notification / lock-screen controls

### 🐞 Known Issues
*(No major issues reported yet)*  


## 🤝 Contributing

Contributions, ideas, and feedback are always welcome!

- 💡 Suggest features or UI improvements
- 🐞 Report bugs and edge cases
- 📱 Test on different devices and share feedback

> To get involved, open an issue or discussion thread. PRs coming soon when the codebase is ready.

---

## 🙏 Acknowledgments

- [Music Player Daemon](https://www.musicpd.org/)
- Inspiration from MALP, [MissingCore Music app](https://github.com/MissingCore/Music), ncmpcpp and other FOSS projects
- **Last.fm** for high quality album arts
- **musixmatch** for synced lyrics
