import 'dart:async';
import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/controllers/local_track_batch_actions.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/services/link/link_protocol.dart'
    show isLinkPhoneSourceId;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/screens/downloaded_album_screen.dart';
import 'package:mornye/screens/local_album_screen.dart';
import 'package:mornye/screens/lyrics_share_screen.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/lyrics_sidecar.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/models/library_database_models.dart'
    show LocalLibraryItem;
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/file_access.dart'
    show isContentUri, stripCueTrackSuffix;
import 'package:mornye/utils/saf_display_path.dart' show formatSafUriForDisplay;
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/cover_viewer.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/sheet_pages.dart' show SheetFlow;
import 'package:mornye/widgets/song_share_sheet.dart' show showSongShare;

/// Context menu groups for library files (downloaded or scanned), acting on
/// [items]: the selection the menu was opened on.
///
/// The playback and playlist actions match [LibrarySelectionPlaybackActions];
/// the screen passes its own selection-bar callbacks for the rest, and omits
/// those it does not offer. Mornye Link adds "Send to (phone)" and "Save to
/// this computer" while a phone is connected. Actions that finish with the
/// menu (play, queue, playlist, transfers, album, copy, details) call
/// [onDone] to end the selection; the bulk actions keep it and end it
/// themselves. A menu for a whole album passes [playlistName], which a
/// playlist made from it starts with.
List<List<ContextMenuAction>> libraryTrackMenuGroups(
  BuildContext context,
  WidgetRef ref, {
  required List<UnifiedLibraryItem> items,
  VoidCallback? onPlay,
  VoidCallback? onOpenDetails,
  VoidCallback? onDone,
  void Function(ReEnrichTask task)? onReEnrich,
  VoidCallback? onConvert,
  VoidCallback? onDelete,
  String? playlistName,
}) {
  if (items.isEmpty) return const [];
  final l10n = context.l10n;
  final root = Navigator.of(context, rootNavigator: true).context;
  final count = items.length;
  final showPlayer = ref.read(playerUiEnabledProvider);

  Future<void> enqueue({required bool playNext}) async {
    await enqueueLibraryItemsWithFeedback(
      root,
      ref.read(musicPlayerControllerProvider),
      items,
      playNext: playNext,
    );
    onDone?.call();
  }

  return [
    if (count == 1 && onDone != null)
      [_favoriteAction(context, ref, items.single, onDone: onDone)],
    [
      if (showPlayer)
        ContextMenuAction(
          icon: Icons.queue_music,
          label: l10n.trackAddToQueue,
          kind: MenuKind.addToQueue,
          onSelected: () => enqueue(playNext: false),
        ),
      if (showPlayer)
        ContextMenuAction(
          icon: Icons.playlist_play,
          label: l10n.trackPlayNext,
          kind: MenuKind.playNext,
          onSelected: () => enqueue(playNext: true),
        ),
      ContextMenuAction(
        icon: Icons.playlist_add,
        label: l10n.collectionAddToPlaylist,
        kind: MenuKind.addToPlaylist,
        onSelected: () => _endingWith(
          root,
          () => showAddTracksToPlaylistSheet(root, ref, [
            for (final item in items) item.toTrack(),
          ], playlistNamePrefill: playlistName),
          onDone,
        ),
      ),
    ],
    if (count == 1 && onDone != null)
      [
        ContextMenuAction(
          icon: Icons.format_quote_outlined,
          label: l10n.lyricsShareTitle,
          kind: MenuKind.shareLyrics,
          onSelected: () async {
            onDone();
            await _shareLibraryItemLyrics(root, items.single);
          },
        ),
        ContextMenuAction(
          icon: Icons.album_outlined,
          label: l10n.homeGoToAlbum,
          kind: MenuKind.album,
          short: _named(items.single.albumName),
          value: _named(items.single.albumName) == null
              ? null
              : l10n.trackAlbum,
          onSelected: () {
            onDone();
            _openLocalAlbumForItem(root, items.single);
          },
        ),
        if (onOpenDetails != null)
          ContextMenuAction(
            icon: Icons.info_outline,
            label: l10n.desktopMenuShowDetails,
            onSelected: () {
              onDone();
              onOpenDetails();
            },
          ),
        ContextMenuAction(
          icon: Icons.image_outlined,
          label: l10n.coverViewerOpen,
          onSelected: () async {
            onDone();
            final song = items.single;
            await openCoverViewer(
              root,
              cover: _coverOf(song),
              songFile: song.filePath,
              title: song.trackName,
              artist: song.artistName,
            );
          },
        ),
      ],
    [
      if (onDelete != null)
        ContextMenuAction(
          icon: Icons.delete_outline,
          label: l10n.selectionDeleteTracksCount(count),
          destructive: true,
          kind: MenuKind.asks,
          onSelected: onDelete,
        ),
    ],
  ];
}

