import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/track_card.dart';

/// In Pixel Player, tapping a song row always plays it; details live in the
/// 3-dots menu.
final librarySongTapPlaysProvider = Provider<bool>((ref) => true);

/// The tap of a song row that has both a details page and a play button:
/// [play], which should do what the play button does, when
/// [librarySongTapPlaysProvider] is on, else [openDetails]. The setting is
/// read at the tap, so rows built before a change follow it.
///
/// Rows without a play action keep their own tap, and selection mode stays
/// with the caller.
VoidCallback songRowTap(
  WidgetRef ref, {
  required VoidCallback openDetails,
  required VoidCallback play,
}) =>
    () => ref.read(librarySongTapPlaysProvider) ? play() : openDetails();

/// How a [SongRowButton] lays out its details button.
enum SongRowButtonSize {
  /// A row button with the full touch target.
  list,

  /// The 32dp pointer target of desktop table rows.
  dense,

  /// The small circle over a grid cell's cover ([TrackGridPlayButton]).
  grid,
}

/// The trailing button of a song row that has both a details page and a play
/// button: [playButton], or a details button running [onOpenDetails] while a
/// tap on the row plays (see [songRowTap]).
class SongRowButton extends ConsumerWidget {
  const SongRowButton({
    super.key,
    required this.playButton,
    required this.onOpenDetails,
    this.size = SongRowButtonSize.list,
  });

  final Widget playButton;
  final VoidCallback onOpenDetails;
  final SongRowButtonSize size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(librarySongTapPlaysProvider)) return playButton;
    final tooltip = context.l10n.desktopMenuShowDetails;
    // Pixel Player style: 3-dots button opens song info/details directly,
    // replacing the old play button while tapping the row plays the song.
    const glyph = Icons.more_vert;
    if (size == SongRowButtonSize.grid) {
      return TrackGridPlayButton(
        tooltip: tooltip,
        onPressed: onOpenDetails,
        icon: glyph,
        compact: true,
      );
    }
    final colorScheme = Theme.of(context).colorScheme;
    final dense = size == SongRowButtonSize.dense;
    return AppIconButton(
      tooltip: tooltip,
      onPressed: onOpenDetails,
      icon: AppIcon(
        glyph,
        size: dense ? 18 : 20,
        color: colorScheme.onSurfaceVariant,
      ),
      style: IconButton.styleFrom(
        backgroundColor: dense
            ? null
            : colorScheme.surfaceContainerHighest.withValues(alpha: 0.65),
        minimumSize: Size.square(dense ? 32 : 38),
        padding: EdgeInsets.zero,
        tapTargetSize: dense ? MaterialTapTargetSize.shrinkWrap : null,
        animationDuration: Duration.zero,
      ),
    );
  }
}
