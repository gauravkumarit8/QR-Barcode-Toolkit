import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../l10n/app_strings.dart';
import '../models/history_item.dart';
import '../services/ad_pacing.dart';
import '../services/export_service.dart';
import '../services/history_backup_share.dart';
import '../services/review_prompt.dart';
import '../services/share_service.dart';
import '../services/history_service.dart';
import '../services/pro_service.dart';
import '../utils/history_rows.dart';
import '../utils/csv_builder.dart';
import '../utils/scan_content.dart';
import '../widgets/native_ad_tile.dart';
import '../widgets/pro_gate.dart';
import '../widgets/safety_dialogs.dart';
import 'settings_screen.dart';

class HistoryScreen extends StatefulWidget {
  final ValueChanged<String> onRegenerate;

  const HistoryScreen({super.key, required this.onRegenerate});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final _historyService = HistoryService();
  final _searchController = TextEditingController();

  List<HistoryItem>? _items; // null until first load
  String _query = '';
  bool _favoritesOnly = false;
  DateTime? _bannerHiddenUntil;

  /// Show only items with this label (null: no label filter).
  String? _tagFilter;

  @override
  void initState() {
    super.initState();
    _load();
    HistoryService.changes.addListener(_load);
    _loadBannerSnooze();
  }

  Future<void> _loadBannerSnooze() async {
    final until = await _historyService.loadLimitBannerSnooze();
    if (!mounted) return;
    setState(() => _bannerHiddenUntil = until);
  }

  Future<void> _dismissLimitBanner() async {
    final now = DateTime.now();
    setState(() => _bannerHiddenUntil = now.add(HistoryService.limitBannerSnooze));
    await _historyService.snoozeLimitBanner(now);
  }

