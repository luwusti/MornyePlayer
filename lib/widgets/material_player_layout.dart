import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/routes/player_morph.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_compact_bar.dart';
import 'package:mornye/widgets/player_fitted_pane.dart';
import 'package:mornye/widgets/player_gesture_regions.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_kind_widgets.dart';
import 'package:mornye/widgets/player_lyric_preview.dart';
import 'package:mornye/widgets/player_lyrics.dart';
import 'package:mornye/widgets/player_lyrics_controls.dart';
import 'package:mornye/widgets/player_metadata_title.dart';
import 'package:mornye/widgets/playback_source_label.dart';
import 'package:mornye/widgets/player_playback_controls.dart';
import 'package:mornye/widgets/player_title_shade.dart';
import 'package:mornye/widgets/player_track_crossfade.dart';
import 'package:mornye/widgets/player_volume_control.dart';
import 'package:mornye/widgets/top_bar_frost.dart';
import 'package:mornye/widgets/up_next/up_next_stage.dart';

/// Shortest side of a window that is a phone, held either way.
const double _phoneShortestSide = 600;

/// Height of the upright player column below which the volume row drops:
/// the controls with it take about 370 at the default text size, and the
/// cover or lyrics keep a strip. Larger text needs a taller column.
const double _volumeMinColumnHeight = 420;

/// Height of the upright column below which the compact player takes it:
/// the controls without the volume row take about 306 and keep a strip.
/// It is [materialPlayerFullMinHeight] less the header and footer.
const double _fullColumnMinHeight = 350;

/// Whether this is a phone in the Material style, held either way: its
/// player keeps the volume row off until chosen. Tablets, computers and the
/// Mornye style keep theirs.
bool materialPhone(BuildContext context) =>
    !context.isMornye &&
    !isDesktopPlatform &&
    MediaQuery.sizeOf(context).shortestSide < _phoneShortestSide;

/// Whether the Material player takes its phone form, on a [materialPhone]
/// held upright: plain transport and footer, a header without a title.
bool materialPhonePlayer(BuildContext context) =>
    materialPhone(context) && !playerLandscape(MediaQuery.sizeOf(context));

class MaterialPlayerLayout extends StatelessWidget {
  const MaterialPlayerLayout({
    super.key,
    required this.mediaItem,
    required this.metadata,
    required this.seekPreview,
    required this.colorScheme,
    required this.showLyrics,
    required this.lyricsBuilder,
    required this.onOpenQueue,
    this.onOpenLyrics,
    this.fullScreenArtwork = false,
    this.titleTop,
    this.above = 0,
    this.landscapeLyricsArtwork = false,
    this.barHeight = 0,
    this.immersive = false,
    this.compactPlayer = false,
    this.onCompactPlayerTouch,
    this.showSourceLabel = true,
  });

  /// False where the Playing on row names the song's source instead.
  final bool showSourceLabel;
  final MediaItem mediaItem;
  final PlayerMetadataController metadata;
  final PlaybackSeekPreview seekPreview;
  final ColorScheme colorScheme;
  final bool showLyrics;
  final WidgetBuilder lyricsBuilder;
  final VoidCallback onOpenQueue;
  final VoidCallback? onOpenLyrics;

  /// The page backdrop paints the cover; this area only keeps its gestures.
  final bool fullScreenArtwork;

  /// Told where the title starts on the page, for the shade behind it on a
  /// [fullScreenArtwork] cover.
  final ValueNotifier<double?>? titleTop;

  /// How far below the top of the page this layout starts.
  final double above;

  /// How much of the top the page's own bar covers. The lyrics pass under
  /// it to the top of the screen; everything else stays below.
  final double barHeight;

  /// Replaces landscape track details with artwork alongside the lyrics.
  final bool landscapeLyricsArtwork;

  /// Lyrics left idle while playing: the title and controls fold away so
  /// the lyrics fill the column.
  final bool immersive;

  /// Immersive portrait lyrics shrink the title and controls to a smaller
  /// player instead of folding them away entirely.
  final bool compactPlayer;

  /// A touch landed on the compact player, before the page's own listener
  /// sees it.
  final VoidCallback? onCompactPlayerTouch;

