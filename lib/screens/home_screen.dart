import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../models/book_model.dart';
import '../models/extraction_result.dart';
import '../models/saved_images.dart';
import '../providers/cutout_providers.dart';
import '../providers/epub_providers.dart';
import '../providers/gallery_zoom_provider.dart';
import '../providers/theme_provider.dart';
import '../providers/update_providers.dart';
import '../services/file_open_channel.dart';
import '../utils/gallery_zoom.dart';
import '../utils/responsive.dart';
import '../utils/split_view_geometry.dart';
import '../widgets/cutout_consent_dialogs.dart';
import '../widgets/extraction_status_widget.dart';
import '../widgets/image_grid.dart';
import '../widgets/image_viewer_overlay.dart';
import '../widgets/tablet_split_view.dart';
import '../widgets/update_prompt.dart';

/// The main screen of the application
class HomeScreen extends HookConsumerWidget {
  /// Creates a new HomeScreen instance
  const HomeScreen({super.key});

  /// Identifies the full book-info card in the phone layout.
  static const bookInfoExpandedKey = Key('book-info-expanded');

  /// Identifies the single-line book-info bar shown while scrolling images.
  static const bookInfoCollapsedKey = Key('book-info-collapsed');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Handle EPUB files opened from the OS ("Open With" / default app)
    useEffect(() {
      // Cold-start: app launched by opening a file
      final initialPath = consumeInitialEpubPath();
      if (initialPath != null) {
        Future.microtask(
          () => ref.read(epubProvider.notifier).openFromPath(initialPath),
        );
      }
      // Warm-start: file opened while app is already running
      final subscription = epubFileOpenStream.listen(
        (path) => ref.read(epubProvider.notifier).openFromPath(path),
      );
      // One update check per launch; the updater only exists on Android.
      if (defaultTargetPlatform == TargetPlatform.android) {
        Future.microtask(
          () => ref.read(updateProvider.notifier).checkForUpdate(),
        );
      }
      return subscription.cancel;
    }, const []);

    final epubState = ref.watch(epubProvider);
    final selectedEpub = epubState.selectedBook;
    final extractionState = epubState.extraction;
    final isSaving = epubState.isSaving;

    final hasSidebar = Responsive.hasSidebar(context);
    final images = extractionState?.isSuccess == true
        ? extractionState?.images
        : null;

    // The shown picture, kept across layouts: each layout draws it its own
    // way. A new images list clears it.
    final shown = useState<int?>(null);
    useEffect(() {
      shown.value = null;
      return null;
    }, [images]);
    final size = MediaQuery.sizeOf(context);
    final split = SplitViewGeometry.usesSplitView(
      size.width,
      size.height,
      minWidth: Responsive.phoneMaxWidth,
    );
    void show(int i) => shown.value = i;
    void close() => shown.value = null;
    final repository = ref.read(epubRepositoryProvider);
    final segmentationEngine = ref.watch(segmentationEngineProvider);
    // Shared by whichever gallery is on screen, so the full-screen layer
    // flies from and back into its cells.
    final gridProbe = useMemoized(ImageGridProbe.new);
    // The remembered zoom level; each screen class shows its own count.
    final level = ref.watch(galleryZoomLevelProvider);
    void setLevel(int l) =>
        ref.read(galleryZoomLevelProvider.notifier).setLevel(l);