  @override
  void dispose() {
    HistoryService.changes.removeListener(_load);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final items = await _historyService.getAll();
    if (!mounted) return;
    setState(() => _items = items);
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _delete(String id) async {
    // Remove from the visible list synchronously: a swiped Dismissible must
    // be gone from the tree by the end of the frame or Flutter asserts.
    setState(() => _items?.removeWhere((i) => i.id == id));
    await _historyService.delete(id);
  }

  /// Deletes, then offers Undo. Undo re-adds the same item (same id, time and
  /// favorite flag), so it returns to its old position in the list.
  Future<void> _deleteWithUndo(HistoryItem item) async {
    final s = AppStrings.of(context);
    await _delete(item.id); // setState inside runs synchronously (see _delete)
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(s.t('history.deleted')),
          action: SnackBarAction(
            label: s.t('common.undo'),
            onPressed: () => _historyService.add(item),
          ),
        ),
      );
  }

  Future<void> _toggleFavorite(HistoryItem item) async {
    // Optimistic local update so the star flips instantly; the service call
    // below persists it and HistoryService.changes will reconcile anyway.
    setState(() {
      final idx = _items?.indexWhere((i) => i.id == item.id) ?? -1;
      if (idx != -1) _items![idx] = item.copyWith(favorite: !item.favorite);
    });
    await _historyService.setFavorite(item.id, !item.favorite);
  }

  /// Exports the items currently shown (respecting search / favorites filter).
  Future<void> _exportCsv(List<HistoryItem> items) async {
    final s = AppStrings.of(context);
    if (items.isEmpty) {
      _snack(s.t('history.nothingToExport'));
      return;
    }
    if (!await unlockOrWatchAd(context, feature: s.t('feature.csv'))) return;
    if (!mounted) return;
    final rows = [
      for (final i in items)
        [
          i.timestamp.toIso8601String(),
          i.type == 'scan' ? 'scanned' : 'generated',
          ScanContent.parse(i.value).kind.name,
          i.value,
          i.favorite ? 'yes' : 'no',
          i.note,
          i.tag,
        ],
    ];
    final csv = CsvBuilder.build(
      const ['date_time', 'source', 'type', 'value', 'favorite', 'note', 'label'],
      rows,
    );
    try {
      await ExportService.shareCsv(csv, baseName: 'qr-toolkit-history');
      ReviewPrompt.recordPositiveAction();
    } catch (_) {
      _snack(s.t('history.csvFailed'));
    }
  }

  void _openDetail(HistoryItem item) {
    // The sheet keeps its own copy of the item so the star flips immediately;
    // the list behind it is updated by _toggleFavorite.
    var current = item;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => _DetailSheet(
          item: current,
          onDelete: () {
            Navigator.pop(context);
            _deleteWithUndo(current);
          },
          onRegenerate: () {
            Navigator.pop(context);
            widget.onRegenerate(current.value);
          },
          onEditNote: () async {
            final text = await _askNote(context, current.note);
            if (text == null) return;
            setSheetState(() => current = current.copyWith(note: text));
            _setNote(current.id, text);
          },
          onEditTag: () async {
            final tag = await _askTag(context, current.tag);
            if (tag == null) return;
            setSheetState(() => current = current.copyWith(tag: tag));
            _setTag(current.id, tag);
          },
          onToggleFavorite: () {
            final before = current;
            setSheetState(() => current = before.copyWith(favorite: !before.favorite));
            _toggleFavorite(before);
          },
        ),
      ),
    );
  }

  Future<void> _setNote(String id, String note) async {
    setState(() {
      final idx = _items?.indexWhere((i) => i.id == id) ?? -1;
      if (idx != -1) _items![idx] = _items![idx].copyWith(note: note);
    });
    await _historyService.setNote(id, note);
  }

  Future<void> _setTag(String id, String tag) async {
    final clean = HistoryItem.cleanTag(tag);
    setState(() {
      final idx = _items?.indexWhere((i) => i.id == id) ?? -1;
      if (idx != -1) _items![idx] = _items![idx].copyWith(tag: clean);
    });
    await _historyService.setTag(id, clean);
  }

  /// Asks for a label, offering the labels already in use. Returns null if
  /// cancelled, '' to remove the label.
  Future<String?> _askTag(BuildContext sheetContext, String current) {
    final existing = {
      for (final i in _items ?? const <HistoryItem>[])
        if (i.tag.isNotEmpty) i.tag,
    }.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return showDialog<String>(
      context: sheetContext,
      builder: (_) => _TagDialog(current: current, existing: existing),
    );
  }

  /// Asks for a short note. Returns null if cancelled, '' to clear the note.
  Future<String?> _askNote(BuildContext sheetContext, String current) {
    final s = AppStrings.of(sheetContext);
    final controller = TextEditingController(text: current);
    return showDialog<String>(
      context: sheetContext,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.t(current.isEmpty ? 'history.addNote' : 'history.editNote')),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 120,
          minLines: 1,
          maxLines: 2,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: s.t('history.noteHint'),
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(s.t('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(s.t('common.save')),
          ),
        ],
      ),
    );
  }

  /// Case-insensitive match on the content, or on the words "scan" /
  /// "generate" (so you can list only scanned or only generated items),
  /// plus the favorites-only filter chip.
  List<HistoryItem> _filtered(List<HistoryItem> items) {
    var result = items;
    if (_favoritesOnly) {
      result = result.where((i) => i.favorite).toList();
    }
    if (_tagFilter != null) {
      result = result.where((i) => i.tag == _tagFilter).toList();
    }
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return result;
    return result
        .where((i) =>
            i.value.toLowerCase().contains(q) ||
            i.note.toLowerCase().contains(q) ||
            i.tag.toLowerCase().contains(q) ||
            (i.type == 'scan' ? 'scanned' : 'generated').contains(q))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final all = _items;
    if (all == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (all.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(s.t('history.empty')),
        ),
      );
    }

    final tags = {
      for (final i in all)
        if (i.tag.isNotEmpty) i.tag,
    }.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    // The last item with a label may have lost it (edited or deleted).
    if (_tagFilter != null && !tags.contains(_tagFilter)) _tagFilter = null;

    final items = _filtered(all);
    final showAds = !ProService.isPro.value && AdPacing.passiveAdsAllowed;
    final rows = HistoryRows.build(
      items,
      now: DateTime.now(),
      showAds: showAds,
      labels: DayLabels(
        today: s.t('date.today'),
        yesterday: s.t('date.yesterday'),
        weekdays: s.t('date.weekdays').split('|'),
        months: s.t('date.months').split('|'),
      ),
    );

    return Column(
      children: [
        if (HistoryService.limitBannerVisible(
          isPro: ProService.isPro.value,
          count: all.length,
          now: DateTime.now(),
          hiddenUntil: _bannerHiddenUntil,
        ))
          _LimitBanner(
            count: all.length,
            onBackup: shareHistoryBackup,
            onPro: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
            onDismiss: _dismissLimitBanner,
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            controller: _searchController,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: s.t('history.searchHint'),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: s.t('history.clearSearch'),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                    ),
              border: const OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(28)),
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 0),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
          child: Row(
            children: [
              // The filter chips scroll sideways, so many labels still fit.
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ChoiceChip(
                        label: Text(s.t('history.filterAll')),
                        selected: !_favoritesOnly && _tagFilter == null,
                        onSelected: (_) => setState(() {
                          _favoritesOnly = false;
                          _tagFilter = null;
                        }),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        avatar: const Icon(Icons.star, size: 16),
                        label: Text(s.t('history.filterFavorites')),
                        selected: _favoritesOnly,
                        onSelected: (_) => setState(() {
                          _favoritesOnly = true;
                          _tagFilter = null;
                        }),
                      ),
                      for (final tag in tags) ...[
                        const SizedBox(width: 8),
                        ChoiceChip(
                          avatar: const Icon(Icons.label_outline, size: 16),
                          label: Text(tag),
                          selected: _tagFilter == tag,
                          onSelected: (_) => setState(() {
                            _tagFilter = tag;
                            _favoritesOnly = false;
                          }),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.ios_share_outlined),
                tooltip: ProService.isPro.value
                    ? s.t('history.exportCsv')
                    : s.t('history.exportCsvPro'),
                onPressed: () => _exportCsv(items),
              ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_favoritesOnly && _query.isEmpty
                        ? s.t('history.noFavorites')
                        : s.t('history.noMatches', {'query': _query.trim()})),
                  ),
                )
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, index) {
                    final row = rows[index];
                    // A native ad between items for free users (see HistoryRows).
                    if (row.kind == HistoryRowKind.ad) {
                      return NativeAdTile(key: ValueKey('native-ad-$index'));
                    }
                    if (row.kind == HistoryRowKind.header) {
                      return _DayHeader(label: row.label!);
                    }
                    final item = items[row.itemIndex!];
                    return Dismissible(
                      key: ValueKey(item.id),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        color: Theme.of(context).colorScheme.errorContainer,
                        alignment: AlignmentDirectional.centerEnd,
                        padding: const EdgeInsetsDirectional.only(end: 20),
                        child: const Icon(Icons.delete_outline),
                      ),
                      onDismissed: (_) => _deleteWithUndo(item),
                      child: ListTile(
                        leading: Icon(item.type == 'scan'
                            ? Icons.qr_code_scanner
                            : Icons.qr_code_2),
                        title: Text(item.value,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          [
                            _formatTimestamp(item.timestamp, s),
                            if (item.tag.isNotEmpty) item.tag,
                            if (item.note.isNotEmpty) item.note,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: IconButton(
                          icon: Icon(
                            item.favorite ? Icons.star : Icons.star_border,
                            color: item.favorite ? Colors.amber : null,
                          ),
                          tooltip: item.favorite
                              ? s.t('history.removeFavorite')
                              : s.t('history.addFavorite'),
                          onPressed: () => _toggleFavorite(item),
                        ),
                        onTap: () => _openDetail(item),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  String _formatTimestamp(DateTime dt, AppStrings s) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return s.t('history.justNow');
    if (diff.inHours < 1) return s.t('history.minutesAgo', {'n': diff.inMinutes});
    if (diff.inDays < 1) return s.t('history.hoursAgo', {'n': diff.inHours});
    if (diff.inDays < 7) return s.t('history.daysAgo', {'n': diff.inDays});
    return '${dt.day}/${dt.month}/${dt.year}';
  }
}

/// The "Today" / "Yesterday" / date heading above a group of items.
class _DayHeader extends StatelessWidget {
  final String label;

  const _DayHeader({required this.label});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.outline,
              ),
        ),
      ),
    );
  }
}

