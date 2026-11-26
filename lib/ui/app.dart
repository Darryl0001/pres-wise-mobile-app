import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../data/assistant_api.dart';
import '../data/evaluation_api.dart';
import '../domain/evaluation.dart';
import '../domain/check_history.dart';

part 'compared_listings.dart';
part 'chat_reply.dart';
part 'evaluation_summary.dart';
part 'home_actions.dart';
part 'processing_screen.dart';
part 'review_details.dart';
part 'screenshot_extraction.dart';

const ink = Color(0xFF171919);
const muted = Color(0xFF555C5B);
const canvas = Color.fromARGB(255, 255, 255, 237);
const line = Color(0xFFDDE1E0);
const lime = Color(0xFFC8F35A);
const _referenceBasis = 'From listings with no reported defects.';

// A widget can still receive a second action while its route animates out.
bool _canDismissRoute(BuildContext context) =>
    context.mounted &&
    ModalRoute.of(context)?.isCurrent == true &&
    Navigator.canPop(context);

void _dismissRoute<T extends Object?>(BuildContext context, [T? result]) {
  if (_canDismissRoute(context)) Navigator.pop<T>(context, result);
}

class PriceCheckApp extends StatefulWidget {
  const PriceCheckApp({super.key, this.evaluate, this.assistant});

  final EvaluationLoader? evaluate;
  final AssistantApi? assistant;
  @override
  State<PriceCheckApp> createState() => _PriceCheckAppState();
}

class _PriceCheckAppState extends State<PriceCheckApp> {
  final history = CheckHistory();
  final appliedChanges = ValueNotifier<String?>(null);
  Timer? appliedChangesTimer;
  late final evaluate =
      widget.evaluate ??
      (EvaluationApi.configuredUrl.isEmpty
          ? null
          : const EvaluationApi(EvaluationApi.configuredUrl).evaluate);
  late final assistant =
      widget.assistant ??
      (EvaluationApi.configuredUrl.isEmpty
          ? null
          : AssistantApi(EvaluationApi.configuredUrl));
  Session? activeSession;
  void openEvaluation(Session session) {
    clearAppliedChanges();
    history.complete(session);
    setState(() => activeSession = session);
  }

  void showAppliedChanges(String? message) {
    if (message == null) return;
    appliedChangesTimer?.cancel();
    appliedChanges.value = message;
    appliedChangesTimer = Timer(
      const Duration(seconds: 3),
      clearAppliedChanges,
    );
  }

  void clearAppliedChanges() {
    appliedChangesTimer?.cancel();
    appliedChanges.value = null;
  }

  @override
  void dispose() {
    appliedChangesTimer?.cancel();
    appliedChanges.dispose();
    history.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Second Look',
    debugShowCheckedModeBanner: false,
    builder: (context, child) => CheckHistoryScope(
      history: history,
      activeSession: activeSession,
      evaluate: evaluate,
      assistant: assistant,
      openEvaluation: openEvaluation,
      showAppliedChanges: showAppliedChanges,
      newCheck: () {
        clearAppliedChanges();
        setState(() => activeSession = null);
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          child!,
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _AppliedChangesToast(message: appliedChanges),
          ),
        ],
      ),
    ),
    theme: ThemeData(
      useMaterial3: true,
      fontFamily: 'Inter',
      scaffoldBackgroundColor: canvas,
      colorScheme: const ColorScheme.light(
        primary: Color(0xFF202322),
        surface: canvas,
        onSurface: ink,
      ),
      dividerColor: line,
      dividerTheme: const DividerThemeData(color: line, thickness: 1),
      textTheme: const TextTheme(
        bodyMedium: TextStyle(fontSize: 16, height: 1.45, color: ink),
        bodySmall: TextStyle(fontSize: 14, height: 1.4, color: muted),
        titleLarge: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          letterSpacing: -.4,
        ),
        headlineMedium: TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w600,
          letterSpacing: -1,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(double.infinity, 54),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(44, 48),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: line),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: canvas,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
      ),
    ),
    home: const StartScreen(),
  );
}

class CheckHistoryScope extends InheritedWidget {
  const CheckHistoryScope({
    super.key,
    required this.history,
    required this.activeSession,
    required this.evaluate,
    required this.assistant,
    required this.openEvaluation,
    required this.showAppliedChanges,
    required this.newCheck,
    required super.child,
  });
  final CheckHistory history;
  final Session? activeSession;
  final EvaluationLoader? evaluate;
  final AssistantApi? assistant;
  final ValueChanged<Session> openEvaluation;
  final ValueChanged<String?> showAppliedChanges;
  final VoidCallback newCheck;
  static CheckHistoryScope workspace(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CheckHistoryScope>()!;
  static CheckHistory of(BuildContext context) => workspace(context).history;
  @override
  bool updateShouldNotify(CheckHistoryScope oldWidget) =>
      oldWidget.history != history || oldWidget.activeSession != activeSession;
}

class _AppliedChangesToast extends StatelessWidget {
  const _AppliedChangesToast({required this.message});