    return UpdatePrompt(
      child: Stack(
        children: [
          Scaffold(
            appBar: hasSidebar
                ? null
                : AppBar(title: const Text('EPUB Image Extractor')),
            body: hasSidebar
                ? TabletSplitView(
                    title: 'EPUB Image Extractor',
                    sidebar: _buildSidebar(
                      context,
                      ref,
                      selectedEpub,
                      extractionState,
                      isSaving,
                    ),
                    sidebarWidth: Responsive.sidebarWidth(context),
                    images: images,
                    emptyState: _buildEmptyContentState(context),
                    closedColumns: galleryColumnLevels(
                      Responsive.of(context),
                    )[level],
                    closedColumnLevels: galleryColumnLevels(
                      Responsive.of(context),
                    ),
                    openColumns: phoneColumnLevels[level],
                    onLevelChanged: setLevel,
                    cacheImageWidth: Responsive.imageCacheWidth(context),
                    bookTitle: selectedEpub?.title ?? '',
                    repository: repository,
                    shownIndex: shown.value,
                    splitEnabled: split,
                    onShow: show,
                    onClose: close,
                    gridProbe: gridProbe,
                    segmentationEngine: segmentationEngine,
                  )
                : _PhoneBody(
                    selectedEpub: selectedEpub,
                    extractionState: extractionState,
                    isSaving: isSaving,
                    shownIndex: shown.value,
                    onShow: show,
                    gridProbe: gridProbe,
                    level: level,
                    onLevelChanged: setLevel,
                  ),
            bottomNavigationBar: Responsive.isPhone(context)
                ? _PhoneActionBar(
                    selectedEpub: selectedEpub,
                    extractionState: extractionState,
                    isSaving: isSaving,
                  )
                : null,
          ),
          if (!split && images != null)
            Positioned.fill(
              child: ImageViewerOverlay(
                images: images,
                shownIndex: shown.value,
                onIndexChanged: show,
                onClose: close,
                repository: repository,
                gridProbe: gridProbe,
                segmentationEngine: segmentationEngine,
                bookTitle: selectedEpub?.title ?? '',
              ),
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Tablet / Desktop layout — sidebar + content
  // ---------------------------------------------------------------------------

  Widget _buildSidebar(
    BuildContext context,
    WidgetRef ref,
    BookModel? selectedEpub,
    ExtractionResult? extractionState,
    bool isSaving,
  ) {
    final padding = Responsive.contentPadding(context);
    final colorScheme = Theme.of(context).colorScheme;

    return ColoredBox(
      color: colorScheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildBookInfoSection(
                    context,
                    ref,
                    selectedEpub,
                    isPhone: false,
                  ),
                  if (extractionState != null || isSaving) ...[
                    const SizedBox(height: 16),
                    ExtractionStatusWidget(
                      extractionState:
                          extractionState ??
                          ExtractionResult.inProgress(
                            message: 'Saving images...',
                          ),
                      isExtracting: extractionState?.isInProgress ?? false,
                      isSaving: isSaving,
                    ),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: padding.copyWith(top: 8),
            child: _buildSidebarActionButtons(
              context,
              ref,
              selectedEpub,
              extractionState,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebarActionButtons(
    BuildContext context,
    WidgetRef ref,
    BookModel? epubBook,
    ExtractionResult? extractionState,
  ) {
    final canExtract = extractionState == null || !extractionState.isInProgress;
    final canSave =
        extractionState?.isSuccess == true &&
        extractionState?.images != null &&
        extractionState!.images!.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (epubBook != null)
              IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: 'Change EPUB',
                onPressed: () => ref.read(epubProvider.notifier).selectEpub(),
              ),
            const _ThemeModeButton(),
          ],
        ),
        const SizedBox(height: 8),
        if (epubBook == null)
          FilledButton.icon(
            icon: const Icon(Icons.file_open),
            label: const Text('Select EPUB'),
            onPressed: () => ref.read(epubProvider.notifier).selectEpub(),
          )
        else ...[
          FilledButton.icon(
            icon: const Icon(Icons.image_search),
            label: const Text('Extract Images'),
            onPressed: canExtract
                ? () => ref.read(epubProvider.notifier).extractImages()
                : null,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.save_alt),
            label: const Text('Save All'),
            onPressed: canSave ? () => _onSaveAll(context, ref) : null,
          ),
        ],
      ],
    );
  }

  Widget _buildEmptyContentState(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.auto_stories_outlined,
            size: 72,
            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 16),
          Text(
            'No images extracted yet',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Select an EPUB and tap Extract Images',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Shared — book info section
  // ---------------------------------------------------------------------------

  static Widget _buildBookInfoSection(
    BuildContext context,
    WidgetRef ref,
    BookModel? epubBook, {
    required bool isPhone,
    int? imageCount,
  }) {
    if (epubBook == null) {
      return _buildNoBookSection(context, isPhone: isPhone);
    }
    return _buildBookInfoCard(
      context,
      epubBook,
      isPhone: isPhone,
      imageCount: imageCount,
    );
  }

  static Widget _buildNoBookSection(
    BuildContext context, {
    required bool isPhone,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    if (isPhone) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.menu_book_outlined,
            size: 72,
            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 16),
          Text(
            'Select an EPUB file to extract images',
            style: TextStyle(fontSize: 18, color: colorScheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
        ],
      );
    }

    // Sidebar variant — compact; the Select EPUB button lives in the bottom group
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(
          Icons.menu_book_outlined,
          size: 48,
          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
        ),
        const SizedBox(height: 12),
        Text(
          'Select an EPUB file to extract images',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  static Widget _buildBookInfoCard(
    BuildContext context,
    BookModel epubBook, {
    required bool isPhone,
    int? imageCount,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    if (isPhone) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              epubBook.title,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Expanded(
                  child: Text(
                    epubBook.author ?? '',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (imageCount != null)
                  Text(
                    '$imageCount image${imageCount == 1 ? '' : 's'} found',
                    style: textTheme.labelLarge,
                  ),
              ],
            ),
          ],
        ),
      );
    }

    // Sidebar variant — no card wrapper, uses the sidebar background
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.menu_book, color: colorScheme.primary, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                epubBook.title,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        if (epubBook.author != null) ...[
          const SizedBox(height: 6),
          Text(
            epubBook.author!,
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Shared — save action with SnackBar feedback
  // ---------------------------------------------------------------------------

  static Future<void> _onSaveAll(BuildContext context, WidgetRef ref) async {
    await ref.read(epubProvider.notifier).saveImages();
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final state = ref.read(epubProvider);
    final error = state.saveError;
    if (error != null) {
      _sayError(messenger, error);
      return;
    }
    final saved = ref.read(lastSaveProvider);
    if (saved is! SavedFolder) return;
    final launcher = ref.read(fileLauncherProvider);
    messenger.showSnackBar(
      SnackBar(
        content: Text('${_images(saved.count)} · ${saved.folder}'),
        duration: const Duration(seconds: 5),
        // With an action it would otherwise stay, over the bar's buttons.
        persist: false,
        action: launcher.canOpenSaved(saved)
            ? SnackBarAction(
                label: 'Open',
                onPressed: () async {
                  if (!await launcher.open(saved)) {
                    _sayError(
                      messenger,
                      'Failed to open image: no app could open it',
                    );
                  }
                },
              )
            : null,
      ),
    );
    if (saved.skipped > 0) {
      _sayError(
        messenger,
        'Failed to save ${_images(saved.skipped)}: ${saved.firstReason}',
      );
    }
  }

  static void _sayError(ScaffoldMessengerState messenger, String message) =>
      messenger.showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 4),
        ),
      );
}

/// Phone layout — a stacked single column whose book-info header collapses to a
/// single line while the user scrolls through the image grid.
///
/// The header deliberately lives outside the grid's scrollable so the grid keeps
/// its own viewport; a [NotificationListener] relays the scroll direction rather
/// than restructuring the whole screen into slivers.
class _PhoneBody extends HookConsumerWidget {
  const _PhoneBody({
    required this.selectedEpub,
    required this.extractionState,
    required this.isSaving,
    required this.shownIndex,
    required this.onShow,
    required this.gridProbe,
    required this.level,
    required this.onLevelChanged,
  });

