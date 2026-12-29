import 'package:flutter/material.dart';

import '../models/cutout_selection.dart';

/// The controls of a cutout, over the viewer's bottom bars.
class CutoutPanel extends StatelessWidget {
  const CutoutPanel({
    super.key,
    required this.analysing,
    required this.mode,
    required this.area,
    required this.onMode,
    required this.onArea,
    required this.onAreaEnd,
    required this.onUndo,
    required this.onRedo,
    required this.onInvert,
    required this.onClose,
    required this.onSave,
    this.onAbout,
    this.minHeight = 0,
  });

  /// Whether the object is still looked for: only Close and About work.
  final bool analysing;

  /// What the next tap on the picture does.
  final PointMode mode;

  final double area;

  final ValueChanged<PointMode> onMode;
  final ValueChanged<double> onArea;

  /// Called once when a drag of the Area slider ends.
  final ValueChanged<double> onAreaEnd;

  /// Null while there is nothing to take back.
  final VoidCallback? onUndo;

  /// Null while there is nothing to bring back.
  final VoidCallback? onRedo;

  /// Swaps what is kept and what is left out; null while that cannot be done.
  final VoidCallback? onInvert;

  final VoidCallback onClose;

  /// Tells what the cutout sends; null where it sends nothing.
  final VoidCallback? onAbout;

  /// Null while there is nothing to save.
  final VoidCallback? onSave;

  /// The height of what lies below, which the panel covers.
  final double minHeight;

  /// From this width on, the controls share one row.
  static const double _oneRowWidth = 648;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainer,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
        child: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (constraints.maxWidth >= _oneRowWidth)
                  _oneRow(cs)
                else
                  ..._twoRows(cs),
                _actions(cs),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _oneRow(ColorScheme cs) => Padding(
    padding: const EdgeInsets.only(left: 16, right: 8),
    child: Row(
      children: [
        _modes(),
        const SizedBox(width: 24),
        Expanded(child: _areaRow(cs)),
        const SizedBox(width: 24),
        _invert(cs),
        _undo(cs),
        _redo(cs),
      ],
    ),
  );

  List<Widget> _twoRows(ColorScheme cs) => [
    Padding(
      padding: const EdgeInsets.only(left: 16, top: 12, right: 8),
      child: Row(
        children: [
          Expanded(
            child: Align(alignment: Alignment.centerLeft, child: _modes()),
          ),
          _undo(cs),
          _redo(cs),
        ],
      ),
    ),
    Padding(
      padding: const EdgeInsets.only(left: 16, top: 6, right: 8, bottom: 6),
      child: Row(
        children: [
          Expanded(child: _areaRow(cs)),
          _invert(cs),
        ],
      ),
    ),
  ];

  Widget _modes() => ConstrainedBox(
    constraints: const BoxConstraints(minWidth: 224),
    child: SegmentedButton<PointMode>(
      showSelectedIcon: false,
      style: const ButtonStyle(
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: WidgetStatePropertyAll(EdgeInsets.only(left: 12, right: 16)),
      ),
      segments: const [
        ButtonSegment(
          value: PointMode.include,
          icon: Icon(Icons.add_circle_outline),
          label: Text('Include'),
        ),
        ButtonSegment(
          value: PointMode.exclude,
          icon: Icon(Icons.remove_circle_outline),
          label: Text('Exclude'),
        ),
      ],
      selected: {mode},
      onSelectionChanged: analysing ? null : (s) => onMode(s.single),
    ),
  );

  Widget _areaRow(ColorScheme cs) => SizedBox(
    height: 48,
    child: MergeSemantics(
      child: Row(
        children: [
          Text(
            'Area',
            style: TextStyle(
              color: cs.onSurfaceVariant,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          Expanded(
            child: Slider(
              min: CutoutSelection.minArea,
              max: CutoutSelection.maxArea,
              value: area.clamp(
                CutoutSelection.minArea,
                CutoutSelection.maxArea,
              ),
              onChanged: analysing ? null : onArea,
              onChangeEnd: analysing ? null : onAreaEnd,
            ),
          ),
        ],
      ),
    ),
  );

  List<Widget> _about(ColorScheme cs) => [
    if (onAbout != null)
      IconButton(
        color: cs.onSurface,
        visualDensity: VisualDensity.standard,
        icon: const Icon(Icons.info_outline),
        tooltip: 'About cutout',
        onPressed: onAbout,
      ),
  ];

  Widget _invert(ColorScheme cs) => IconButton(
    color: cs.onSurface,
    visualDensity: VisualDensity.standard,
    icon: const Icon(Icons.swap_horiz),
    tooltip: 'Invert',
    onPressed: analysing ? null : onInvert,
  );

  Widget _undo(ColorScheme cs) => IconButton(
    color: cs.onSurface,
    visualDensity: VisualDensity.standard,
    icon: const Icon(Icons.undo),
    tooltip: 'Undo',
    onPressed: analysing ? null : onUndo,
  );

  Widget _redo(ColorScheme cs) => IconButton(
    color: cs.onSurface,
    visualDensity: VisualDensity.standard,
    icon: const Icon(Icons.redo),
    tooltip: 'Redo',
    onPressed: analysing ? null : onRedo,
  );

  Widget _actions(ColorScheme cs) => SizedBox(
    height: 80,
    child: Padding(
      padding: const EdgeInsets.only(left: 4, right: 8),
      child: Row(
        children: [
          IconButton(
            color: cs.onSurface,
            icon: const Icon(Icons.close),
            tooltip: 'Close',
            onPressed: onClose,
          ),
          ..._about(cs),
          const Spacer(),
          FilledButton.icon(
            icon: const Icon(Icons.save_alt, size: 18),
            label: const Text('Save'),
            onPressed: analysing ? null : onSave,
          ),
        ],
      ),
    ),
  );
}