  final ValueNotifier<String?> message;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: SafeArea(
      top: false,
      child: Padding(
        // Place the toast above the evaluation action and the tab bar.
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 148),
        child: ValueListenableBuilder<String?>(
          valueListenable: message,
          builder: (context, value, _) => AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 160),
            child: value == null
                ? const SizedBox.shrink()
                : Semantics(
                    key: ValueKey(value),
                    liveRegion: true,
                    child: Material(
                      key: const ValueKey('applied-changes-toast'),
                      color: ink,
                      borderRadius: BorderRadius.circular(14),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Text(
                            value,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: Colors.white),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
}

class PageFrame extends StatelessWidget {
  const PageFrame({
    super.key,
    required this.title,
    required this.child,
    this.bottom,
    this.back = true,
    this.onBack,
    this.subtitle,
  });
  final String title;
  final String? subtitle;
  final Widget child;
  final Widget? bottom;
  final bool back;
  final VoidCallback? onBack;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Row(
              spacing: 12,
              children: [
                if (back)
                  CircleControl(
                    icon: Icons.arrow_back_rounded,
                    label: 'Back',
                    onTap: onBack ?? () => _dismissRoute(context),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 3,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: Theme.of(context).textTheme.headlineMedium
                              ?.copyWith(
                                fontSize: 24,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    ),
    bottomNavigationBar: bottom == null
        ? null
        : SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: bottom,
            ),
          ),
  );
}

class CircleControl extends StatelessWidget {
  const CircleControl({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconRotation = 0,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final double iconRotation;
  @override
  Widget build(BuildContext context) => IconButton.filledTonal(
    onPressed: onTap,
    tooltip: label,
    style: IconButton.styleFrom(
      backgroundColor: Colors.white,
      minimumSize: const Size(44, 44),
    ),
    icon: Transform.rotate(
      angle: iconRotation,
      child: Icon(icon, color: ink, size: 21),
    ),
  );
}

Widget section(BuildContext context, String title) => Padding(
  padding: const EdgeInsets.only(top: 26, bottom: 12),
  child: Text(title, style: Theme.of(context).textTheme.titleLarge),
);
String displayValue(Listing l, String f) => f == 'Asking price' && l.price > 0
    ? pesos(l.price)
    : f == 'Battery health' && l.battery != null
    ? '${l.battery}%'
    : l.value(f);

class DetailRow extends StatelessWidget {
  const DetailRow({
    super.key,
    required this.label,
    required this.value,
    this.note,
    this.onTap,
    this.actionIcon = Icons.chevron_right,
    this.crossAxisAlignment = CrossAxisAlignment.start,
    this.verticalPadding = 16,
    this.divider = true,
  });
  final String label, value;
  final String? note;
  final VoidCallback? onTap;
  final IconData actionIcon;
  final CrossAxisAlignment crossAxisAlignment;
  final double verticalPadding;
  final bool divider;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      padding: EdgeInsets.symmetric(vertical: verticalPadding),
      decoration: divider
          ? const BoxDecoration(
              border: Border(bottom: BorderSide(color: line)),
            )
          : null,
      child: Row(
        crossAxisAlignment: crossAxisAlignment,
        children: [
          Expanded(
            flex: 5,
            child: Text(
              label,
              style: const TextStyle(color: muted, fontSize: 14),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  value,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: value == 'Unknown' ? muted : ink,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (note != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    note!,
                    textAlign: TextAlign.right,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
          if (onTap != null)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Icon(actionIcon, size: 18, color: muted),
            ),
        ],
      ),
    ),
  );
}

Future<void> showImagePreview(BuildContext context, Listing listing) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _ScreenshotGallery(listing: listing),
    );

class _ScreenshotGallery extends StatefulWidget {
  const _ScreenshotGallery({required this.listing});

  final Listing listing;

  @override
  State<_ScreenshotGallery> createState() => _ScreenshotGalleryState();
}

class _ScreenshotGalleryState extends State<_ScreenshotGallery> {
  int index = 0;

  @override
  Widget build(BuildContext context) {
    final listing = widget.listing;
    final count = listing.screenshots.length;
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .8,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      count > 1 ? 'Listing screenshots' : 'Listing screenshot',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  CircleControl(
                    icon: Icons.close,
                    label: 'Close screenshot',
                    onTap: () => _dismissRoute(context),
                  ),
                ],
              ),
            ),
            Expanded(
              child: InteractiveViewer(
                key: ValueKey(index),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Screenshot(
                    listing: listing,
                    index: index,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
            if (count > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (var position = 0; position < count; position++)
                      ChoiceChip(
                        label: Text('Screenshot ${position + 1}'),
                        selected: index == position,
                        onSelected: (_) => setState(() => index = position),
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

class Screenshot extends StatelessWidget {
  const Screenshot({
    super.key,
    required this.listing,
    this.index = 0,
    this.fit = BoxFit.cover,
    this.cornerRadius = 24,
  });
  final Listing listing;
  final int index;
  final BoxFit fit;
  final double cornerRadius;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(cornerRadius),
    child: listing.screenshots.isNotEmpty
        ? Image.memory(
            listing.screenshots[index],
            fit: fit,
            errorBuilder: (_, error, stack) => const Center(
              child: Text('Image unavailable. Try a different screenshot.'),
            ),
          )
        : Image.asset(
            listing.shorthand
                ? 'assets/sample_shorthand.png'
                : 'assets/sample_listing.png',
            fit: fit,
          ),
  );
}

Future<Listing?> pickListing(
  BuildContext context, {
  Listing? existing,
  bool mockExtraction = true,
  bool append = false,
}) async {
  try {
    final previous = append
        ? existing?.screenshots ?? const <Uint8List>[]
        : const <Uint8List>[];
    final available = maxListingScreenshots - previous.length;
    if (available <= 0) return null;
    final images = await ImagePicker().pickMultiImage(
      limit: available,
      requestFullMetadata: false,
    );
    if (images.isEmpty) return null;
    if (images.length > available) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Choose $available ${available == 1 ? 'screenshot' : 'screenshots'} or fewer.',
            ),
          ),
        );
      }
      return null;
    }
    final screenshots = [...previous];
    for (final image in images) {
      final bytes = await image.readAsBytes();
      if (bytes.isEmpty) throw const FormatException('Empty screenshot');
      if (!screenshots.any((candidate) => listEquals(candidate, bytes))) {
        screenshots.add(bytes);
      }
    }
    if (screenshots.length == previous.length) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Those screenshots are already selected.'),
          ),
        );
      }
      return null;
    }
    final listing =
        existing?.copy() ?? (mockExtraction ? Listing.uploadDemo() : Listing());
    listing.screenshots = List.unmodifiable(screenshots);
    listing.sample = false;
    return listing;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not open that image. Try again or enter details manually.',
          ),
        ),
      );
    }
    return null;
  }
}

class SessionHeader extends StatelessWidget {
  const SessionHeader({super.key, this.onNewCheck, this.showWordmark = false});
  final VoidCallback? onNewCheck;
  final bool showWordmark;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
    child: Row(
      children: [
        Expanded(
          flex: 2,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Builder(
              builder: (context) => CircleControl(
                icon: Icons.short_text_rounded,
                iconRotation: -.35,
                label: 'Open history',
                onTap: () => Scaffold.of(context).openDrawer(),
              ),
            ),
          ),
        ),
        Expanded(
          flex: 3,
          child: showWordmark
              ? Image.asset(
                  'assets/preswise_wordmark.png',
                  key: const ValueKey('home-wordmark'),
                  semanticLabel: 'Preswise',
                  width: 136,
                  height: 44,
                  fit: BoxFit.contain,
                  cacheWidth: 420,
                )
              : const SizedBox(),
        ),
        Expanded(
          flex: 2,
          child: Align(
            alignment: Alignment.centerRight,
            child: onNewCheck == null
                ? const SizedBox()
                : TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: onNewCheck,
                    child: const Text('New +'),
                  ),
          ),
        ),
      ],
    ),
  );
}

class StartScreen extends StatefulWidget {
  const StartScreen({super.key});
  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  int selectedTab = 0;
  bool pickingScreenshot = false;