  final BookModel? selectedEpub;
  final ExtractionResult? extractionState;
  final bool isSaving;

  /// Index of the shown picture, or null when nothing is shown.
  final int? shownIndex;

  /// Called with the index of a tapped cell.
  final ValueChanged<int> onShow;

  /// Reports the gallery's cells to the full-screen layer.
  final ImageGridProbe gridProbe;

  /// The gallery's zoom level.
  final int level;

  /// Called with the new zoom level after a pinch on the gallery.
  final ValueChanged<int> onLevelChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final images = extractionState?.isSuccess == true
        ? extractionState?.images
        : null;
    final padding = Responsive.contentPadding(context);
    final isCollapsed = useState(false);

    if (selectedEpub == null) {
      return Center(
        child: HomeScreen._buildNoBookSection(context, isPhone: true),
      );
    }

    // With nothing to scroll there is no way back to the expanded header.
    final canCollapse = images != null;
    final collapsed = canCollapse && isCollapsed.value;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: padding.copyWith(bottom: 0),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: collapsed
                ? _buildCollapsedHeader(context)
                : _buildExpandedHeader(context, ref, images?.length),
          ),
        ),
        if (images != null)
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification.depth != 0) return false;
                final metrics = notification.metrics;
                if (metrics.axis != Axis.vertical) return false;
                // Tied to the grid's top boundary, not to drag direction:
                // the header expands only once the images are back at the
                // very top, and collapses the moment they leave it. Reacting
                // to direction instead would pop the header open on any
                // upward flick mid-list.
                isCollapsed.value = metrics.extentBefore > 0;
                return false; // let the notification keep bubbling
              },
              child: ImageGrid(
                images: images,
                crossAxisCount: galleryColumnLevels(
                  Responsive.of(context),
                )[level],
                columnLevels: galleryColumnLevels(Responsive.of(context)),
                onLevelChanged: onLevelChanged,
                cacheImageWidth: Responsive.imageCacheWidth(context),
                repository: ref.read(epubRepositoryProvider),
                onOpen: onShow,
                selectedIndex: shownIndex,
                showRing: false,
                probe: gridProbe,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildExpandedHeader(
    BuildContext context,
    WidgetRef ref,
    int? imageCount,
  ) {
    return Column(
      key: HomeScreen.bookInfoExpandedKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HomeScreen._buildBookInfoSection(
          context,
          ref,
          selectedEpub,
          isPhone: true,
          imageCount: imageCount,
        ),
        const SizedBox(height: 8),
        if (extractionState != null || isSaving)
          ExtractionStatusWidget(
            extractionState:
                extractionState ??
                ExtractionResult.inProgress(message: 'Saving images...'),
            isExtracting: extractionState?.isInProgress ?? false,
            isSaving: isSaving,
          ),
        if (extractionState != null || isSaving) const SizedBox(height: 8),
      ],
    );
  }

  /// Single-line header: book title only; the actions live in the bottom bar.
  Widget _buildCollapsedHeader(BuildContext context) {
    final epubBook = selectedEpub!;
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      key: HomeScreen.bookInfoCollapsedKey,
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(Icons.menu_book, color: colorScheme.primary, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              epubBook.title,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// Phone bottom bar — the only phone source of Select / Extract / Save.
class _PhoneActionBar extends ConsumerWidget {
  const _PhoneActionBar({
    required this.selectedEpub,
    required this.extractionState,
    required this.isSaving,
  });

  final BookModel? selectedEpub;
  final ExtractionResult? extractionState;
  final bool isSaving;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(epubProvider.notifier);
    final hasBook = selectedEpub != null;
    final canExtract =
        extractionState == null || !extractionState!.isInProgress;
    final succeeded = extractionState?.isSuccess == true;
    final canSave =
        succeeded &&
        !isSaving &&
        extractionState?.images != null &&
        extractionState!.images!.isNotEmpty;

    final Widget primary;
    if (!hasBook) {
      primary = FilledButton.icon(
        icon: const Icon(Icons.file_open),
        label: const Text('Select EPUB', overflow: TextOverflow.ellipsis),
        onPressed: () => notifier.selectEpub(),
      );
    } else if (succeeded) {
      primary = FilledButton.icon(
        icon: const Icon(Icons.save_alt),
        label: const Text('Save All', overflow: TextOverflow.ellipsis),
        onPressed: canSave ? () => HomeScreen._onSaveAll(context, ref) : null,
      );
    } else {
      primary = FilledButton.icon(
        icon: const Icon(Icons.image_search),
        label: const Text('Extract Images', overflow: TextOverflow.ellipsis),
        onPressed: canExtract ? () => notifier.extractImages() : null,
      );
    }

    return BottomAppBar(
      height: 80,
      child: Row(
        children: [
          if (hasBook)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Change EPUB',
              onPressed: () => notifier.selectEpub(),
            ),
          if (hasBook && succeeded)
            IconButton(
              icon: const Icon(Icons.image_search),
              tooltip: 'Extract Images',
              onPressed: canExtract ? () => notifier.extractImages() : null,
            ),
          const _ThemeModeButton(),
          Expanded(
            child: Align(alignment: Alignment.centerRight, child: primary),
          ),
        ],
      ),
    );
  }
}