class _DetailSheet extends StatelessWidget {
  final HistoryItem item;
  final VoidCallback onDelete;
  final VoidCallback onRegenerate;
  final VoidCallback onToggleFavorite;
  final VoidCallback onEditNote;
  final VoidCallback onEditTag;

  const _DetailSheet({
    required this.item,
    required this.onDelete,
    required this.onRegenerate,
    required this.onToggleFavorite,
    required this.onEditNote,
    required this.onEditTag,
  });

  bool get _isUrl {
    final uri = Uri.tryParse(item.value);
    return uri != null && uri.hasScheme && (uri.scheme == 'http' || uri.scheme == 'https');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: SelectableText(item.value)),
              IconButton(
                icon: Icon(
                  item.favorite ? Icons.star : Icons.star_border,
                  color: item.favorite ? Colors.amber : null,
                ),
                tooltip: item.favorite
                    ? s.t('history.removeFavorite')
                    : s.t('history.addFavorite'),
                onPressed: onToggleFavorite,
              ),
            ],
          ),
          if (item.tag.isNotEmpty) ...[
            const SizedBox(height: 4),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Chip(
                avatar: const Icon(Icons.label_outline, size: 16),
                label: Text(item.tag),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
          if (item.note.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(item.note, style: Theme.of(context).textTheme.bodyMedium),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.edit_note),
                label: Text(s.t(item.note.isEmpty ? 'history.addNote' : 'history.editNote')),
                onPressed: onEditNote,
              ),
              TextButton.icon(
                icon: const Icon(Icons.label_outline),
                label: Text(s.t(item.tag.isEmpty ? 'history.addLabel' : 'history.editLabel')),
                onPressed: onEditTag,
              ),
              TextButton.icon(
                icon: const Icon(Icons.copy_outlined),
                label: Text(s.t('common.copy')),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: item.value));
                  if (context.mounted) Navigator.pop(context);
                },
              ),
              if (_isUrl)
                TextButton.icon(
                  icon: const Icon(Icons.open_in_new),
                  label: Text(s.t('common.open')),
                  onPressed: () {
                    final uri = Uri.tryParse(item.value);
                    if (uri != null) openLinkSafely(context, uri);
                  },
                ),
              TextButton.icon(
                icon: const Icon(Icons.share_outlined),
                label: Text(s.t('common.share')),
                onPressed: () => ShareService.text(item.value),
              ),
              TextButton.icon(
                icon: const Icon(Icons.refresh),
                label: Text(s.t('history.regenerate')),
                onPressed: onRegenerate,
              ),
              TextButton.icon(
                icon: const Icon(Icons.delete_outline, color: Colors.red),
                label: Text(s.t('common.delete'), style: const TextStyle(color: Colors.red)),
                onPressed: onDelete,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Tells a free user that the history holds only the latest items, before the
/// oldest ones start to drop off, and offers the two ways to avoid losing
/// them: a text backup, or Pro.
class _LimitBanner extends StatelessWidget {
  final int count;
  final VoidCallback onBackup;
  final VoidCallback onPro;
  final VoidCallback onDismiss;

  const _LimitBanner({
    required this.count,
    required this.onBackup,
    required this.onPro,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 4),
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.t('history.limitBanner', {
                'limit': HistoryService.freeTierLimit,
                'count': count,
              }),
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: scheme.onSecondaryContainer),
            ),
            Wrap(
              children: [
                TextButton(onPressed: onBackup, child: Text(s.t('settings.backup'))),
                TextButton(onPressed: onPro, child: Text(s.t('pro.seePro'))),
                TextButton(onPressed: onDismiss, child: Text(s.t('common.gotIt'))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for a label: a text field plus the labels already in use, which can
/// be tapped to reuse them. Closes with the new label, '' to remove the label,
/// or null when cancelled.
class _TagDialog extends StatefulWidget {
  final String current;
  final List<String> existing;

  const _TagDialog({required this.current, required this.existing});

  @override
  State<_TagDialog> createState() => _TagDialogState();
}

class _TagDialogState extends State<_TagDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return AlertDialog(
      title: Text(s.t('history.labelTitle')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              maxLength: HistoryItem.maxTagLength,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: s.t('history.labelHint'),
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (v) => Navigator.pop(context, HistoryItem.cleanTag(v)),
            ),
            if (widget.existing.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(s.t('history.labelSuggestions'), style: Theme.of(context).textTheme.labelMedium),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final tag in widget.existing)
                    ActionChip(
                      label: Text(tag),
                      onPressed: () => setState(() {
                        _controller.text = tag;
                        _controller.selection = TextSelection.collapsed(offset: tag.length);
                      }),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s.t('common.cancel')),
        ),
        if (widget.current.isNotEmpty)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: Text(s.t('history.labelRemove')),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(context, HistoryItem.cleanTag(_controller.text)),
          child: Text(s.t('common.save')),
        ),
      ],
    );
  }
}

