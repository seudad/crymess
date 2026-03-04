import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/ws_client.dart';

class CallsScreen extends StatefulWidget {
  const CallsScreen({
    super.key,
    required this.api,
    required this.ws,
    required this.currentUserID,
  });

  final ApiClient api;
  final WSClient ws;
  final int currentUserID;

  @override
  State<CallsScreen> createState() => _CallsScreenState();
}

class _CallsScreenState extends State<CallsScreen> {
  final List<_CallHistoryItem> _callHistory = [];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Calls'),
        centerTitle: false,
      ),
      body: _callHistory.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.call_outlined,
                    size: 64,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'No calls yet',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Start a call from a chat',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                    ),
                  ),
                ],
              ),
            )
          : ListView.builder(
              itemCount: _callHistory.length,
              itemBuilder: (context, index) {
                final call = _callHistory[index];
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                    child: Text(
                      call.peerName[0].toUpperCase(),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  title: Text(call.peerName),
                  subtitle: Row(
                    children: [
                      Icon(
                        call.isOutgoing ? Icons.call_made : Icons.call_received,
                        size: 14,
                        color: call.isMissed
                            ? Colors.red
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        call.isMissed
                            ? 'Missed'
                            : call.isVideo
                                ? 'Video call'
                                : 'Voice call',
                        style: TextStyle(
                          color: call.isMissed
                              ? Colors.red
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  trailing: IconButton(
                    icon: Icon(
                      call.isVideo ? Icons.videocam : Icons.call,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Starting call...')),
                      );
                    },
                  ),
                );
              },
            ),
    );
  }
}

class _CallHistoryItem {
  final String peerName;
  final int peerId;
  final bool isOutgoing;
  final bool isMissed;
  final bool isVideo;
  final DateTime timestamp;

  _CallHistoryItem({
    required this.peerName,
    required this.peerId,
    required this.isOutgoing,
    required this.isMissed,
    required this.isVideo,
    required this.timestamp,
  });
}
