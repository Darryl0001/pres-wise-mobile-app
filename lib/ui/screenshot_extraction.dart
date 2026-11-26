part of 'app.dart';

class _ScreenshotSelectionScreen extends StatelessWidget {
  const _ScreenshotSelectionScreen({
    required this.listing,
    required this.onBack,
    required this.onAdd,
    required this.onRemove,
    required this.onRead,
  });

  final Listing listing;
  final VoidCallback onBack;
  final VoidCallback? onAdd, onRead;
  final ValueChanged<int>? onRemove;

  @override
  Widget build(BuildContext context) {
    final count = listing.screenshots.length;
    return PageFrame(
      title: 'Review screenshots',
      subtitle: 'Choose up to three screenshots of the same listing.',
      onBack: onBack,
      bottom: FilledButton(
        onPressed: count == 0 ? null : onRead,
        child: Text(count == 1 ? 'Read screenshot' : 'Read screenshots'),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var index = 0; index < count; index++)
                SizedBox(
                  width: 88,
                  height: 122,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Semantics(
                        label: 'Screenshot ${index + 1}',
                        child: Screenshot(
                          listing: listing,
                          index: index,
                          cornerRadius: 12,
                        ),
                      ),
                      PositionedDirectional(
                        top: 3,
                        end: 3,
                        child: IconButton.filled(
                          tooltip: 'Remove screenshot ${index + 1}',
                          onPressed: onRemove == null
                              ? null
                              : () => onRemove!(index),
                          icon: const Icon(Icons.close, size: 18),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (count < maxListingScreenshots)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('Add screenshots'),
              ),
            ),
        ],
      ),
    );
  }
}

class _ScreenshotExtractionScreen extends StatelessWidget {
  const _ScreenshotExtractionScreen({
    required this.listing,
    required this.error,
    required this.onBack,
    required this.onManual,
    required this.onRetry,
    required this.onChooseAnother,
  });

  final Listing listing;
  final AssistantRequestFailed? error;
  final VoidCallback onBack;
  final VoidCallback? onManual, onRetry, onChooseAnother;

  @override
  Widget build(BuildContext context) {
    final failure = error;
    final multiple = listing.screenshots.length > 1;
    final chooseLabel = multiple
        ? 'Edit screenshots'
        : 'Choose another screenshot';
    return _ProcessingScreen(
      onBack: onBack,
      title: failure == null
          ? (multiple ? 'Reading screenshots…' : 'Reading screenshot…')
          : 'Continue with listing details',
      message: failure == null
          ? 'You can review and edit the details before comparing prices.'
          : 'Keep your screenshot as a reference while you fill in the details.',
      visual: SizedBox(
        width: 116,
        height: 152,
        child: failure == null
            ? _ScanningScreenshot(listing: listing)
            : Screenshot(listing: listing),
      ),
      actions: [
        if (failure case final recovery?) ...[
          FilledButton(
            onPressed: onManual,
            child: const Text(
              'Enter details manually',
              textAlign: TextAlign.center,
            ),
          ),
          if (recovery.canRetry)
            TextButton(
              onPressed: onRetry,
              child: const Text('Read again', textAlign: TextAlign.center),
            ),
          TextButton(
            onPressed: onChooseAnother,
            child: Text(chooseLabel, textAlign: TextAlign.center),
          ),
        ] else
          TextButton(
            onPressed: onManual,
            child: const Text(
              'Enter details manually',
              textAlign: TextAlign.center,
            ),
          ),
      ],
    );
  }
}

class _ScanningScreenshot extends StatefulWidget {
  const _ScanningScreenshot({required this.listing});

  final Listing listing;

  @override
  State<_ScanningScreenshot> createState() => _ScanningScreenshotState();
}

class _ScanningScreenshotState extends State<_ScanningScreenshot>
    with SingleTickerProviderStateMixin {
  late final _scan = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1550),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _scan.stop();
    } else if (!_scan.isAnimating) {
      _scan.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _scan.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Screenshot(listing: widget.listing),
      if (!MediaQuery.disableAnimationsOf(context))
        Positioned.fill(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: ColoredBox(
              color: Colors.black26,
              child: AnimatedBuilder(
                animation: _scan,
                child: const SizedBox(
                  key: ValueKey('screenshot-scan-line'),
                  height: 3,
                  width: double.infinity,
                  child: ColoredBox(color: Color(0xFF9BDBFF)),
                ),
                builder: (context, line) => Align(
                  alignment: Alignment(
                    0,
                    -.88 + 1.76 * Curves.easeInOut.transform(_scan.value),
                  ),
                  child: line,
                ),
              ),
            ),
          ),
        ),
    ],
  );
}