  void open(Listing listing, {bool extractOnOpen = false}) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) =>
          ReviewScreen(draft: listing, extractOnOpen: extractOnOpen),
    ),
  );

  Future<void> uploadScreenshot() async {
    if (pickingScreenshot) return;
    final extract = CheckHistoryScope.workspace(context).assistant != null;
    setState(() => pickingScreenshot = true);
    final listing = await pickListing(context, mockExtraction: !extract);
    if (!mounted) return;
    setState(() => pickingScreenshot = false);
    if (listing != null && ModalRoute.of(context)?.isCurrent == true) {
      open(listing, extractOnOpen: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspace = CheckHistoryScope.workspace(context);
    final session = workspace.activeSession;
    return Scaffold(
      drawerEnableOpenDragGesture: selectedTab == 0,
      drawer: CheckHistoryDrawer(
        onOpen: (session) {
          setState(() => selectedTab = 0);
          workspace.openEvaluation(session);
        },
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: HomeProfileBar(
          selectedIndex: selectedTab,
          onSelected: (index) {
            if (index == 0 && session != null) workspace.newCheck();
            if (selectedTab != index) setState(() => selectedTab = index);
          },
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: selectedTab,
          children: [
            Column(
              children: [
                SessionHeader(
                  onNewCheck: session == null ? null : workspace.newCheck,
                  showWordmark: session == null,
                ),
                Expanded(
                  child: session != null
                      ? EvaluationScreen(
                          key: ObjectKey(session),
                          session: session,
                        )
                      : _HomeActions(
                          onUpload: pickingScreenshot ? null : uploadScreenshot,
                          onManual: pickingScreenshot
                              ? null
                              : () => open(Listing()),
                        ),
                ),
              ],
            ),
            const GuestProfile(),
          ],
        ),
      ),
    );
  }
}

class HomeProfileBar extends StatelessWidget {
  const HomeProfileBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
  });
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  @override
  Widget build(BuildContext context) => Material(
    color: canvas,
    child: Container(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: line)),
      ),
      padding: const EdgeInsets.only(top: 1),
      child: Row(
        children: [
          for (var index = 0; index < 2; index++)
            Expanded(
              child: Semantics(
                selected: selectedIndex == index,
                child: TextButton(
                  key: ValueKey(index == 0 ? 'home-tab' : 'profile-tab'),
                  onPressed: () => onSelected(index),
                  style: TextButton.styleFrom(
                    foregroundColor: selectedIndex == index ? ink : muted,
                    backgroundColor: Colors.transparent,
                    minimumSize: const Size(double.infinity, 60),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      fontWeight: selectedIndex == index
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 16,
                    ),
                    shape: const RoundedRectangleBorder(),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        index == 0 ? Icons.home_outlined : Icons.person_outline,
                        size: 22,
                      ),
                      const SizedBox(width: 8),
                      Flexible(child: Text(index == 0 ? 'Home' : 'Profile')),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class GuestProfile extends StatelessWidget {
  const GuestProfile({super.key});
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 28, 20, 28),
    children: [
      Text('Profile', style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 36),
      const Align(
        alignment: Alignment.centerLeft,
        child: CircleAvatar(
          radius: 32,
          backgroundColor: Colors.white,
          child: Icon(Icons.person_outline, color: muted, size: 30),
        ),
      ),
      const SizedBox(height: 16),
      Text('Guest', style: Theme.of(context).textTheme.titleLarge),
    ],
  );
}

class CheckHistoryDrawer extends StatelessWidget {
  const CheckHistoryDrawer({super.key, required this.onOpen});
  final ValueChanged<Session> onOpen;
  @override
  Widget build(BuildContext context) {
    final history = CheckHistoryScope.of(context);
    return Drawer(
      backgroundColor: canvas,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'History',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  CircleControl(
                    icon: Icons.close,
                    label: 'Close history',
                    onTap: () => Scaffold.of(context).closeDrawer(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: AnimatedBuilder(
                animation: history,
                builder: (context, _) {
                  final checks = history.checks;
                  if (checks.isEmpty) {
                    return const Center(
                      child: Text(
                        'No checks yet',
                        style: TextStyle(color: muted),
                      ),
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: checks.length,
                    itemBuilder: (context, index) {
                      final check = checks[index],
                          listing = check.session.listing,
                          date = check.completedAt.toLocal();
                      const months = [
                        'Jan',
                        'Feb',
                        'Mar',
                        'Apr',
                        'May',
                        'Jun',
                        'Jul',
                        'Aug',
                        'Sep',
                        'Oct',
                        'Nov',
                        'Dec',
                      ];
                      return InkWell(
                        onTap: () {
                          final scaffold = Scaffold.of(context);
                          if (!scaffold.isDrawerOpen) return;
                          scaffold.closeDrawer();
                          onOpen(check.session);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          decoration: const BoxDecoration(
                            border: Border(bottom: BorderSide(color: line)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${listing.value('Model')} · ${listing.value('Storage')}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(pesos(listing.price)),
                              const SizedBox(height: 4),
                              Text(
                                '${months[date.month - 1]} ${date.day}, ${date.year}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ReviewScreen extends StatefulWidget {
  const ReviewScreen({
    super.key,
    required this.draft,
    this.session,
    this.extractOnOpen = false,
  });
  final Listing draft;
  final Session? session;
  final bool extractOnOpen;
  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  late Listing draft = widget.draft.copy();
  bool validate = false;
  bool comparing = false;
  bool pickingScreenshot = false;
  bool startedInitialExtraction = false;
  bool replacingScreenshot = false;
  bool choosingScreenshots = false;
  bool addingScreenshots = false;
  bool readImage = false;
  bool get busy => comparing || pickingScreenshot;
  // Hold a replacement separately so Back can restore the current draft.
  Listing? pendingScreenshot;
  String? comparisonError;
  AssistantRequestFailed? extractionError;
  List<String> extractionNotes = const [];
  List<ListingReading> extractionReadings = const [];
  Map<String, List<ScreenshotValue>> conflicts = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.extractOnOpen || startedInitialExtraction) return;
    startedInitialExtraction = true;
    if (draft.screenshots.length > 1) {
      pendingScreenshot = draft;
      choosingScreenshots = true;
    } else if (draft.image != null) {
      final assistant = CheckHistoryScope.workspace(context).assistant;
      if (assistant != null) extract(assistant, draft);
    }
  }

  String? error(String field) {
    if (!validate) return null;
    if (['Model', 'Storage'].contains(field) &&
        draft.value(field) == 'Unknown') {
      return 'Choose ${field.toLowerCase()}';
    }
    if (field == 'Asking price' &&
        (!draft.price.isFinite || draft.price <= 0)) {
      return 'Enter a price greater than zero';
    }
    if (field == 'Battery health' &&
        draft.value(field) != 'Unknown' &&
        (draft.battery == null || draft.battery! < 1 || draft.battery! > 100)) {
      return 'Use a whole percentage from 1 to 100';
    }
    return null;
  }

  Future<void> edit(String field) async {
    if (busy) return;
    String? result;
    if (conflicts[field] case final choices?) {
      final choice = await _chooseScreenshotValue(context, field, choices);
      if (!mounted || choice == null) return;
      if (!choice.manual) result = choice.value;
    }
    final value =
        result ??
        await editField(
          context,
          field,
          draft.values[field] ?? '',
          source: draft.source(field),
        );
    if (value == null || !mounted) return;
    setState(() {
      draft.set(field, value);
      extractionReadings = extractionReadings
          .where((row) => row.field != field)
          .toList();
      conflicts.remove(field);
      if (field == 'Asking price' && !draft.shorthand) draft.confirmed = true;
      comparisonError = null;
    });
  }

  Future<void> editCustomDetail(int? index) async {
    if (busy) return;
    final updated = await _showCustomDetailEditor(context, draft, index);
    if (updated != null && mounted) setState(() => draft = updated);
  }

  Future<void> addScreenshots() => selectScreenshot(append: true);

  Future<void> selectScreenshot({bool append = false}) async {
    if (busy) return;
    final previous = pendingScreenshot;
    setState(() => pickingScreenshot = true);
    final selected = await pickListing(
      context,
      existing: append ? previous ?? draft : draft,
      append: append,
    );
    if (!mounted) return;
    setState(() => pickingScreenshot = false);
    if (!_canDismissRoute(context) ||
        !identical(previous, pendingScreenshot) ||
        selected == null) {
      return;
    }
    if (previous == null) {
      replacingScreenshot = true;
      addingScreenshots = append;
    }
    if (selected.screenshots.length > 1 || choosingScreenshots) {
      setState(() {
        pendingScreenshot = selected;
        choosingScreenshots = true;
      });
      return;
    }
    readScreenshots(selected);
  }

  void readScreenshots(Listing selected) {
    final assistant = CheckHistoryScope.workspace(context).assistant;
    if (assistant == null) {
      setState(() {
        draft = selected;
        pendingScreenshot = null;
        choosingScreenshots = false;
        replacingScreenshot = false;
        addingScreenshots = false;
      });
      return;
    }
    extract(assistant, selected);
  }

  Future<void> extract(AssistantApi assistant, Listing selected) async {
    setState(() {
      pendingScreenshot = selected;
      choosingScreenshots = false;
      extractionError = null;
    });
    try {
      final result = await assistant.extractScreenshots(selected.screenshots);
      if (result.values.isEmpty && result.conflicts.isEmpty) {
        throw AssistantRequestFailed(
          selected.screenshots.length == 1
              ? 'No listing details could be read from this image.'
              : 'No listing details could be read from these screenshots.',
          canRetry: false,
        );
      }
      if (mounted &&
          identical(pendingScreenshot, selected) &&
          _canDismissRoute(context)) {
        reviewScreenshot(selected, result);
      }
    } on AssistantRequestFailed catch (error) {
      if (mounted &&
          identical(pendingScreenshot, selected) &&
          _canDismissRoute(context)) {
        setState(() => extractionError = error);
      }
    }
  }

  void reviewScreenshot(Listing selected, [ListingExtraction? result]) {
    setState(() {
      final keptScreenshots =
          addingScreenshots &&
          draft.screenshots.every(selected.screenshots.contains);
      draft = selected;
      if (result != null || !keptScreenshots) {
        draft.applyExtraction(
          result ?? const ListingExtraction({}, false, []),
          keepMissing: keptScreenshots,
        );
        conflicts = {
          if (keptScreenshots)
            for (final entry in conflicts.entries)
              if (draft.canApplyExtraction(entry.key) &&
                  !(result?.values.containsKey(entry.key) ?? false))
                entry.key: entry.value,
          for (final entry
              in (result?.conflicts ?? const <String, List<ScreenshotValue>>{})
                  .entries)
            if (draft.canApplyExtraction(entry.key)) entry.key: entry.value,
        };
      }
      pendingScreenshot = null;
      choosingScreenshots = false;
      replacingScreenshot = false;
      addingScreenshots = false;
      extractionError = null;
      extractionNotes = result?.notes ?? const [];
      extractionReadings = [
        for (final row in result?.readings ?? const <ListingReading>[])
          if (draft.source(row.field) == 'Screenshot extraction') row,
      ];
      readImage = result != null;
      validate = false;
      comparisonError = null;
    });
  }

  void cancelExtraction() {
    if (!replacingScreenshot) {
      _dismissRoute(context);
      return;
    }
    setState(() {
      pendingScreenshot = null;
      choosingScreenshots = false;
      replacingScreenshot = false;
      addingScreenshots = false;
      extractionError = null;
    });
  }

  Future<void> compare() async {
    if (busy || !_canDismissRoute(context)) return;
    setState(() {
      validate = true;
      comparisonError = conflicts.isEmpty
          ? null
          : 'Review conflicting details before comparing prices.';
    });
    if (conflicts.isNotEmpty ||
        fields.any((f) => error(f) != null) ||
        !draft.confirmed) {
      return;
    }
    final workspace = CheckHistoryScope.workspace(context);
    final snapshot = draft.copy();
    final session = widget.session;
    final request = session == null
        ? workspace.evaluate?.call(snapshot)
        : session.requestEvaluation(snapshot);
    final Evaluation? result;
    setState(() => comparing = true);
    try {
      result = await _showComparisonProgress(
        context,
        snapshot,
        request ?? Future.sync(() => Evaluation(snapshot)),
      );
    } on EvaluationRequestFailed catch (error) {
      if (mounted) setState(() => comparisonError = error.message);
      return;
    } finally {
      if (mounted) setState(() => comparing = false);
    }
    if (result == null || !mounted || !_canDismissRoute(context)) return;
    if (session != null) {
      session.commit(snapshot, result: result);
      workspace.history.complete(session);
      workspace.showAppliedChanges(session.change);
      _dismissRoute(context, true);
    } else {
      workspace.openEvaluation(
        Session(snapshot, evaluate: workspace.evaluate, result: result),
      );
      _dismissRoute(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (pendingScreenshot case final screenshot?) {
      return PopScope(
        canPop: !replacingScreenshot,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && replacingScreenshot) cancelExtraction();
        },
        child: choosingScreenshots
            ? _ScreenshotSelectionScreen(
                listing: screenshot,
                onBack: cancelExtraction,
                onAdd: busy ? null : addScreenshots,
                onRemove: busy
                    ? null
                    : (index) => setState(() {
                        final remaining = [...screenshot.screenshots]
                          ..removeAt(index);
                        pendingScreenshot = screenshot.copy()
                          ..screenshots = List.unmodifiable(remaining);
                      }),
                onRead: busy ? null : () => readScreenshots(screenshot),
              )
            : _ScreenshotExtractionScreen(
                listing: screenshot,
                error: extractionError,
                onBack: cancelExtraction,
                onManual: busy ? null : () => reviewScreenshot(screenshot),
                onRetry: busy
                    ? null
                    : () {
                        if (extractionError != null) {
                          readScreenshots(screenshot);
                        }
                      },
                onChooseAnother: busy
                    ? null
                    : () async {
                        if (screenshot.screenshots.length > 1) {
                          setState(() => choosingScreenshots = true);
                        } else {
                          await selectScreenshot();
                        }
                      },
              ),
      );
    }
    final textTheme = Theme.of(context).textTheme;
    final errorColor = Theme.of(context).colorScheme.error;
    final optionalFields = fields
        .where(
          (field) =>
              !const {'Asking price', 'Model', 'Storage'}.contains(field),
        )
        .toList();
    Widget card(String field) => _ReviewFieldCard(
      listing: draft,
      field: field,
      error: error(field),
      onTap: busy ? null : () => edit(field),
    );
    return PageFrame(
      title: 'Check the details',
      subtitle: draft.simulated
          ? 'Demo data · Simulated details. Review before comparing.'
          : draft.sample
          ? 'Read from the sample. Tap a detail to correct it.'
          : readImage
          ? (draft.screenshots.length > 1
                ? 'Review the extracted details against the screenshots.'
                : 'Review the extracted details against the screenshot.')
          : 'Tap any detail to edit it.',
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (comparisonError case final message?) ...[
            Text(message, style: TextStyle(color: errorColor)),
            const SizedBox(height: 8),
          ],
          FilledButton(
            onPressed: busy ? null : compare,
            child: Text(
              widget.session == null ? 'Compare price' : 'Apply changes',
            ),
          ),
        ],
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (draft.sample || draft.image != null) ...[
            _ReviewScreenshotRow(
              listing: draft,
              onView: busy ? null : () => showImagePreview(context, draft),
              onReplace: busy ? null : selectScreenshot,
              onAdd: busy || draft.screenshots.length >= maxListingScreenshots
                  ? null
                  : addScreenshots,
            ),
            for (final note in extractionNotes)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(note, style: textTheme.bodySmall),
              ),
            if (extractionReadings.isNotEmpty)
              _ListingReadings(readings: extractionReadings),
            const SizedBox(height: 12),
          ] else ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: busy ? null : addScreenshots,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('Add screenshots'),
              ),
            ),
          ],
          if (conflicts.isNotEmpty) ...[
            Text('Review conflicting details', style: textTheme.titleMedium),
            for (final field in fields.where(conflicts.containsKey))
              DetailRow(
                label: field,
                value: 'Choose a value',
                onTap: busy ? null : () => edit(field),
                verticalPadding: 10,
              ),
            const SizedBox(height: 12),
          ],
          card('Asking price'),
          if (!draft.confirmed) ...[
            const SizedBox(height: 8),
            Text(
              draft.shorthand
                  ? 'The sample says “PHP22”. Confirm the proposed amount, or tap Asking price to edit it.'
                  : 'The screenshot shows a shorthand price. Confirm this amount or edit it.',
              style: textTheme.bodySmall,
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() => draft.confirmed = true),
                child: Text('Confirm ${pesos(draft.price)}'),
              ),
            ),
          ],
          const SizedBox(height: 10),
          _SummaryPair(card('Model'), card('Storage')),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              border: Border.all(color: line),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                for (final (index, field) in optionalFields.indexed) ...[
                  DetailRow(
                    label: field,
                    value: displayValue(draft, field),
                    note: draft.source(field) == 'Demo data'
                        ? 'Demo data'
                        : null,
                    onTap: busy ? null : () => edit(field),
                    verticalPadding: 12,
                    divider: index + 1 < optionalFields.length,
                    crossAxisAlignment: CrossAxisAlignment.center,
                  ),
                  if (error(field) case final message?)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        message,
                        style: textTheme.bodySmall?.copyWith(color: errorColor),
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          _CustomDetailRows(
            details: draft.customDetails,
            onEdit: editCustomDetail,
          ),
        ],
      ),
    );
  }
}

Future<String?> editField(
  BuildContext context,
  String field,
  String value, {
  String? source,
  bool requiredValue = false,
  bool confirmSelection = false,
}) async {
  final options = field == 'Model'
      ? models
      : field == 'Storage'
      ? ['64 GB', '128 GB', '256 GB', '512 GB', '1 TB']
      : field == 'Network lock'
      ? ['Factory unlocked', 'Carrier locked', 'GPP / SIM interposer']
      : field == 'Activation lock'
      ? ['Off', 'Enabled']
      : null;
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (context) => FieldEditor(
      field: field,
      initial: value,
      options: options,
      source: source,
      requiredValue: requiredValue,
      confirmSelection: confirmSelection,
    ),
  );
}

class FieldEditor extends StatefulWidget {
  const FieldEditor({
    super.key,
    required this.field,
    required this.initial,
    this.options,
    this.source,
    this.requiredValue = false,
    this.confirmSelection = false,
  });
  final String field, initial;
  final List<String>? options;
  final String? source;
  final bool requiredValue, confirmSelection;
  @override
  State<FieldEditor> createState() => _FieldEditorState();
}

class _FieldEditorState extends State<FieldEditor> {
  late final controller = TextEditingController(text: widget.initial);
  String? error;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void save() {
    final value = controller.text.trim().replaceAll(
      widget.field == 'Asking price' ? RegExp(r'[₱,\s]') : RegExp(r'%'),
      '',
    );
    if (widget.requiredValue && value.isEmpty) {
      setState(() => error = '${widget.field} is required');
      return;
    }
    if (widget.field == 'Asking price' &&
        (widget.requiredValue || value.isNotEmpty) &&
        (double.tryParse(value) == null ||
            !double.parse(value).isFinite ||
            double.parse(value) <= 0)) {
      setState(() => error = 'Enter a price greater than zero');
      return;
    }
    if (widget.field == 'Battery health' &&
        value.isNotEmpty &&
        (int.tryParse(value) == null ||
            int.parse(value) < 1 ||
            int.parse(value) > 100)) {
      setState(() => error = 'Enter a whole percentage from 1 to 100');
      return;
    }
    _dismissRoute(context, value);
  }

  @override
  Widget build(BuildContext context) => _DetailEditorSheet(
    title: widget.field == 'Listed condition' ? 'Condition' : widget.field,
    children: [
      if (widget.source != null) ...[
        Text(
          'Source: ${widget.source}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
      ],
      if (widget.options != null) ...[
        for (final option in widget.options!)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(option),
            trailing: controller.text == option
                ? const Icon(Icons.check)
                : null,
            onTap: () {
              if (widget.confirmSelection) {
                setState(() => controller.text = option);
              } else {
                _dismissRoute(context, option);
              }
            },
          ),
      ] else ...[
        TextField(
          controller: controller,
          autofocus: true,
          keyboardType:
              ['Asking price', 'Battery health'].contains(widget.field)
              ? TextInputType.number
              : TextInputType.text,
          decoration: InputDecoration(
            labelText: widget.field == 'Listed condition'
                ? 'Condition'
                : widget.field,
            errorText: error,
            suffixText: widget.field == 'Battery health' ? '%' : null,
          ),
          onSubmitted: (_) => save(),
        ),
      ],
      if (widget.options == null || widget.confirmSelection) ...[
        const SizedBox(height: 20),
        FilledButton(onPressed: save, child: const Text('Save detail')),
      ],
      if (!widget.requiredValue)
        TextButton(
          onPressed: () => _dismissRoute(context, ''),
          child: const Text('Remove value'),
        ),
    ],
  );
}

class _DetailEditorSheet extends StatelessWidget {
  const _DetailEditorSheet({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      0,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 20,
    ),
    child: SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                CircleControl(
                  icon: Icons.close,
                  label: 'Cancel edit',
                  onTap: () => _dismissRoute(context),
                ),
              ],
            ),
            const SizedBox(height: 20),
            ...children,
          ],
        ),
      ),
    ),
  );
}

