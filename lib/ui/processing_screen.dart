part of 'app.dart';

class _ProcessingScreen extends StatelessWidget {
  const _ProcessingScreen({
    required this.onBack,
    required this.visual,
    required this.title,
    required this.message,
    this.actions = const [],
  });

  final VoidCallback onBack;
  final Widget visual;
  final String title, message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: CircleControl(
                icon: Icons.arrow_back_rounded,
                label: 'Back',
                onTap: onBack,
              ),
            ),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 28, 24, 40),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 340),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ExcludeSemantics(child: visual),
                              const SizedBox(height: 24),
                              Semantics(
                                liveRegion: true,
                                child: Column(
                                  children: [
                                    Text(
                                      title,
                                      textAlign: TextAlign.center,
                                      style: textTheme.headlineMedium,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      message,
                                      textAlign: TextAlign.center,
                                      style: textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              if (actions.isNotEmpty) ...[
                                const SizedBox(height: 24),
                                ...actions,
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<Evaluation?> _showComparisonProgress(
  BuildContext context,
  Listing listing,
  Future<Evaluation> request,
) async {
  final navigator = Navigator.of(context);
  final route = PageRouteBuilder<bool>(
    transitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180),
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (context, _, _) => _ProcessingScreen(
      onBack: () => _dismissRoute(context),
      visual: const _ComparisonBars(),
      title: 'Comparing prices…',
      message: '${listing.value('Model')} · ${listing.value('Storage')}',
    ),
    transitionsBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );
  final completed = navigator.push(route);

  void finish() {
    if (route.isActive) navigator.removeRoute(route, true);
  }

  var resultReady = false;
  final minimumDisplay = Timer(const Duration(milliseconds: 1200), () {
    if (resultReady) finish();
  });

  // A late result after Back must never change the listing or the next route.
  request.then<void>((_) {
    resultReady = true;
    if (!minimumDisplay.isActive) finish();
  }, onError: (Object _, StackTrace _) => finish());
  final finished = await completed;
  minimumDisplay.cancel();
  if (finished != true) return null;
  return request;
}

class _ComparisonBars extends StatefulWidget {
  const _ComparisonBars();

  @override
  State<_ComparisonBars> createState() => _ComparisonBarsState();
}

class _ComparisonBarsState extends State<_ComparisonBars>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1450),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.stop();
    } else if (!_motion.isAnimating) {
      _motion.repeat();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    const colors = [Color(0xFF5B91B8), Color(0xFF346F98), Color(0xFF234D70)];
    return Container(
      width: 104,
      height: 104,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _rangeSurface,
        borderRadius: BorderRadius.circular(24),
      ),
      child: SizedBox(
        height: 52,
        child: AnimatedBuilder(
          animation: _motion,
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 6,
            children: [
              for (final (index, color) in colors.indexed)
                Container(
                  key: ValueKey('comparison-bar-$index'),
                  width: 12,
                  height:
                      23 +
                      9 * index +
                      (reduceMotion
                          ? 0
                          : 6 *
                                math.sin(
                                  (_motion.value - index / 4) * 2 * math.pi,
                                )),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
