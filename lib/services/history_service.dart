import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/history_item.dart';
import 'error_log.dart';
import 'pro_service.dart';

/// Persists scan/generate history locally (SharedPreferences-backed).
/// No network calls — everything stays on-device, matching the app's
/// offline-first / no-data-collected Play Store Data Safety declaration.
///
/// Every read-modify-write goes through one queue ([_serialized]). Without
/// it, two writes started in the same frame (e.g. several codes captured by
/// batch mode) both read the same list and the last write silently erased
/// the others.
class HistoryService {
  static const _prefsKey = 'history_items_v1';

  /// Bumped after every add/delete/clear so screens (History tab) can refresh
  /// even though they stay alive inside the bottom-nav IndexedStack.
  static final ValueNotifier<int> changes = ValueNotifier(0);

  /// Bumped when a save pushed older entries out of a full free history, so
  /// the app can tell the user instead of dropping them silently. Several
  /// drops in a short time (batch scanning) are counted together; the app
  /// reads the total with [takeTrimmedCount].
  static final ValueNotifier<int> trimmed = ValueNotifier(0);
  static int _trimmedPending = 0;

  /// How many entries were dropped since the last call, then resets to 0.
  static int takeTrimmedCount() {
    final n = _trimmedPending;
    _trimmedPending = 0;
    return n;
  }

  /// How many entries [withAdded] removed to make room: the list that would
  /// exist with no cap (a repeat of an existing code replaces it, so it does
  /// not count as growth) minus what is left.
  @visibleForTesting
  static int droppedBy(List<HistoryItem> before, HistoryItem item, List<HistoryItem> after) {
    final replaces = before.any((i) => i.type == item.type && i.value == item.value);
    final uncapped = before.length + (replaces ? 0 : 1);
    final dropped = uncapped - after.length;
    return dropped < 0 ? 0 : dropped;
  }

  /// Free tier item cap — Pro removes this limit.
  /// Favorites count toward the cap but are never dropped by it: only
  /// non-favorites are removed (oldest first).
  static const int freeTierLimit = 50;

  /// The free history starts warning this many items before it is full, so
  /// nobody is surprised when the oldest entries start to drop off.
  static const int freeWarnAt = 40;

  /// How long "Got it" hides the warning for.
  static const Duration limitBannerSnooze = Duration(days: 14);
  static const _snoozeKey = 'history_limit_hidden_until_v1';

  /// Whether to show the "your free history is nearly full" notice.
  static bool limitBannerVisible({
    required bool isPro,
    required int count,
    required DateTime now,
    DateTime? hiddenUntil,
  }) {
    if (isPro || count < freeWarnAt) return false;
    return hiddenUntil == null || !now.isBefore(hiddenUntil);
  }