class _CustomDetailRows extends StatelessWidget {
  const _CustomDetailRows({required this.details, required this.onEdit});

  final List<CustomDetail> details;
  final ValueChanged<int?> onEdit;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (index, detail) in details.indexed)
        DetailRow(
          label: detail.name,
          value: detail.value,
          actionIcon: Icons.edit_outlined,
          crossAxisAlignment: CrossAxisAlignment.center,
          onTap: () => onEdit(index),
        ),
      TextButton.icon(
        onPressed: () => onEdit(null),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('Add custom detail'),
      ),
    ],
  );
}

Future<Listing?> _showCustomDetailEditor(
  BuildContext context,
  Listing listing,
  int? index,
) => showModalBottomSheet<Listing>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _CustomDetailEditor(listing: listing, index: index),
);

class _CustomDetailEditor extends StatefulWidget {
  const _CustomDetailEditor({required this.listing, required this.index});

  final Listing listing;
  final int? index;

  @override
  State<_CustomDetailEditor> createState() => _CustomDetailEditorState();
}

class _CustomDetailEditorState extends State<_CustomDetailEditor> {
  final form = GlobalKey<FormState>();
  late final initial = widget.index == null
      ? null
      : widget.listing.customDetails[widget.index!];
  late final name = TextEditingController(text: initial?.name);
  late final value = TextEditingController(text: initial?.value);

