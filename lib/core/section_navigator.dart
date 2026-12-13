import 'package:material_ui/material_ui.dart';

/// Keeps visited route trees mounted while only the active section can tick,
/// paint, receive focus, or subscribe to Riverpod widget updates.
class SectionNavigator extends StatelessWidget {
  const SectionNavigator({
    super.key,
    required this.currentIndex,
    required this.children,
  });

  final int currentIndex;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      for (var index = 0; index < children.length; index++)
        Offstage(
          offstage: index != currentIndex,
          child: TickerMode(
            enabled: index == currentIndex,
            child: ExcludeFocus(
              excluding: index != currentIndex,
              child: _SectionEntry(
                active: index == currentIndex,
                child: RepaintBoundary(child: children[index]),
              ),
            ),
          ),
        ),
    ],
  );
}

class _SectionEntry extends StatefulWidget {
  const _SectionEntry({required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  State<_SectionEntry> createState() => _SectionEntryState();
}

class _SectionEntryState extends State<_SectionEntry>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 180),
  );
  late final _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  late final _opacity = Tween<double>(begin: .94, end: 1).animate(_curve);
  late final _position = Tween<Offset>(
    begin: const Offset(0, .008),
    end: Offset.zero,
  ).animate(_curve);

  @override
  void didUpdateWidget(covariant _SectionEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active &&
        !oldWidget.active &&
        !MediaQuery.disableAnimationsOf(context)) {
      _controller.forward(from: 0);
    } else if (!widget.active) {
      _controller.value = 1;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _controller.value = 1;
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _opacity,
    child: SlideTransition(position: _position, child: widget.child),
  );
}