Future<void> _openLocalAlbumForItem(
  BuildContext context,
  UnifiedLibraryItem item,
) async {
  final albumName = item.albumName.trim();
  if (albumName.isEmpty) {
    showAppSnackBar(
      context,
      content: const Text('Información del álbum local no disponible'),
    );
    return;
  }
  final artistName =
      (item.localItem?.albumArtist?.trim().isNotEmpty == true
              ? item.localItem!.albumArtist!
              : item.historyItem?.albumArtist?.trim().isNotEmpty == true
              ? item.historyItem!.albumArtist!
              : item.artistName)
          .trim();
  if (item.localItem != null) {
    final local = item.localItem!;
    final albumKey = LibraryDatabase.albumKeyFor(
      albumName,
      local.albumArtist,
      local.artistName,
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LocalAlbumScreen(
          albumName: albumName,
          artistName: artistName,
          coverPath: local.coverPath,
          tracks: const [],
          loadTracks: () async {
            var rows = albumKey.isNotEmpty
                ? await LibraryDatabase.instance.getQueueLocalAlbumTracksByKey(
                    albumKey,
                  )
                : await LibraryDatabase.instance.getQueueLocalAlbumTracks(
                    albumName,
                    artistName,
                  );
            if (rows.isEmpty) {
              rows = await LibraryDatabase.instance.getQueueLocalAlbumTracks(
                albumName,
                artistName,
              );
            }
            return rows.map(LocalLibraryItem.fromJson).toList(growable: false);
          },
        ),
      ),
    );
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => DownloadedAlbumScreen(
        albumName: albumName,
        artistName: artistName,
        coverUrl: item.coverUrl,
        sampleFile: item.filePath,
      ),
    ),
  );
}

Future<void> _shareLibraryItemLyrics(
  BuildContext context,
  UnifiedLibraryItem item,
) async {
  final cover = _coverOf(item);
  final path = item.filePath;
  final mediaItem = MediaItem(
    id: path.isNotEmpty ? path : item.id,
    title: item.trackName,
    artist: item.artistName,
    album: item.albumName,
    artUri: cover != null && cover.isNotEmpty ? Uri.tryParse(cover) : null,
    extras: {'path': path, 'filePath': path, 'source': path},
  );
  ParsedLyrics parsed = ParsedLyrics.empty;
  final controller = PlayerMetadataController();
  try {
    await controller.load(mediaItem, inspectUnresolvedContentUri: true);
    if (controller.loading) {
      final done = Completer<void>();
      void listener() {
        if (!controller.loading && !done.isCompleted) {
          controller.removeListener(listener);
          done.complete();
        }
      }

      controller.addListener(listener);
      await done.future.timeout(
        const Duration(seconds: 4),
        onTimeout: () => controller.removeListener(listener),
      );
    }
    parsed = controller.lyrics;
  } finally {
    controller.dispose();
  }
  // Fallback: directly read .lrc sidecar or embedded file metadata if needed.
  if (parsed.isEmpty && path.isNotEmpty) {
    try {
      final sidecarRaw = await const LyricsSidecarStore(
        extension: lrcExtension,
      ).read(path);
      if (sidecarRaw != null && sidecarRaw.trim().isNotEmpty) {
        parsed = await LyricsParser.parseAsyncNative(sidecarRaw);
      }
    } catch (_) {}
  }
  if (parsed.isEmpty && path.isNotEmpty) {
    try {
      final meta = await PlatformBridge.readFileMetadata(path);
      final raw = meta['lyrics']?.toString() ?? '';
      if (raw.trim().isNotEmpty) {
        parsed = await LyricsParser.parseAsyncNative(raw);
      }
    } catch (_) {}
  }
  if (!context.mounted) return;
  if (parsed.isEmpty) {
    showAppSnackBar(context, content: Text(context.l10n.nowPlayingNoLyrics));
    return;
  }
  await openLyricsShare(context, mediaItem: mediaItem, lyrics: parsed);
}

/// Runs [action] and then [onDone], which ends the selection. A menu the
/// person went back to keeps it.
Future<void> _endingWith(
  BuildContext context,
  Future<void> Function() action,
  VoidCallback? onDone,
) async {
  final paged = materialRefreshedLayout(context);
  if (!paged) onDone?.call();
  if (await SheetFlow.leavesMenu(action) && paged) onDone?.call();
}

String? _named(String name) => name.trim().isEmpty ? null : name;

/// Covers of [items] for a menu's fan, each album's once.
List<String> menuCoversOf(Iterable<UnifiedLibraryItem> items) =>
    _firstThree(items, _coverOf);

// Stop as soon as the header is full, even for Select all.
List<String> _firstThree(
  Iterable<UnifiedLibraryItem> items,
  String? Function(UnifiedLibraryItem) read,
) {
  final values = <String>{};
  for (final item in items) {
    if (read(item) case final value?) values.add(value);
    if (values.length == 3) break;
  }
  return values.toList();
}

String? _coverOf(UnifiedLibraryItem item) {
  final cover = item.localCoverPath ?? item.coverUrl;
  return cover == null || cover.trim().isEmpty ? null : cover;
}

