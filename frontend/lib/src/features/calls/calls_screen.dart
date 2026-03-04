import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api_client.dart';
import '../../core/webrtc_service.dart';
import '../../widgets/user_avatar.dart';

class CallsScreen extends StatefulWidget {
  const CallsScreen({
    super.key,
    required this.api,
    required this.webrtc,
  });

  final ApiClient api;
  final WebRTCService webrtc;

  @override
  State<CallsScreen> createState() => _CallsScreenState();
}

class _CallsScreenState extends State<CallsScreen> {
  final List<_CallHistoryItem> _callHistory = [];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Calls'),
        centerTitle: false,
        actions: [
          IconButton(
            icon: const Icon(Icons.add_call),
            onPressed: () {
              // TODO: Start new call
            },
          ),
        ],
      ),
      body: _callHistory.isEmpty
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
                    'No calls yet',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Your call history will appear here',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.outline,
                    ),
                  ),
                ],
              ),
            )
          : ListView.separated(
              itemCount: _callHistory.length,
              separatorBuilder: (_, __) => Divider(
                indent: 76,
                color: theme.dividerTheme.color,
              ),
              itemBuilder: (context, index) {
                final call = _callHistory[index];
                return _CallHistoryTile(call: call);
              },
            ),
    );
  }
}

class _CallHistoryItem {
  final String peerName;
  final String? peerAvatarUrl;
  final DateTime timestamp;
  final bool isVideo;
  final bool isIncoming;
  final bool isMissed;
  final Duration? duration;

  _CallHistoryItem({
    required this.peerName,
    this.peerAvatarUrl,
    required this.timestamp,
    required this.isVideo,
    required this.isIncoming,
    required this.isMissed,
    this.duration,
  });
}

class _CallHistoryTile extends StatelessWidget {
  const _CallHistoryTile({required this.call});

  final _CallHistoryItem call;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    
    IconData typeIcon;
    Color typeColor;
    String statusText;

    if (call.isMissed) {
      typeIcon = call.isIncoming ? Icons.call_missed : Icons.call_made;
      typeColor = Colors.red;
      statusText = 'Missed';
    } else if (call.isIncoming) {
      typeIcon = Icons.call_received;
      typeColor = Colors.green;
      statusText = call.duration != null ? _formatDuration(call.duration!) : 'Incoming';
    } else {
      typeIcon = Icons.call_made;
      typeColor = Colors.blue;
      statusText = call.duration != null ? _formatDuration(call.duration!) : 'Outgoing';
    }

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: UserAvatar(
        name: call.peerName,
        avatarUrl: call.peerAvatarUrl,
        radius: 28,
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              call.peerName,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: call.isMissed ? Colors.red : null,
              ),
            ),
          ),
          Text(
            _formatTime(call.timestamp),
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
            if (call.isVideo) ...[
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
          call.isVideo ? Icons.videocam_outlined : Icons.call_outlined,
          color: theme.colorScheme.primary,
        ),
        onPressed: () {
          // TODO: Start call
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

  String _formatDuration(Duration d) {
    if (d.inHours > 0) {
      return '${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    }
    return '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
  }
}