  @override
  void dispose() {
    name.dispose();
    value.dispose();
    super.dispose();
  }

  String? validateName(String? input) {
    String normalize(String name) =>
        name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    final proposed = normalize(input ?? '');
    if (proposed.isEmpty) return 'Enter a detail name';
    if (proposed == 'condition' ||
        fields.any((field) => field.toLowerCase() == proposed) ||
        widget.listing.customDetails.indexed.any(
          (entry) =>
              entry.$1 != widget.index && normalize(entry.$2.name) == proposed,
        )) {
      return 'This detail name is already in use';
    }
    return null;
  }

  void save() {
    if (!form.currentState!.validate()) return;
    final detail = (name: name.text.trim(), value: value.text.trim());
    final updated = widget.listing.copy();
    final index = widget.index;
    if (index == null) {
      updated.customDetails.add(detail);
    } else {
      updated.customDetails[index] = detail;
    }
    _dismissRoute(context, updated);
  }

  @override
  Widget build(BuildContext context) {
    final index = widget.index;
    return Form(
      key: form,
      child: _DetailEditorSheet(
        title: index == null ? 'Add custom detail' : 'Edit custom detail',
        children: [
          TextFormField(
            controller: name,
            autofocus: index == null,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Detail name'),
            validator: validateName,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: value,
            autofocus: index != null,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.done,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Value'),
            validator: (text) =>
                text == null || text.trim().isEmpty ? 'Enter a value' : null,
            onFieldSubmitted: (_) => save(),
          ),
          const SizedBox(height: 20),
          FilledButton(onPressed: save, child: const Text('Save detail')),
          if (index != null)
            TextButton(
              onPressed: () => _dismissRoute(
                context,
                widget.listing.copy()..customDetails.removeAt(index),
              ),
              child: const Text('Remove detail'),
            ),
        ],
      ),
    );
  }
}

