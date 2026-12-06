import 'package:flutter/material.dart';
import 'supabase_service.dart';
import 'package:app_badge_plus/app_badge_plus.dart';

class NotificationService extends ChangeNotifier {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  bool _hasUnread = false;

  bool get hasUnread => _hasUnread;

  Future<void> refresh() async {
    final count = await SupabaseService.getUnreadNotificationCount();

    final unread = count > 0;
    if (_hasUnread != unread) {
      _hasUnread = unread;
      notifyListeners();
    }

    print('Setting badge to: $count');
    await AppBadgePlus.updateBadge(count);
  }
}