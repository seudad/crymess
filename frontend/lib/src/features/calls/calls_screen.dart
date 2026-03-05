import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api_client.dart';
import '../../core/webrtc_service.dart';
import '../../widgets/user_avatar.dart';
import '../../l10n/app_localizations.dart';

class CallsScreen extends StatefulWidget {
  const CallsScreen({
    super.key,
    required this.api,
    required this.webrtc,
    required this.currentUserID,
  });

  final ApiClient api;
  final WebRTCService webrtc;
  final int currentUserID;

  @override
  State<CallsScreen> createState() => _CallsScreenState();
}

class _CallsScreenState extends State<CallsScreen> {
  List<Map<String, dynamic>> _callHistory = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadCallHistory();
  }

  Future<void> _loadCallHistory() async {
    try {
      final res = await widget.api.get('/api/v1/calls', auth: true);
      final items = (res['items'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      
      final userIds = <int>{};
      for (final call in items) {
        userIds.add(call['caller_id'] as int);
        userIds.add(call['callee_id'] as int);
      }
      
      if (mounted) {
        setState(() {
          _callHistory = items;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.calls),
        centerTitle: false,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _callHistory.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withAlpha(25),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.call_outlined,
                          size: 64,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        l10n.noCalls,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadCallHistory,
                  child: ListView.separated(
                    itemCount: _callHistory.length,
                    separatorBuilder: (_, __) => Divider(
                      indent: 76,
                      color: theme.dividerTheme.color,
                    ),
                    itemBuilder: (context, index) {
                      final call = _callHistory[index];
                      return _CallHistoryTile(
                        call: call,
                        currentUserID: widget.currentUserID,
                        api: widget.api,
                      );
                    },
                  ),
                ),
    );
  }
}

class _CallHistoryTile extends StatelessWidget {
  const _CallHistoryTile({
    required this.call,
    required this.currentUserID,
    required this.api,
  });

  final Map<String, dynamic> call;
  final int currentUserID;
  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    
    final callerId = call['caller_id'] as int;
    final calleeId = call['callee_id'] as int;
    final callType = call['call_type'] as String? ?? 'voice';
    final status = call['status'] as String? ?? 'missed';
    final durationSec = call['duration_sec'] as int? ?? 0;
    final startedAt = call['started_at'] as String?;
    
    final isIncoming = calleeId == currentUserID;
    final isVideo = callType == 'video';
    final isMissed = status == 'missed' || status == 'declined';
    final isCompleted = status == 'completed';
    
    final peerId = isIncoming ? callerId : calleeId;
    
    IconData typeIcon;
    Color typeColor;
    String statusText;

    if (isMissed) {
      typeIcon = isIncoming ? Icons.call_missed : Icons.call_made;
      typeColor = Colors.red;
      statusText = l10n.callMissed;
    } else if (isIncoming) {
      typeIcon = Icons.call_received;
      typeColor = Colors.green;
      statusText = isCompleted ? _formatDuration(durationSec) : l10n.incomingCall;
    } else {
      typeIcon = Icons.call_made;
      typeColor = Colors.blue;
      statusText = isCompleted ? _formatDuration(durationSec) : l10n.outgoingCall;
    }

    DateTime? timestamp;
    if (startedAt != null) {
      timestamp = DateTime.tryParse(startedAt);
    }

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: UserAvatar(
        name: 'User $peerId',
        radius: 28,
        baseUrl: api.baseUrl,
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              'User $peerId',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: isMissed ? Colors.red : null,
              ),
            ),
          ),
          if (timestamp != null)
            Text(
              _formatTime(timestamp),
              style: TextStyle(
                fontSize: 13,
                color: theme.colorScheme.outline,
              ),
            ),
        ],
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          children: [
            Icon(typeIcon, size: 16, color: typeColor),
            const SizedBox(width: 4),
            Text(
              statusText,
              style: TextStyle(
                fontSize: 14,
                color: typeColor,
              ),
            ),
            if (isVideo) ...[
              const SizedBox(width: 8),
              Icon(
                Icons.videocam,
                size: 16,
                color: theme.colorScheme.outline,
              ),
            ],
          ],
        ),
      ),
      trailing: IconButton(
        icon: Icon(
          isVideo ? Icons.videocam_outlined : Icons.call_outlined,
          color: theme.colorScheme.primary,
        ),
        onPressed: () {
          // TODO: Start call to this user
        },
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);

    if (diff.inDays == 0) {
      return DateFormat.Hm().format(dt);
    } else if (diff.inDays < 7) {
      return DateFormat.E().format(dt);
    } else {
      return DateFormat.MMMd().format(dt);
    }
  }

  String _formatDuration(int seconds) {
    final d = Duration(seconds: seconds);
    if (d.inHours > 0) {
      return '${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    }
    return '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
  }
}