class EvaluationScreen extends StatefulWidget {
  const EvaluationScreen({super.key, required this.session});
  final Session session;
  @override
  State<EvaluationScreen> createState() => _EvaluationScreenState();
}

class _EvaluationScreenState extends State<EvaluationScreen> {
  final scroll = ScrollController();
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  bool expanded = false;
  bool comparing = false;
  static const firstFields = [
    'Model',
    'Asking price',
    'Battery health',
    'Listed condition',
    'Network lock',
  ];

  Future<void> editDetail(String field) async {
    if (comparing) return;
    final session = widget.session;
    final listing = session.listing;
    final evaluation = session.evaluation;
    final offset = scroll.hasClients ? scroll.offset : 0.0;
    final used = evaluation.uses(field);
    final result = await editField(
      context,
      field,
      listing.values[field] ?? '',
      source:
          '${listing.source(field)}${used
              ? ' · Used in comparison'
              : listing.value(field) == 'Unknown'
              ? ' · Ask seller'
              : ' · Verify with seller'}',
      requiredValue: ['Model', 'Storage', 'Asking price'].contains(field),
      confirmSelection: true,
    );
    await finishEdit(
      result == null ? null : (listing.copy()..set(field, result)),
      offset,
    );
  }

  Future<void> editCustomDetail(int? index) async {
    if (comparing) return;
    final offset = scroll.hasClients ? scroll.offset : 0.0;
    final updated = await _showCustomDetailEditor(
      context,
      widget.session.listing,
      index,
    );
    await finishEdit(updated, offset);
  }

  Future<void> finishEdit(Listing? updated, double offset) async {
    if (!mounted || comparing) return;
    if (updated != null) {
      final session = widget.session;
      final previous = session.listing;
      final request = session.requestEvaluation(updated);
      Evaluation? result;
      if (request != null) {
        setState(() => comparing = true);
        try {
          result = await _showComparisonProgress(context, updated, request);
          if (result == null) return;
        } on EvaluationRequestFailed catch (error) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(error.message),
                action: SnackBarAction(
                  label: 'Retry',
                  onPressed: () {
                    if (identical(session.listing, previous)) {
                      finishEdit(updated, offset);
                    }
                  },
                ),
              ),
            );
          }
          return;
        } finally {
          if (mounted) setState(() => comparing = false);
        }
        if (!mounted || !identical(session.listing, previous)) return;
      }
      session.commit(updated, result: result);
      final workspace = CheckHistoryScope.workspace(context);
      workspace.history.complete(session);
      ScaffoldMessenger.of(context).clearSnackBars();
      workspace.showAppliedChanges(session.change);
      setState(() {});
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) {
        scroll.jumpTo(
          offset.clamp(
            scroll.position.minScrollExtent,
            scroll.position.maxScrollExtent,
          ),
        );
      }
    });
  }

  Future<void> openComparedListings(Evaluation evaluation) =>
      Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => EvidenceScreen(evaluation: evaluation),
        ),
      );

  Future<void> openPriceBreakdown(Evaluation evaluation) async {
    final retry = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _PriceBreakdown(evaluation: evaluation),
    );
    if (!mounted || retry != true || comparing) return;
    await finishEdit(
      widget.session.listing.copy(),
      scroll.hasClients ? scroll.offset : 0,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session, l = s.listing, e = s.evaluation;
    final textTheme = Theme.of(context).textTheme;
    final condition = l.value('Listed condition');
    final detailsSummary = [
      l.battery == null ? 'Battery unknown' : '${l.battery}% battery',
      condition == 'Unknown' ? 'Condition unknown' : condition,
    ].join(' · ');
    final detailsButton = _SummaryAction(
      title: 'Listing details',
      subtitle: detailsSummary,
      icon: Icons.battery_charging_full_rounded,
      expanded: expanded,
      onTap: () => setState(() => expanded = !expanded),
    );
    final sellerPrice = _SummaryPrice(
      label: 'Seller asks',
      price: pesos(l.price),
    );
    return Column(
      children: [
        Expanded(
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            children: [
              Text(
                '${l.value('Model')} · ${l.value('Storage')}',
                style: textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              _EvaluationVerdict(evaluation: e),
              const SizedBox(height: 10),
              if (e.enough)
                _SummaryPair(
                  sellerPrice,
                  _SummaryPrice(
                    label: _rangeLabel(e),
                    price: _priceSpan(e.low, e.high),
                    highlight: true,
                  ),
                  firstFlex: 4,
                  secondFlex: 6,
                )
              else
                sellerPrice,
              if (e.comparisonSourceLabel case final source? when e.enough)
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 2),
                  child: Text(source, style: textTheme.bodySmall),
                ),
              if (e.enough ||
                  (e.stoppedReason == null &&
                      e.accessoryValues.isNotEmpty)) ...[
                _SummaryAction(
                  title: 'Price breakdown',
                  outlined: false,
                  onTap: comparing ? null : () => openPriceBreakdown(e),
                ),
                const Divider(height: 1),
              ],
              const SizedBox(height: 12),
              if (e.stoppedReason == null)
                _SummaryPair(
                  _SummaryAction(
                    title: '${e.matches.length} compared listings',
                    icon: Icons.layers_outlined,
                    onTap: comparing ? null : () => openComparedListings(e),
                  ),
                  detailsButton,
                )
              else
                detailsButton,
              if (expanded) ...[
                const SizedBox(height: 12),
                const Divider(height: 1),
                for (final field in [
                  ...firstFields,
                  ...fields.where((field) => !firstFields.contains(field)),
                ])
                  DetailRow(
                    key: ValueKey('evaluation-field-$field'),
                    label: field == 'Listed condition' ? 'Condition' : field,
                    value: displayValue(l, field),
                    actionIcon: Icons.edit_outlined,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    onTap: () => editDetail(field),
                  ),
                _CustomDetailRows(
                  details: l.customDetails,
                  onEdit: editCustomDetail,
                ),
                if (l.sample || l.image != null)
                  TextButton(
                    onPressed: () => showImagePreview(context, l),
                    child: Text(
                      l.screenshots.length > 1
                          ? 'View ${l.screenshots.length} screenshots'
                          : 'View screenshot',
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              _SummaryAction(
                title: 'Before you buy',
                subtitle: e.sellerCheck,
                icon: Icons.verified_user_outlined,
                outlined: false,
                color: const Color(0xFFEFECE3),
                onTap: () => showModalBottomSheet<void>(
                  context: context,
                  useSafeArea: true,
                  builder: (_) => _BuyingChecks(evaluation: e),
                ),
              ),
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: ink,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 56),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
              ),
              onPressed: comparing
                  ? null
                  : () async {
                      final workspace = CheckHistoryScope.workspace(context);
                      final applied = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute<bool>(
                          builder: (_) => ChatScreen(session: s),
                        ),
                      );
                      if (mounted) {
                        if (applied == true) {
                          workspace.history.complete(s);
                          workspace.showAppliedChanges(s.change);
                        }
                        setState(() {});
                        if (applied == true && scroll.hasClients) {
                          scroll.jumpTo(0);
                        }
                      }
                    },
              child: const Text(
                'Ask about this listing',
                textAlign: TextAlign.center,
                semanticsLabel: 'Ask Second Look',
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PriceMascot extends StatelessWidget {
  const _PriceMascot({super.key, required this.verdict, required this.size});

  final DealVerdict verdict;
  final double size;

  @override
  Widget build(BuildContext context) {
    final asset = switch (verdict) {
      DealVerdict.goodDeal => 'assets/good_deal.png',
      DealVerdict.fairPrice => 'assets/fair_price.png',
      DealVerdict.pricedHigh => 'assets/priced_high.png',
    };
    final imageScale = MediaQuery.devicePixelRatioOf(context).clamp(2.0, 4.0);
    return Image.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      cacheHeight: (size * imageScale).ceil(),
      excludeFromSemantics: true,
    );
  }
}

const _comparisonAmountStyle = TextStyle(
  fontWeight: FontWeight.w600,
  fontFeatures: [FontFeature.tabularFigures()],
);

class _ComparisonPriceRow extends StatelessWidget {
  const _ComparisonPriceRow({
    required this.label,
    required this.price,
    this.verticalPadding = 8,
  });

  final String label;
  final String price;
  final double verticalPadding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(vertical: verticalPadding),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 4,
      children: [
        Text(label),
        Text(price, textAlign: TextAlign.right, style: _comparisonAmountStyle),
      ],
    ),
  );
}

class _DefectImpactNotes extends StatelessWidget {
  const _DefectImpactNotes({required this.evaluation});

  final Evaluation evaluation;

  @override
  Widget build(BuildContext context) {
    final unpriced = evaluation.unpricedDefects;
    final included = evaluation.defectsIncludedInCondition;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (unpriced.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text(
            'Price impact unknown',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(unpriced.join('\n')),
        ],
        if (included.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text(
            'Already reflected in condition',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(included.join('\n')),
        ],
      ],
    );
  }
}

class _ListingPageHeader extends StatelessWidget {
  const _ListingPageHeader({
    required this.title,
    required this.listing,
    this.backLabel = 'Back',
  });

  final String title, backLabel;
  final Listing listing;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 18, 14),
          child: Row(
            spacing: 12,
            children: [
              CircleControl(
                icon: Icons.arrow_back_rounded,
                label: backLabel,
                onTap: () => _dismissRoute(context),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      '${listing.value('Model')} · ${listing.value('Storage')}',
                      style: textTheme.bodyMedium?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.session});
  final Session session;
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final composer = TextEditingController();
  final scroll = ScrollController();
  final latestReply = GlobalKey();
  bool get sending => widget.session.replyingTo.value != null;

  @override
  void initState() {
    super.initState();
    widget.session.replyingTo.addListener(_refreshMessages);
    if (widget.session.messages.isNotEmpty) _scrollToLatest();
  }

  @override
  void didUpdateWidget(ChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      oldWidget.session.replyingTo.removeListener(_refreshMessages);
      widget.session.replyingTo.addListener(_refreshMessages);
      _scrollToLatest();
    }
  }

  @override
  void dispose() {
    widget.session.replyingTo.removeListener(_refreshMessages);
    composer.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _refreshMessages() {
    final nearLatest = !scroll.hasClients || scroll.position.extentAfter < 80;
    setState(() {});
    if (sending || nearLatest) _scrollToLatest();
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final animation = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200);
      final reply = latestReply.currentContext;
      if (!sending &&
          reply != null &&
          (reply.size?.height ?? 0) > scroll.position.viewportDimension) {
        Scrollable.ensureVisible(
          reply,
          duration: animation,
          curve: Curves.easeOut,
        );
        return;
      }
      final latest = scroll.position.maxScrollExtent;
      if (animation == Duration.zero) {
        scroll.jumpTo(latest);
      } else {
        scroll.animateTo(latest, duration: animation, curve: Curves.easeOut);
      }
    });
  }

  Future<void> send({String? question, Message? retry}) async {
    final input = (retry?.text ?? question ?? composer.text).trim();
    if (input.isEmpty || sending || !_canDismissRoute(context)) return;
    final session = widget.session;
    final assistant = CheckHistoryScope.workspace(context).assistant;
    final fromComposer = question == null && retry == null;
    if (assistant == null) {
      setState(() {
        session.send(input);
        if (fromComposer) composer.clear();
      });
      _scrollToLatest();
      return;
    }
    if (input.runes.length > AssistantApi.maxChatMessageLength) return;
    if (!session.startChat(retry ?? Message(input, buyer: true))) return;
    if (fromComposer) composer.clear();

    ListingChatReply? reply;
    String? errorText;
    try {
      reply = await assistant.chat(session, input);
    } on AssistantRequestFailed catch (error) {
      errorText = error.message;
    } finally {
      session.finishChat(reply, error: errorText);
    }
  }

  Future<void> review() async {
    if (sending) return;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => UpdateSheet(session: widget.session),
    );
    if (!mounted) return;
    if (applied == true) {
      _dismissRoute(context, true);
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final empty = s.messages.isEmpty;
    final pending = s.pendingMessage;
    final lastMessage = s.messages.lastOrNull;
    final aiEnabled = CheckHistoryScope.workspace(context).assistant != null;
    final textTheme = Theme.of(context).textTheme;
    final errorColor = Theme.of(context).colorScheme.error;
    final draft = composer.text.trim();
    final tooLong =
        aiEnabled && draft.runes.length > AssistantApi.maxChatMessageLength;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ListingPageHeader(
              title: 'Ask Second Look',
              listing: s.listing,
              backLabel: 'Back to evaluation',
            ),
            Expanded(
              child: ListView(
                controller: scroll,
                padding: empty
                    ? const EdgeInsets.fromLTRB(18, 26, 18, 16)
                    : const EdgeInsets.all(20),
                children: [
                  if (empty)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        for (final question in [
                          s.comparisonQuestion,
                          Session.sellerQuestion,
                          Session.fairOfferQuestion,
                        ])
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              side: const BorderSide(color: line),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () => send(question: question),
                            child: Row(
                              spacing: 12,
                              children: [
                                Expanded(
                                  child: Text(
                                    question,
                                    style: textTheme.bodyMedium,
                                  ),
                                ),
                                const Icon(Icons.arrow_outward, size: 18),
                              ],
                            ),
                          ),
                      ],
                    ),
                  for (final m in s.messages)
                    _ChatBubble(
                      key: !m.buyer && identical(m, lastMessage)
                          ? latestReply
                          : null,
                      buyer: m.buyer,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (m.buyer || m.proposal)
                            Text(m.text)
                          else
                            _ChatReplyText(m.text),
                          if (m.sendError case final error?) ...[
                            const SizedBox(height: 8),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                error,
                                style: textTheme.bodySmall?.copyWith(
                                  color: errorColor,
                                ),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                              ),
                              onPressed: sending ? null : () => send(retry: m),
                              child: const Text('Retry'),
                            ),
                          ],
                          if (identical(m, pending))
                            TextButton(
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                              ),
                              onPressed: sending ? null : review,
                              child: const Text('Review update'),
                            ),
                        ],
                      ),
                    ),
                  if (sending) const _ChatBubble(child: _TypingIndicator()),
                ],
              ),
            ),
            if (tooLong)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  AssistantApi.chatLengthError,
                  style: textTheme.bodySmall?.copyWith(color: errorColor),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: line),
                  borderRadius: BorderRadius.circular(30),
                ),
                padding: const EdgeInsets.fromLTRB(16, 2, 5, 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 4,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: composer,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => send(),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          hintText: 'Ask a question or add a detail…',
                          hintMaxLines: 2,
                          contentPadding: EdgeInsets.symmetric(vertical: 12),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                        ),
                      ),
                    ),
                    IconButton.filled(
                      style: IconButton.styleFrom(
                        backgroundColor: ink,
                        disabledBackgroundColor: const Color(0xFFE5E5E5),
                        disabledForegroundColor: const Color(0xFF929292),
                      ),
                      onPressed: sending || draft.isEmpty || tooLong
                          ? null
                          : () => send(),
                      tooltip: 'Send message',
                      icon: const Icon(Icons.arrow_upward, size: 22),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({super.key, this.buyer = false, required this.child});

  final bool buyer;
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: buyer ? Alignment.centerRight : Alignment.centerLeft,
    child: Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: buyer ? 10 : 12),
      constraints: const BoxConstraints(maxWidth: 460),
      decoration: BoxDecoration(
        color: buyer ? _rangeSurface : Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    ),
  );
}

