import '../utils/history_backup.dart';
import 'history_service.dart';
import 'share_service.dart';

/// Shares the whole history as backup text (the same text Settings > Back up
/// history makes). Returns false when there is nothing to back up.
Future<bool> shareHistoryBackup() async {
  final items = await HistoryService().getAll();
  if (items.isEmpty) return false;
  await ShareService.text(HistoryBackup.encode(items));
  return true;
}