  /// When the notice may show again, or null if it was never dismissed.
  Future<DateTime?> loadLimitBannerSnooze() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ms = prefs.getInt(_snoozeKey);
      return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    } catch (_) {
      return null;
    }
  }

  /// Hides the notice for [limitBannerSnooze] from [now].
  Future<void> snoozeLimitBanner(DateTime now) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_snoozeKey, now.add(limitBannerSnooze).millisecondsSinceEpoch);
    } catch (_) {
      // Not saved: the notice simply shows again next time.
    }
  }

  static Future<void> _queue = Future<void>.value();

  /// Runs [action] only after every previously queued action has finished.
  /// A failed action does not block the ones after it.
  static Future<T> _serialized<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// Pure add logic (no storage), so it can be unit tested.
  ///
  /// - An existing entry with the same type and value is replaced, so
  ///   scanning the same code again moves it to the top instead of filling
  ///   the list with copies. It keeps its favorite flag.
  /// - Over the free cap, the oldest NON-favorite entries are dropped. The
  ///   entry being added is never dropped.
  @visibleForTesting
  static List<HistoryItem> withAdded(
    List<HistoryItem> existing,
    HistoryItem item, {
    required bool isPro,
    int limit = freeTierLimit,
  }) {
    final list = [...existing];
    var toAdd = item;

    final dup = list.indexWhere((i) => i.type == item.type && i.value == item.value);
    if (dup != -1) {
      toAdd = item.copyWith(
        favorite: list[dup].favorite,
        note: list[dup].note.isNotEmpty ? list[dup].note : item.note,
        tag: list[dup].tag.isNotEmpty ? list[dup].tag : item.tag,
      );
      list.removeAt(dup);
    }
    list.add(toAdd);

    var excess = list.length - limit;
    if (!isPro && excess > 0) {
      list.sort((a, b) => a.timestamp.compareTo(b.timestamp)); // oldest first
      final dropIds = <String>{};
      for (final i in list) {
        if (excess == 0) break;
        if (i.favorite || i.id == toAdd.id) continue;
        dropIds.add(i.id);
        excess--;
      }
      list.removeWhere((i) => dropIds.contains(i.id));
    }
    return list;
  }

  Future<List<HistoryItem>> _read() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_prefsKey) ?? const <String>[];
    final out = <HistoryItem>[];
    for (final s in raw) {
      try {
        out.add(HistoryItem.fromJson(jsonDecode(s) as Map<String, dynamic>));
      } catch (_) {
        // Skip one corrupt entry instead of losing the whole history.
      }
    }
    return out;
  }

  Future<void> _write(List<HistoryItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _prefsKey,
      items.map((i) => jsonEncode(i.toJson())).toList(),
    );
  }

  Future<List<HistoryItem>> getAll() async {
    try {
      return await _serialized(() async {
        final items = await _read();
        // Newest first
        items.sort((a, b) => b.timestamp.compareTo(a.timestamp));
        return items;
      });
    } catch (error, stack) {
      // Reading only: show an empty list instead of an error screen. Nothing
      // is written, so the saved history is left untouched.
      ErrorLog.record(error, stack, source: 'history');
      return <HistoryItem>[];
    }
  }

  /// Saving to history must never get in the way of scanning, so a failure is
  /// recorded in the local error log instead of being thrown at the caller.
  Future<void> add(HistoryItem item) async {
    try {
      await _serialized(() async {
        final items = await _read();
        final updated = withAdded(items, item, isPro: ProService.isPro.value);
        await _write(updated);
        final dropped = droppedBy(items, item, updated);
        if (dropped > 0) {
          _trimmedPending += dropped;
          trimmed.value++;
        }
        changes.value++;
      });
    } catch (error, stack) {
      ErrorLog.record(error, stack, source: 'history');
    }
  }

  Future<void> setFavorite(String id, bool favorite) {
    return _serialized(() async {
      final items = await _read();
      final updated = [
        for (final i in items) i.id == id ? i.copyWith(favorite: favorite) : i,
      ];
      await _write(updated);
      changes.value++;
    });
  }

  Future<void> setNote(String id, String note) {
    return _serialized(() async {
      final items = await _read();
      final updated = [
        for (final i in items) i.id == id ? i.copyWith(note: note) : i,
      ];
      await _write(updated);
      changes.value++;
    });
  }

  Future<void> setTag(String id, String tag) {
    final clean = HistoryItem.cleanTag(tag);
    return _serialized(() async {
      final items = await _read();
      final updated = [
        for (final i in items) i.id == id ? i.copyWith(tag: clean) : i,
      ];
      await _write(updated);
      changes.value++;
    });
  }

  /// Adds items from a backup. An item already in the history (same type and
  /// value) is skipped. Oldest first, so the free-tier cap keeps the newest.
  Future<({int added, int duplicates})> restore(List<HistoryItem> incoming) {
    return _serialized(() async {
      var list = await _read();
      final sorted = [...incoming]..sort((a, b) => a.timestamp.compareTo(b.timestamp));
      final newKeys = <String>[];
      var duplicates = 0;
      for (var item in sorted) {
        if (list.any((e) => e.type == item.type && e.value == item.value)) {
          duplicates++;
          continue;
        }
        if (list.any((e) => e.id == item.id)) {
          item = HistoryItem(
            id: '${item.id}-r',
            type: item.type,
            value: item.value,
            timestamp: item.timestamp,
            favorite: item.favorite,
            note: item.note,
            tag: item.tag,
          );
        }
        list = withAdded(list, item, isPro: ProService.isPro.value);
        newKeys.add('${item.type}\u0000${item.value}');
      }
      final kept = {for (final e in list) '${e.type}\u0000${e.value}'};
      await _write(list);
      changes.value++;
      return (added: newKeys.where(kept.contains).length, duplicates: duplicates);
    });
  }

  Future<void> delete(String id) {
    return _serialized(() async {
      final items = await _read();
      await _write(items.where((i) => i.id != id).toList());
      changes.value++;
    });
  }

  Future<void> clear() {
    return _serialized(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefsKey);
      changes.value++;
    });
  }
}