class _TypingIndicator extends StatefulWidget {
  const _TypingIndicator();

  @override
  State<_TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<_TypingIndicator>
    with SingleTickerProviderStateMixin {
  late final _cycle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _cycle.stop();
    } else if (!_cycle.isAnimating) {
      _cycle.repeat();
    }
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: 'Second Look is typing',
      liveRegion: true,
      child: SizedBox(
        height: 12,
        child: AnimatedBuilder(
          animation: _cycle,
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: List.generate(3, (index) {
              final phase = (_cycle.value - index / 3) * 2 * math.pi;
              final opacity = reduceMotion ? .8 : .68 + .32 * math.cos(phase);
              return Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: opacity),
                  shape: BoxShape.circle,
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

class UpdateSheet extends StatefulWidget {
  const UpdateSheet({super.key, required this.session});
  final Session session;
  @override
  State<UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<UpdateSheet> {
  bool comparing = false;
  String? comparisonError;

  Future<void> apply() async {
    if (comparing || !_canDismissRoute(context)) return;
    final session = widget.session;
    final draft = session.pendingDraft;
    if (draft == null) return;
    final request = session.requestEvaluation(draft);
    Evaluation? result;
    if (request != null) {
      setState(() {
        comparing = true;
        comparisonError = null;
      });
      try {
        result = await _showComparisonProgress(context, draft, request);
        if (result == null) return;
      } on EvaluationRequestFailed catch (error) {
        if (mounted) setState(() => comparisonError = error.message);
        return;
      } finally {
        if (mounted) setState(() => comparing = false);
      }
      if (!mounted || !_canDismissRoute(context)) return;
    }
    session.applyPending(result: result);
    _dismissRoute(context, true);
  }

  void changeUpdate(ListingUpdate update, String value) {
    setState(() {
      widget.session.editPending(update.field, value);
      comparisonError = null;
    });
    if (widget.session.pendingUpdates.isEmpty) _dismissRoute(context);
  }

  Future<void> editUpdate(ListingUpdate update) async {
    final value = await editField(
      context,
      update.field,
      update.value,
      confirmSelection: true,
    );
    if (value != null && mounted && _canDismissRoute(context)) {
      changeUpdate(update, value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Review update',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ),
                  CircleControl(
                    icon: Icons.close,
                    label: 'Close review update',
                    onTap: () => _dismissRoute(context),
                  ),
                ],
              ),
              for (final update in s.pendingUpdates) ...[
                section(context, update.field),
                Wrap(
                  spacing: 40,
                  runSpacing: 16,
                  children: [
                    for (final (label, value) in [
                      ('Current', displayValue(s.listing, update.field)),
                      ('Proposed', displayValue(s.pendingDraft!, update.field)),
                    ])
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            style: const TextStyle(fontSize: 14, color: muted),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            value,
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Source: ${update.source}',
                  style: const TextStyle(fontSize: 14, color: muted),
                ),
                if (update.evidence case final evidence?)
                  Text(
                    '“$evidence”',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                Row(
                  children: [
                    TextButton(
                      onPressed: comparing ? null : () => editUpdate(update),
                      child: Text(
                        'Edit',
                        semanticsLabel: 'Edit ${update.field}',
                      ),
                    ),
                    TextButton(
                      onPressed: comparing
                          ? null
                          : () => changeUpdate(update, ''),
                      child: Text(
                        'Remove',
                        semanticsLabel: 'Remove ${update.field}',
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              if (comparisonError case final message?) ...[
                Text(
                  message,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                const SizedBox(height: 8),
              ],
              FilledButton(
                onPressed: comparing ? null : apply,
                child: const Text('Apply update'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