/// What the header of [libraryTrackMenuGroups] shows of its songs: one
/// song with its quality, or how many there are with a few of their covers.
/// A menu for a whole album or folder gives its own [title] and [subtitle].
MenuSubject libraryTrackMenuSubject(
  BuildContext context,
  List<UnifiedLibraryItem> items, {
  String? title,
  String? subtitle,
}) {
  final count = context.l10n.queueTrackCount(items.length);
  if (title != null || items.length == 1) {
    final song = items.firstOrNull;
    return MenuSubject(
      title: title ?? song!.trackName,
      subtitle: title == null ? song!.artistName : subtitle ?? count,
      note: title == null
          ? song!.quality
          : subtitle == null
          ? null
          : count,
      art: song == null ? null : _coverOf(song),
      songFile: song?.filePath,
      icon: Icons.music_note,
    );
  }
  return MenuSubject(
    title: count,
    subtitle: _firstThree(items, (item) => item.artistName).join(', '),
    arts: menuCoversOf(items),
    icon: Icons.library_music_outlined,
  );
}

/// The menu of one library song where rows have no selection of their own.
Future<void> showLibrarySongMenu(
  BuildContext context,
  WidgetRef ref,
  UnifiedLibraryItem song,
  Offset position, {
  required VoidCallback onPlay,
}) {
  final page = Scaffold.of(context).context;
  return showContextMenu(
    context,
    position: position,
    title: song.trackName,
    subtitle: song.artistName,
    subject: libraryTrackMenuSubject(context, [song]),
    groups: libraryTrackMenuGroups(
      context,
      ref,
      items: [song],
      onPlay: onPlay,
      onDone: () {},
      onOpenDetails: () async {
        await prepareTrackDetailsCover(
          page,
          song.filePath,
          fallback: song.localCoverPath ?? song.coverUrl,
        );
        if (!page.mounted) return;
        await pushPage<void>(
          page,
          (_) => TrackMetadataScreen(
            item: song.historyItem,
            localItem: song.localItem,
          ),
        );
      },
    ),
  );
}

/// The clipboard text for one library song. No file access is needed.
String libraryTrackInfoText(AppLocalizations l10n, UnifiedLibraryItem item) {
  final duration = AlbumTrackTime.compact.label(
    item.historyItem?.duration ?? item.localItem?.duration,
  );
  final fields = [
    (l10n.editMetadataFieldTitle, item.trackName),
    (l10n.trackArtist, item.artistName),
    (l10n.trackAlbum, item.albumName),
    (l10n.trackDuration, duration),
    (l10n.desktopMenuFile, _trackFileName(item)),
  ];
  return [
    for (final (label, value) in fields)
      if (value != null && value.trim().isNotEmpty) '$label: ${value.trim()}',
  ].join('\n');
}

/// Keep folders, query parameters and opaque phone document IDs private.
String? _trackFileName(UnifiedLibraryItem item) {
  String nameOf(String path) => path.replaceAll('\\', '/').split('/').last;
  final saved = item.historyItem?.safFileName?.trim();
  if (saved != null && saved.isNotEmpty) return nameOf(saved);
  var path = stripCueTrackSuffix(item.filePath.trim());
  if (path.startsWith('EXISTS:')) path = path.substring(7);
  if (isContentUri(path)) {
    final display = formatSafUriForDisplay(path);
    if (display == path ||
        display == '/storage/emulated/0' ||
        display == 'SD Card') {
      return null;
    }
    return nameOf(display);
  }
  if (!path.contains('://')) return nameOf(path);
  final uri = Uri.tryParse(path);
  if (uri == null ||
      (uri.scheme != 'network' && uri.scheme != 'file') ||
      isLinkPhoneSourceId(uri.host)) {
    return null;
  }
  try {
    return nameOf(uri.pathSegments.lastOrNull ?? '');
  } on FormatException {
    return null;
  }
}

/// Favorite for one song row, in its own group before the delete actions
/// as in the reference app; Material names it Loved.
ContextMenuAction _favoriteAction(
  BuildContext context,
  WidgetRef ref,
  UnifiedLibraryItem item, {
  required VoidCallback onDone,
}) {
  final l10n = context.l10n;
  final track = item.toTrack();
  final mornye = context.isMornye;
  // Material's menu has a heart that fills, and stays open for it.
  final heart = materialRefreshedLayout(context);
  ContextMenuAction action(bool loved, [WidgetRef? menu]) => ContextMenuAction(
    icon: heart
        ? (loved ? Icons.favorite : Icons.favorite_border)
        : (loved ? Icons.star_rounded : Icons.star_outline_rounded),
    label: mornye
        ? (loved ? l10n.mornyeFavorited : l10n.mornyeFavorite)
        : (loved
              ? l10n.trackOptionRemoveFromLoved
              : l10n.trackOptionAddToLoved),
    kind: MenuKind.love,
    checked: heart && loved,
    stays: true,
    live: !heart
        ? null
        : (menu) => action(
            menu.watch(
              libraryCollectionsProvider.select((all) => all.isLoved(track)),
            ),
            menu,
          ),
    onSelected: () {
      if (!heart) onDone();
      (menu ?? ref)
          .read(libraryCollectionsProvider.notifier)
          .toggleLoved(track);
    },
  );

  return action(ref.read(libraryCollectionsProvider).isLoved(track));
}