  @override
  Widget build(BuildContext context) => MediaQuery.removePadding(
    context: context,
    removeTop: barHeight > 0,
    child: Builder(builder: _build),
  );

  Widget _belowBar(Widget child) => Padding(
    padding: EdgeInsets.only(top: barHeight),
    child: child,
  );

  /// Lightweight fade under the top bar so Player <-> Lyrics transitions
  /// stay 60/120fps without per-frame backdrop blur recomputation.
  Widget _underBar(Widget lyrics) => LyricsRoomAbove(
    height: barHeight,
    fade: (clear: math.max(0.0, barHeight - 28), whole: barHeight),
    child: RepaintBoundary(child: lyrics),
  );

  Widget _build(BuildContext context) {
    // The footer folds away one frame at a time. Let the lyrics take that
    // room without rebuilding the lyrics, title and transport at each height.
    final plainLyrics = Builder(builder: lyricsBuilder);
    final lyrics = barHeight > 0 ? _underBar(plainLyrics) : plainLyrics;
    final landscape = playerLandscape(MediaQuery.sizeOf(context));
    final artworkBesideLyrics = landscapeLyricsArtwork && landscape;
    final landscapeHeader = artworkBesideLyrics
        ? _metadataAndControls(context, compact: true, showControls: false)
        : const <Widget>[];
    Widget column({required bool showVolume}) => Builder(
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: _metadataAndControls(context, showVolume: showVolume),
      ),
    );
    final withVolume = column(showVolume: true);
    final withoutVolume = column(showVolume: false);
    late final compactBar = PlayerCompactBar(
      mediaItem: mediaItem,
      seekPreview: seekPreview,
      colorScheme: colorScheme,
      onOpenQueue: onOpenQueue,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight - barHeight;
        final dpr = MediaQuery.devicePixelRatioOf(context);
        int decodeWidth(double size) => math.max(1, (size * dpr).round());
        late final change = playerTrackChangeMotion(context);
        late final scale = AppMotion.spatialSlow(context, change);
        Widget picture(
          MediaItem item,
          double side,
          double? decodeSize,
        ) => SizedBox(
          width: side,
          height: side,
          // A track change keeps the old cover until the new one has a frame.
          child: PlayerArtwork(
            artUri: item.artUri?.toString(),
            trackAnimation: item.extras?['trackArtworkAnimation'] as String?,
            colorScheme: colorScheme,
            cacheWidth: decodeWidth(decodeSize ?? side),
            crossfade: change,
            crossfadeScale: scale,
          ),
        );

        Widget artworkAt(double artSize, {double? decodeSize}) =>
            fullScreenArtwork
            ? const PlayerArtworkDragRegion(
                child: ColoredBox(
                  color: Colors.transparent,
                  child: SizedBox.expand(),
                ),
              )
            : Center(
                child: PlayerArtworkDragRegion(
                  child: Hero(
                    tag: playerCoverHeroTag(context),
                    createRectTween: NowPlayingRoute.coverFlightOf(context),
                    // On the route's own time, as the surface moves.
                    curve: Curves.linear,
                    transitionOnUserGestures: true,
                    child: Consumer(
                      builder: (context, ref, artwork) {
                        final resting =
                            !ref.watch(playbackPlayingProvider) &&
                            !ref.watch(playbackLoadingProvider);
                        final restingScale = resting ? 0.96 : 1.0;
                        // The small cover of a short window keeps a
                        // corner in proportion.
                        final radius = artSize < 96
                            ? (resting ? 16.0 : 12.0)
                            : (resting ? 26.0 : 20.0);
                        // Flutter keeps a Hero's original child throughout
                        // a flight. A held drag can outlast that song.
                        final flying = PlayerCoverFlight.active(context);
                        final item = flying
                            ? ref.watch(currentMediaItemProvider).value
                            : null;
                        final image = RepaintBoundary(
                          child: item == null || identical(item, mediaItem)
                              ? artwork
                              : picture(item, artSize, decodeSize),
                        );
                        if (flying) {
                          // Only a paused cover changes scale inside the slot.
                          final cover = ClipRRect(
                            borderRadius: BorderRadius.circular(radius),
                            child: image,
                          );
                          return Builder(
                            builder: (context) {
                              final progress = resting
                                  ? PlayerCoverFlight.toPlayerOf(context)!
                                  : 0.0;
                              return Transform.scale(
                                scale: 1 + (restingScale - 1) * progress,
                                child: cover,
                              );
                            },
                          );
                        }
                        // Outside a flight the panel-sized cover follows
                        // the slow spatial spring.
                        final motion = AppMotion.spatialSlow(
                          context,
                          const AppMotionSpec(Duration.zero, Curves.linear),
                        );
                        return AnimatedScale(
                          scale: restingScale,
                          duration: motion.duration,
                          curve: motion.curve,
                          // A phone's cover grows out of the mini player's
                          // in place, under the title.
                          child: UpNextPart(
                            role: UpNextPartRole.cover,
                            corner: radius,
                            pictureWidth: decodeWidth(decodeSize ?? artSize),
                            child: PlayerMorphPart(
                              role: PlayerMorphRole.cover,
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(end: radius),
                                duration: motion.duration,
                                curve: motion.curve,
                                builder: (context, radius, artwork) =>
                                    DecoratedBox(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(
                                          radius,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: 0.26,
                                            ),
                                            blurRadius: 24,
                                            offset: const Offset(0, 10),
                                          ),
                                        ],
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(
                                          radius,
                                        ),
                                        child: artwork,
                                      ),
                                    ),
                                child: image,
                              ),
                            ),
                          ),
                        );
                      },
                      child: picture(mediaItem, artSize, decodeSize),
                    ),
                  ),
                ),
              );

        Widget cover() => LayoutBuilder(
          key: const ValueKey('material-player-cover'),
          builder: (context, area) => Consumer(
            builder: (context, ref, _) {
              final scale = ref.watch(
                settingsProvider.select((s) => s.playerCoverSize),
              );
              final width = math.min(
                playerCoverMaxSize(
                  MediaQuery.sizeOf(context),
                  userScale: AdaptiveUiScale.userOf(context),
                ),
                area.maxWidth - 20,
              );
              final side = math.max(0.0, math.min(width, area.maxHeight - 4));
              final queue = ref.watch(playQueueProvider).value ?? const [];
              final qIdx = ref.watch(currentQueueIndexProvider);
              final prevItem =
                  (qIdx > 0 && qIdx - 1 < queue.length) ? queue[qIdx - 1] : null;
              final nextItem =
                  (qIdx >= 0 && qIdx + 1 < queue.length) ? queue[qIdx + 1] : null;
              Widget neighborCover(MediaItem? item) {
                if (item == null) return const SizedBox.shrink();
                return SizedBox.square(
                  dimension: side * scale,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: PlayerArtwork(
                      artUri: item.artUri?.toString(),
                      colorScheme: colorScheme,
                      cacheWidth: decodeWidth(side * scale),
                      iconSize: 48,
                      songFile: item.extras?['source']?.toString(),
                    ),
                  ),
                );
              }
              // Beside the lyrics the cover grows as the bars fold. Share
              // one decode at its widest size through the whole motion.
              return _ArtworkSwipeCarousel(
                mediaId: mediaItem.id,
                side: side * scale,
                prevCover: prevItem != null ? neighborCover(prevItem) : null,
                nextCover: nextItem != null ? neighborCover(nextItem) : null,
                onNext: () {
                  PlayerArtwork.suppressBlurBriefly();
                  ref.read(musicPlayerControllerProvider).next();
                },
                onPrevious: () {
                  PlayerArtwork.suppressBlurBriefly();
                  ref.read(musicPlayerControllerProvider).previous();
                },
                child: artworkAt(
                  side * scale,
                  decodeSize: artworkBesideLyrics ? width * scale : null,
                ),
              );
            },
          ),
        );

        Widget visual() => _PlayerPanels(
          mediaId: mediaItem.id,
          lyrics: showLyrics,
          child: showLyrics
              ? KeyedSubtree(
                  key: const ValueKey('material-player-lyrics'),
                  child: lyrics,
                )
              : _belowBar(cover()),
        );

        // Tablet/landscape: artwork pane left, metadata and controls right,
        // instead of one narrow column in a sea of empty space.
        // A phone on its side: the pane's controls shrink to fit and leave
        // the volume to the hardware buttons, as a short portrait phone does.
        final short = isShortWindow(MediaQuery.sizeOf(context));
        final twoPane =
            landscape ||
            (constraints.maxWidth >= 720 && constraints.maxWidth > height);
        if (twoPane) {
          if (artworkBesideLyrics) {
            return Row(
              key: const ValueKey('material-landscape-artwork-lyrics'),
              children: [
                Expanded(child: cover()),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Column(
                      children: [
                        ...landscapeHeader,
                        Expanded(
                          child: _PlayerPanels(
                            mediaId: mediaItem.id,
                            lyrics: showLyrics,
                            child: showLyrics
                                ? KeyedSubtree(
                                    key: const ValueKey('landscape-lyrics'),
                                    child: lyrics,
                                  )
                                : short
                                ? PlayerFittedPane(
                                    key: const ValueKey('landscape-controls'),
                                    children: _metadataAndControls(
                                      context,
                                      compact: true,
                                      showMetadata: false,
                                      showVolume: false,
                                    ),
                                  )
                                : LayoutBuilder(
                                    key: const ValueKey('landscape-controls'),
                                    builder: (context, area) =>
                                        SingleChildScrollView(
                                          child: ConstrainedBox(
                                            constraints: BoxConstraints(
                                              minHeight: area.maxHeight,
                                            ),
                                            child: Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: _metadataAndControls(
                                                context,
                                                compact: true,
                                                showMetadata: false,
                                              ),
                                            ),
                                          ),
                                        ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: visual()),
              if (short)
                Expanded(
                  child: _belowBar(
                    PlayerFittedPane(
                      children: _metadataAndControls(
                        context,
                        compact: true,
                        showVolume: false,
                      ),
                    ),
                  ),
                )
              else
                Expanded(
                  child: _belowBar(
                    SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: height - 32),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: _metadataAndControls(
                            context,
                            compact: true,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        }

        // A short window, as a flip phone's cover screen, has no room for a
        // cover over the controls: the compact player with a small cover
        // fills it, and the lyrics take all of it.
        if (materialPlayerShort(context) || height < _fullColumnMinHeight) {
          return _PlayerPanels(
            mediaId: mediaItem.id,
            lyrics: showLyrics,
            child: showLyrics
                ? KeyedSubtree(
                    key: const ValueKey('material-player-lyrics'),
                    child: lyrics,
                  )
                // Larger text than the window holds scrolls.
                : _belowBar(
                    SingleChildScrollView(
                      key: const ValueKey('material-player-short'),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: height),
                        // Not centred: the bar spreads spare height between
                        // its parts rather than above and below them.
                        child: PlayerQueueSwipeRegion(
                          onOpenQueue: onOpenQueue,
                          child: PlayerCompactBar(
                            mediaItem: mediaItem,
                            seekPreview: seekPreview,
                            colorScheme: colorScheme,
                            leading: SizedBox.square(
                              dimension: 48,
                              child: artworkAt(48),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
          );
        }

        // Volume slider removed in Pixel Player; keep vertical spacing tight.
        const showVolume = false;
        const titleGap = 8.0;
        final titleTop = fullScreenArtwork ? this.titleTop : null;
        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Column(
            children: [
              Expanded(
                child: titleTop == null
                    ? visual()
                    : PlayerTitleTopFinder(
                        titleTop: titleTop,
                        above: above,
                        gap: titleGap,
                        child: visual(),
                      ),
              ),
              PlayerLyricsControlsCollapse(
                hidden: immersive && showLyrics,
                child: Padding(
                  padding: EdgeInsets.only(
                    top: showLyrics ? 4 : titleGap,
                    bottom: showLyrics ? 6 : 0,
                  ),
                  child: PlayerQueueSwipeRegion(
                    onOpenQueue: onOpenQueue,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Smoothly collapse/expand metadata when switching
                        // Player <-> Lyrics so the EXACT SAME seekbar, quality
                        // pill, and Play/Prev/Next controls glide fluidly!
                        AnimatedSize(
                          duration: const Duration(milliseconds: 340),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.bottomCenter,
                          child: showLyrics
                              ? const SizedBox(width: double.infinity, height: 0)
                              : Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: _metadataAndControls(
                                    context,
                                    showVolume: false,
                                    showMetadata: true,
                                    showControls: false,
                                  ),
                                ),
                        ),
                        ..._metadataAndControls(
                          context,
                          showVolume: showVolume,
                          showMetadata: false,
                          showControls: true,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Unfolds as the full controls fold, in the same motion. Its
              // timeline rests while folded, and touches on it keep it
              // compact instead of restoring the full player.
              if (compactPlayer)
                PlayerLyricsControlsCollapse(
                  hidden: !(immersive && showLyrics),
                  child: TickerMode(
                    enabled: immersive && showLyrics,
                    child: Listener(
                      onPointerDown: (_) => onCompactPlayerTouch?.call(),
                      child: PlayerQueueSwipeRegion(
                        onOpenQueue: onOpenQueue,
                        child: compactBar,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  /// [child] changing size on [motion]. Reduced motion takes no time, which
  /// `AnimatedSize` cannot lay out, so the child then resizes by itself.
  /// A phone's title, drawn at [fontSize], travels in from the mini player.
  static Widget _resized(
    AppMotionSpec motion,
    Widget child, {
    required double fontSize,
  }) => PlayerMorphPart(
    role: PlayerMorphRole.title,
    fontSize: fontSize,
    child: RepaintBoundary(
      child: motion.duration == Duration.zero
          ? child
          : AnimatedSize(
              duration: motion.duration,
              curve: motion.curve,
              alignment: AlignmentDirectional.topStart,
              child: child,
            ),
    ),
  );

  /// Title/artist, seek slider, transport buttons and volume, shared by the
  /// portrait column and the landscape right pane.
  List<Widget> _metadataAndControls(
    BuildContext context, {
    bool compact = false,
    bool showVolume = true,
    bool showMetadata = true,
    bool showControls = true,
  }) {
    final titleResize = AppMotion.spatialSlow(
      context,
      AppMotionSpec(
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        Curves.easeInOutCubic,
      ),
    );
    final kind = mediaKindOf(mediaItem);
    final phone = materialPhonePlayer(context);
    // A phone's artist line uses Google Sans Flex with the song's themed palette.
    final subtitleStyle =
        (phone
                ? Theme.of(context).textTheme.bodyLarge
                : Theme.of(context).textTheme.titleMedium)
            ?.copyWith(
              fontFamily: 'Google Sans Flex',
              fontWeight: FontWeight.w500,
              color: Color.lerp(
                colorScheme.onSurfaceVariant,
                colorScheme.primary,
                0.55,
              ),
            );
    final titleSize = MediaQuery.textScalerOf(context).scale(
      (compact
                  ? Theme.of(context).textTheme.titleLarge
                  : Theme.of(context).textTheme.headlineSmall)
              ?.fontSize ??
          24,
    );
    final subtitleSize = MediaQuery.textScalerOf(
      context,
    ).scale(subtitleStyle?.fontSize ?? 16);
    // A phone names the source in its Audio info sheet instead.
    final sourceLabel = showSourceLabel && !phone
        ? PlaybackSourceLabel(
            item: mediaItem,
            color: colorScheme.onSurfaceVariant,
          )
        : null;
    return [
      if (showMetadata) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Keep the lyrics button anchored outside QueuedTrackCrossfade so
              // only the song title & artist animate on track change.
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: _resized(
                      titleResize,
                      QueuedTrackCrossfade(
                        trackKey: mediaItem.id,
                        alignment: AlignmentDirectional.topStart,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            UpNextPart(
                              role: UpNextPartRole.title,
                              fontSize: titleSize,
                              child: _PlayerMarqueeTitle(
                                text: mediaItem.title,
                                style:
                                    (compact
                                            ? Theme.of(
                                                context,
                                              ).textTheme.titleLarge
                                            : Theme.of(
                                                context,
                                              ).textTheme.headlineSmall)
                                        ?.copyWith(
                                          fontFamily: 'Google Sans Flex',
                                          fontWeight: FontWeight.bold,
                                          color: Color.lerp(
                                            colorScheme.onSurface,
                                            colorScheme.primary,
                                            0.32,
                                          ),
                                          height: 1.15,
                                        ),
                              ),
                            ),
                            SizedBox(height: compact ? 2 : 2),
                            ?sourceLabel,
                            UpNextPart(
                              role: UpNextPartRole.artist,
                              fontSize: subtitleSize,
                              child: !kind.isSong
                                  ? PlayerKindSubtitle(
                                      item: mediaItem,
                                      style: subtitleStyle,
                                      maxLines: kind.isLive ? 2 : 1,
                                    )
                                  : Consumer(
                                      builder: (context, ref, _) {
                                        final track = ref
                                            .watch(
                                              playerCollectionTrackProvider(
                                                mediaItem,
                                              ),
                                            )
                                            .value;
                                        // No extensionId: a downloaded track's
                                        // source is its download service, not
                                        // a metadata catalog.
                                        return ClickableArtistName(
                                          artistName: mediaItem.artist ?? '',
                                          artistId: track?.artistId,
                                          style: subtitleStyle,
                                          textAlign: TextAlign.start,
                                        );
                                      },
                                    ),
                            ),
                          ],
                        ),
                      ),
                      fontSize: titleSize,
                    ),
                  ),
                  if (kind.isSong && !compact && onOpenLyrics != null) ...[
                    const SizedBox(width: 12),
                    _band(
                      Material(
                        color: showLyrics
                            ? colorScheme.primary
                            : Color.alphaBlend(
                                colorScheme.primary.withValues(alpha: 0.22),
                                colorScheme.surfaceContainerHigh,
                              ),
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: onOpenLyrics,
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Icon(
                              showLyrics
                                  ? Icons.lyrics
                                  : Icons.lyrics_outlined,
                              size: 22,
                              color: showLyrics
                                  ? colorScheme.onPrimary
                                  : Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (kind.isSpoken)
                _band(
                  PlayerSpokenDetails(
                    kind: kind,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              // Outside the crossfade: the line keeps its row from one
              // song to the next, so a skip moves nothing around it.
              if (kind.isSong && !showLyrics && !compact)
                _band(
                  PlayerLyricPreview(
                    metadata: metadata,
                    seekPreview: seekPreview,
                    colorScheme: colorScheme,
                    onTap: onOpenLyrics,
                  ),
                ),
            ],
          ),
        ),
        SizedBox(height: compact ? 8 : 14),
      ],
      // They rise with a phone's surface as it opens.
      if (showControls)
        ...[
          // Unkeyed: a skip keeps the pressed button, and the line glides
          // back from where it was.
          PlayerPlaybackControls(
            mediaId: mediaItem.id,
            duration: mediaItem.duration ?? Duration.zero,
            seekPreview: seekPreview,
            colorScheme: colorScheme,
            metadata: metadata,
            compact: compact,
            // The footer's toolbar holds shuffle and repeat.
            showPlaybackModes: false,
            phoneLayout: phone && !compact,
            kind: kind,
          ),
          if (compact)
            // A phone on its side: the wide transport ends right over the
            // footer's buttons.
            const SizedBox(height: 12)
          else
            const SizedBox(height: 8),
        ].map(_band),
    ];
  }

  /// A part of the controls, which rise with a phone's surface. Its picture
  /// only moves, so the buttons are not painted again on every frame.
  static Widget _band(Widget child) => PlayerMorphPart(
    role: PlayerMorphRole.band,
    child: RepaintBoundary(child: child),
  );
}

/// The player has just two panels. Reversing their fade can keep the same
/// lyric scroll position and artwork, even through several quick taps.
class _PlayerPanels extends StatefulWidget {
  const _PlayerPanels({
    required this.mediaId,
    required this.lyrics,
    required this.child,
  });

  final String mediaId;
  final bool lyrics;
  final Widget child;

  @override
  State<_PlayerPanels> createState() => _PlayerPanelsState();
}

class _PlayerPanelsState extends State<_PlayerPanels>
    with SingleTickerProviderStateMixin {
  late final _lyrics = AnimationController(
    vsync: this,
    value: widget.lyrics ? 1 : 0,
  )..addStatusListener(_settled);
  late final _other = ReverseAnimation(_lyrics);
  Widget? _leaving;
  bool _lyricsOnTop = false;

  bool get _moves =>
      MaterialMotionScope.allows(context, MaterialMotionTier.mid) &&
      TickerMode.valuesOf(context).enabled;

  void _settled(AnimationStatus status) {
    if (_leaving != null && !status.isAnimating) {
      setState(() => _leaving = null);
    }
  }

  void _finish() {
    _leaving = null;
    _lyrics.value = widget.lyrics ? 1 : 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_leaving != null && !_moves) _finish();
  }

  @override
  void didUpdateWidget(_PlayerPanels oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaId != widget.mediaId) {
      if (_leaving != null || oldWidget.lyrics != widget.lyrics) _finish();
      return;
    }
    if (oldWidget.lyrics == widget.lyrics) return;
    if (!_moves) return _finish();
    // Keep the paint order through a reversal.
    if (_leaving == null) _lyricsOnTop = widget.lyrics;
    _leaving = oldWidget.child;
    _lyrics.duration = const Duration(milliseconds: 220);
    if (widget.lyrics) {
      _lyrics.animateTo(1, curve: Curves.easeOutCubic);
    } else {
      _lyrics.animateBack(0, curve: Curves.easeOutCubic);
    }
  }

  @override
  void dispose() {
    _lyrics.dispose();
    super.dispose();
  }

  // Both sides are still visible. Muting the outgoing side before it has
  // faded would replace a live cover with its poster and hide lyric dots.
  // Only the incoming side can receive input or fly back to the player bar.
  Widget _panel(bool lyrics, Widget child) {
    final active = widget.lyrics == lyrics;
    return RepaintBoundary(
      child: FadeTransition(
        key: ValueKey(lyrics),
        opacity: lyrics ? _lyrics : _other,
        child: HeroMode(
          enabled: active,
          child: ExcludeFocus(
            excluding: !active,
            child: ExcludeSemantics(
              excluding: !active,
              child: IgnorePointer(ignoring: !active, child: child),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = _panel(widget.lyrics, widget.child);
    final old = _leaving;
    final leaving = old == null ? null : _panel(!widget.lyrics, old);
    return Stack(
      alignment: Alignment.center,
      children: leaving == null
          ? [current]
          : _lyricsOnTop == widget.lyrics
          ? [leaving, current]
          : [current, leaving],
    );
  }
}

/// Horizontal swipe on the player artwork to skip to next/previous track,
/// Pixel Player carousel style (shows adjacent covers sliding 1:1 with finger,
/// no blur on swipe).
class _ArtworkSwipeCarousel extends StatefulWidget {
  const _ArtworkSwipeCarousel({
    required this.mediaId,
    required this.side,
    required this.onNext,
    required this.onPrevious,
    required this.child,
    this.prevCover,
    this.nextCover,
  });

  final String mediaId;
  final double side;
  final Widget? prevCover;
  final Widget? nextCover;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final Widget child;

  @override
  State<_ArtworkSwipeCarousel> createState() => _ArtworkSwipeCarouselState();
}

class _ArtworkSwipeCarouselState extends State<_ArtworkSwipeCarousel>
    with SingleTickerProviderStateMixin {
  static const _gap = 14.0;
  static const _edgeMargin = 64.0;
  late final _controller = AnimationController.unbounded(vsync: this);
  double _drag = 0;
  bool _tracking = false;

  double get _step => math.max(120.0, widget.side + _gap);

  @override
  void didUpdateWidget(_ArtworkSwipeCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaId != widget.mediaId) {
      _drag = 0;
      _tracking = false;
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDragStart(DragStartDetails details) {
    final width = MediaQuery.sizeOf(context).width;
    final x = details.globalPosition.dx;
    if (x < _edgeMargin || x > width - _edgeMargin) {
      _tracking = false;
      return;
    }
    _tracking = true;
    _drag = 0;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_tracking) return;
    final delta = details.primaryDelta ?? 0;
    final nextDrag = _drag + delta;
    final hasLeft = widget.prevCover != null;
    final hasRight = widget.nextCover != null;
    // Resist pulling past edges when there is no neighbor.
    if (nextDrag > 0 && !hasLeft) {
      _drag += delta * 0.28;
    } else if (nextDrag < 0 && !hasRight) {
      _drag += delta * 0.28;
    } else {
      _drag = nextDrag;
    }
    _controller.value = _drag.clamp(-_step, _step);
  }

  void _onDragEnd(DragEndDetails details) {
    if (!_tracking) return;
    _tracking = false;
    final velocity = details.primaryVelocity ?? 0;
    final offset = _controller.value;
    final threshold = widget.side * 0.22;
    if ((offset < -threshold || velocity < -420) && widget.nextCover != null) {
      _drag = 0;
      _controller
          .animateTo(
            -_step,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
            if (!mounted) return;
            widget.onNext();
          });
      return;
    }
    if ((offset > threshold || velocity > 420) && widget.prevCover != null) {
      _drag = 0;
      _controller
          .animateTo(
            _step,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
            if (!mounted) return;
            widget.onPrevious();
          });
      return;
    }
    _drag = 0;
    _controller.animateTo(
      0,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  void _onDragCancel() {
    if (!_tracking) return;
    _tracking = false;
    _drag = 0;
    _controller.animateTo(
      0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onHorizontalDragStart: _onDragStart,
    onHorizontalDragUpdate: _onDragUpdate,
    onHorizontalDragEnd: _onDragEnd,
    onHorizontalDragCancel: _onDragCancel,
    child: AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final dx = _controller.value;
        if (dx.abs() < 0.5) return child!;
        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            if (dx > 0 && widget.prevCover != null)
              Transform.translate(
                offset: Offset(dx - _step, 0),
                child: widget.prevCover!,
              ),
            if (dx < 0 && widget.nextCover != null)
              Transform.translate(
                offset: Offset(dx + _step, 0),
                child: widget.nextCover!,
              ),
            Transform.translate(
              offset: Offset(dx, 0),
              child: child,
            ),
          ],
        );
      },
    ),
  );
}

/// Single-line song title that fades smoothly to opacity 0 on its right edge
/// before the lyrics button and scrolls slowly when overflowing.
class _PlayerMarqueeTitle extends StatefulWidget {
  const _PlayerMarqueeTitle({required this.text, required this.style});

  final String text;
  final TextStyle? style;

  @override
  State<_PlayerMarqueeTitle> createState() => _PlayerMarqueeTitleState();
}

class _PlayerMarqueeTitleState extends State<_PlayerMarqueeTitle> {
  final _scrollController = ScrollController();
  bool _overflows = false;
  int _cycle = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _schedule());
  }

  @override
  void didUpdateWidget(_PlayerMarqueeTitle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _cycle++;
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
      WidgetsBinding.instance.addPostFrameCallback((_) => _schedule());
    }
  }

  @override
  void dispose() {
    _cycle++;
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _schedule() async {
    final token = ++_cycle;
    while (mounted && token == _cycle) {
      if (!_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      final overflows = maxExtent > 2.0;
      if (overflows != _overflows && mounted) {
        setState(() => _overflows = overflows);
      }
      if (!overflows) return;
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      if (!mounted || token != _cycle || !_scrollController.hasClients) return;
      // Slow, gentle scroll (~26 px/sec).
      final ms = ((maxExtent / 26.0) * 1000).round().clamp(1600, 14000);
      await _scrollController.animateTo(
        maxExtent,
        duration: Duration(milliseconds: ms),
        curve: Curves.linear,
      );
      if (!mounted || token != _cycle || !_scrollController.hasClients) return;
      await Future<void>.delayed(const Duration(milliseconds: 1600));
      if (!mounted || token != _cycle || !_scrollController.hasClients) return;
      await _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 650),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Text(
      widget.text,
      style: widget.style,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.visible,
    );
    return ShaderMask(
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: _overflows
            ? const [Colors.white, Colors.white, Colors.transparent]
            : const [Colors.white, Colors.white, Colors.white],
        stops: const [0.0, 0.84, 1.0],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: SingleChildScrollView(
        controller: _scrollController,
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        child: Padding(
          padding: const EdgeInsets.only(right: 18),
          child: text,
        ),
      ),
    );
  }
}
