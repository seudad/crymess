import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

class OnlineIndicator extends StatelessWidget {
  const OnlineIndicator({
    super.key,
    required this.isOnline,
    this.lastSeenAt,
    this.showText = true,
    this.size = 10,
  });

  final bool isOnline;
  final DateTime? lastSeenAt;
  final bool showText;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (showText) {
      return Text(
        _getStatusText(context),
        style: TextStyle(
          fontSize: 12,
          color: isOnline ? Colors.green : Colors.grey,
        ),
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isOnline ? Colors.green : Colors.grey,
        border: Border.all(
          color: Theme.of(context).scaffoldBackgroundColor,
          width: 1.5,
        ),
      ),
    );
  }

  String _getStatusText(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    if (isOnline) {
      return l10n.online;
    }

    if (lastSeenAt == null) {
      return l10n.offline;
    }

    final now = DateTime.now();
    final diff = now.difference(lastSeenAt!);

    if (diff.inMinutes < 1) {
      return l10n.lastSeenRecently;
    }

    if (diff.inHours < 1) {
      return '${l10n.lastSeen} ${diff.inMinutes} ${l10n.minutesAgo}';
    }

    final isToday = now.day == lastSeenAt!.day &&
        now.month == lastSeenAt!.month &&
        now.year == lastSeenAt!.year;

    final yesterday = now.subtract(const Duration(days: 1));
    final isYesterday = yesterday.day == lastSeenAt!.day &&
        yesterday.month == lastSeenAt!.month &&
        yesterday.year == lastSeenAt!.year;

    final timeStr =
        '${lastSeenAt!.hour.toString().padLeft(2, '0')}:${lastSeenAt!.minute.toString().padLeft(2, '0')}';

    if (isToday) {
      return '${l10n.lastSeenToday} $timeStr';
    }

    if (isYesterday) {
      return '${l10n.lastSeenYesterday} $timeStr';
    }

    final dateStr =
        '${lastSeenAt!.day}.${lastSeenAt!.month.toString().padLeft(2, '0')}';
    return '${l10n.lastSeen} $dateStr';
  }
}
