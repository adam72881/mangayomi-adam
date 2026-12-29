import 'package:material_ui/material_ui.dart';

/// Blocks the system back gesture while the player is locked, and reveals
/// the controls instead of leaving the screen.
class PlayerLockScope extends StatelessWidget {
  const PlayerLockScope({
    super.key,
    required this.locked,
    required this.onBlockedPop,
    required this.child,
  });

  final ValueNotifier<bool> locked;
  final VoidCallback onBlockedPop;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: locked,
      builder: (context, isLocked, _) {
        return PopScope(
          canPop: !isLocked,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) onBlockedPop();
          },
          child: child,
        );
      },
    );
  }
}
