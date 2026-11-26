part of 'app.dart';

class _HomeActions extends StatelessWidget {
  const _HomeActions({required this.onUpload, required this.onManual});

  final VoidCallback? onUpload;
  final VoidCallback? onManual;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, viewport) => SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        16,
        (viewport.maxHeight * .1).clamp(20.0, 64.0),
        16,
        24,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Semantics(
                  header: true,
                  child: Text(
                    'Got a second hand\niPhone to check?',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      height: 1.14,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 28),
              _UploadScreenshotCard(onPressed: onUpload),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: onManual,
                style: OutlinedButton.styleFrom(
                  foregroundColor: ink,
                  side: const BorderSide(color: line),
                  minimumSize: const Size(double.infinity, 58),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  textStyle: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: const Row(
                  spacing: 12,
                  children: [
                    Icon(Icons.edit_square, size: 22),
                    Expanded(child: Text('Enter details manually')),
                    Icon(Icons.arrow_outward, size: 18),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _UploadScreenshotCard extends StatelessWidget {
  const _UploadScreenshotCard({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      backgroundColor: const Color(0xFFBAE3F9),
      foregroundColor: ink,
      padding: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    child: LayoutBuilder(
      builder: (context, bounds) {
        final width = bounds.maxWidth;
        final titleSize = width < 330 ? 22.0 : 24.0;
        final scaledTitleSize = MediaQuery.textScalerOf(context)
            .scale(titleSize);
        final artworkWidth = (width - scaledTitleSize * 6 - 20).clamp(
          0.0,
          width * .48,
        );
        final showArtwork = artworkWidth >= 66;
        return Stack(
          children: [
            SizedBox(
              width: width,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (width * .53).clamp(152.0, 200.0),
                ),
                child: Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    20,
                    20,
                    showArtwork ? artworkWidth : 44,
                    20,
                  ),
                  child: Align(
                    alignment: const AlignmentDirectional(-1, -.4),
                    heightFactor: 1,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [
                        const Icon(Icons.ios_share_rounded, size: 30),
                        Text(
                          'Upload screenshots',
                          style: TextStyle(
                            fontSize: titleSize,
                            height: 1.12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (showArtwork)
              PositionedDirectional(
                end: 4,
                bottom: 2,
                width: artworkWidth,
                height: artworkWidth,
                child: Image.asset(
                  'assets/preswise_upload_mascot.png',
                  key: const ValueKey('home-upload-mascot'),
                  excludeFromSemantics: true,
                  fit: BoxFit.contain,
                  cacheWidth:
                      (artworkWidth *
                              MediaQuery.devicePixelRatioOf(context)
                                  .clamp(2.0, 3.0))
                          .ceil(),
                ),
              ),
            const PositionedDirectional(
              end: 15,
              top: 14,
              child: Icon(Icons.arrow_outward, size: 20),
            ),
          ],
        );
      },
    ),
  );
}
