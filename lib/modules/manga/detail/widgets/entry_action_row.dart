import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

/// Entry actions as one horizontal row of chips.
///
/// The labels are long in Italian, so a wrapping row left the last action
/// alone on a second line. The chapter filters under this row already scroll
/// sideways; these actions do the same and stay on one line.
class EntryActionRow extends StatelessWidget {
  const EntryActionRow({
    super.key,
    required this.unwatchedOnly,
    required this.paused,
    required this.newestFirst,
    required this.onUnwatchedOnly,
    required this.onPaused,
    required this.onNewestFirst,
    required this.onRandom,
  });

  final bool unwatchedOnly;
  final bool paused;
  final bool newestFirst;
  final VoidCallback onUnwatchedOnly;
  final VoidCallback onPaused;
  final VoidCallback onNewestFirst;
  final VoidCallback onRandom;

  @override
  Widget build(BuildContext context) {
    final actions = <(String, bool, VoidCallback)>[
      (
        unwatchedOnly ? 'Tutti' : 'Solo non visti',
        unwatchedOnly,
        onUnwatchedOnly,
      ),
      (paused ? 'Riprendi' : 'Pausa', paused, onPaused),
      (newestFirst ? 'Più recenti' : 'Più vecchi', !newestFirst, onNewestFirst),
      ('Casuale', false, onRandom),
    ];
    return SizedBox(
      height: context.shiori.density.minTarget,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (label, selected, onPressed) in actions)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: ShioriSpace.s8),
                child: FilterChip(
                  selected: selected,
                  showCheckmark: false,
                  label: Text(label),
                  onSelected: (_) => onPressed(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