class _ThemeModeButton extends ConsumerWidget {
  const _ThemeModeButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final hasAbout = ref.watch(cutoutNeedsConsentProvider).value ?? false;
    return PopupMenuButton<ThemeMode>(
      icon: Icon(_iconFor(themeMode)),
      tooltip: 'Theme',
      onSelected: (mode) =>
          ref.read(themeModeProvider.notifier).setThemeMode(mode),
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: ThemeMode.light,
          child: _MenuOption(icon: Icons.light_mode, label: 'Light'),
        ),
        const PopupMenuItem(
          value: ThemeMode.dark,
          child: _MenuOption(icon: Icons.dark_mode, label: 'Dark'),
        ),
        const PopupMenuItem(
          value: ThemeMode.system,
          child: _MenuOption(icon: Icons.brightness_auto, label: 'System'),
        ),
        if (hasAbout) ...[
          const PopupMenuDivider(),
          PopupMenuItem(
            onTap: () => _openAbout(context, ref),
            child: const _MenuOption(
              icon: Icons.info_outline,
              label: 'About cutout',
            ),
          ),
        ],
      ],
    );
  }

  void _openAbout(BuildContext context, WidgetRef ref) {
    // Another layout may have taken this button away under the open menu.
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    unawaited(
      showCutoutAbout(
        context,
        engine: ref.read(segmentationEngineProvider),
        say: (message, {required isError}) => messenger.showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: isError ? Colors.red : null,
          ),
        ),
      ),
    );
  }

  IconData _iconFor(ThemeMode mode) => switch (mode) {
    ThemeMode.light => Icons.light_mode,
    ThemeMode.dark => Icons.dark_mode,
    ThemeMode.system => Icons.brightness_auto,
  };
}

class _MenuOption extends StatelessWidget {
  const _MenuOption({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [Icon(icon, size: 18), const SizedBox(width: 12), Text(label)],
    );
  }
}

String _images(int n) => n == 1 ? '1 image' : '$n images';
