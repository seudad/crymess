import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/auth_storage.dart';
import '../../core/ws_client.dart';
import '../../core/webrtc_service.dart';
import '../../core/notification_service.dart';
import '../../widgets/user_avatar.dart';
import '../../l10n/app_localizations.dart';
import '../dialogs/dialogs_screen.dart';
import '../calls/calls_screen.dart';
import '../calls/call_screen.dart';
import '../settings/settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.api,
    required this.ws,
    required this.storage,
    required this.currentUserID,
    required this.currentUsername,
    required this.onLogout,
  });

  final ApiClient api;
  final WSClient ws;
  final AuthStorage storage;
  final int currentUserID;
  final String currentUsername;
  final VoidCallback onLogout;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  late final WebRTCService _webrtc;
  StreamSubscription<Map<String, dynamic>>? _incomingCallSub;
  StreamSubscription<CallState>? _callStateSub;

  @override
  void initState() {
    super.initState();
    _webrtc = WebRTCService(widget.ws);
    _webrtc.init();

    _incomingCallSub = _webrtc.incomingCall.listen(_onIncomingCall);

    // Listen for new messages to show notifications
    widget.ws.addHandler(_onWSMessage);
  }

  @override
  void dispose() {
    _incomingCallSub?.cancel();
    _callStateSub?.cancel();
    widget.ws.removeHandler(_onWSMessage);
    _webrtc.dispose();
    super.dispose();
  }

  void _onWSMessage(String type, Map<String, dynamic> data) {
    if (type == 'message_new') {
      final senderId = data['sender_id'] as int?;
      if (senderId != null && senderId != widget.currentUserID) {
        final msgType = data['message_type'] as String? ?? 'text';
        String preview;
        switch (msgType) {
          case 'image':
            preview = 'Sent a photo';
            break;
          case 'video':
            preview = 'Sent a video';
            break;
          case 'audio':
            preview = 'Sent a voice message';
            break;
          case 'file':
            preview = 'Sent a file';
            break;
          default:
            final ct = data['ciphertext'] as String? ?? '';
            preview = ct.length > 60 ? '${ct.substring(0, 60)}...' : ct;
        }

        NotificationService().showMessageNotification(
          id: data['id'] as int? ?? 0,
          senderName: 'New message',
          message: preview,
        );
      }
    }
  }

  void _onIncomingCall(Map<String, dynamic> data) {
    if (!mounted) return;

    final callerName = data['caller_name'] as String? ?? 'Unknown';
    final isVideo = data['video'] as bool? ?? false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _IncomingCallDialog(
        callerName: callerName,
        isVideo: isVideo,
        onAccept: () {
          Navigator.of(ctx).pop();
          _openCallScreen(callerName, null, isVideo, true);
          final d = _webrtc.incomingCallData;
          if (d != null) {
            _webrtc.answerCall(
              d['dialog_id'] as int,
              d['caller_id'] as int,
              d,
            );
          }
        },
        onDecline: () {
          Navigator.of(ctx).pop();
          final d = _webrtc.incomingCallData;
          if (d != null) {
            _webrtc.declineCall(
              d['dialog_id'] as int,
              d['caller_id'] as int,
            );
          }
        },
      ),
    );
  }

  void _openCallScreen(String peerName, String? peerAvatarUrl, bool isVideo, bool isIncoming) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CallScreen(
          webrtc: _webrtc,
          peerName: peerName,
          peerAvatarUrl: peerAvatarUrl,
          isVideo: isVideo,
          isIncoming: isIncoming,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width > 800;

    final screens = [
      DialogsScreen(
        api: widget.api,
        ws: widget.ws,
        currentUserID: widget.currentUserID,
        currentUsername: widget.currentUsername,
        webrtc: _webrtc,
      ),
      CallsScreen(
        api: widget.api,
        webrtc: _webrtc,
        currentUserID: widget.currentUserID,
      ),
      SettingsScreen(
        api: widget.api,
        storage: widget.storage,
        onLogout: widget.onLogout,
      ),
    ];

    if (isDesktop) {
      return _DesktopLayout(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (i) => setState(() => _selectedIndex = i),
        onLogout: widget.onLogout,
        child: screens[_selectedIndex],
      );
    }

    return _MobileLayout(
      selectedIndex: _selectedIndex,
      onDestinationSelected: (i) => setState(() => _selectedIndex = i),
      child: screens[_selectedIndex],
    );
  }
}

class _IncomingCallDialog extends StatelessWidget {
  const _IncomingCallDialog({
    required this.callerName,
    required this.isVideo,
    required this.onAccept,
    required this.onDecline,
  });

  final String callerName;
  final bool isVideo;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          UserAvatar(name: callerName, radius: 40),
          const SizedBox(height: 16),
          Text(
            callerName,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            isVideo ? 'Incoming Video Call' : 'Incoming Voice Call',
            style: TextStyle(
              fontSize: 16,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 32),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Column(
                children: [
                  FloatingActionButton(
                    heroTag: 'decline',
                    backgroundColor: Colors.red,
                    onPressed: onDecline,
                    child: const Icon(Icons.call_end, color: Colors.white),
                  ),
                  const SizedBox(height: 8),
                  const Text('Decline', style: TextStyle(fontSize: 12)),
                ],
              ),
              Column(
                children: [
                  FloatingActionButton(
                    heroTag: 'accept',
                    backgroundColor: Colors.green,
                    onPressed: onAccept,
                    child: const Icon(Icons.call, color: Colors.white),
                  ),
                  const SizedBox(height: 8),
                  const Text('Accept', style: TextStyle(fontSize: 12)),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MobileLayout extends StatelessWidget {
  const _MobileLayout({
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.child,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      body: child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: onDestinationSelected,
        elevation: 0,
        height: 65,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.chat_bubble_outline),
            selectedIcon: const Icon(Icons.chat_bubble),
            label: l10n.chats,
          ),
          NavigationDestination(
            icon: const Icon(Icons.call_outlined),
            selectedIcon: const Icon(Icons.call),
            label: l10n.calls,
          ),
          NavigationDestination(
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings),
            label: l10n.settings,
          ),
        ],
      ),
    );
  }
}

class _DesktopLayout extends StatelessWidget {
  const _DesktopLayout({
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.onLogout,
    required this.child,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onLogout;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: selectedIndex,
            onDestinationSelected: onDestinationSelected,
            labelType: NavigationRailLabelType.all,
            leading: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Icon(
                Icons.lock_outline,
                size: 32,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            trailing: Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert),
                    onSelected: (value) {
                      if (value == 'logout') onLogout();
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'logout',
                        child: Row(
                          children: [
                            const Icon(Icons.logout, size: 20),
                            const SizedBox(width: 12),
                            Text(l10n.logout),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            destinations: [
              NavigationRailDestination(
                icon: const Icon(Icons.chat_bubble_outline),
                selectedIcon: const Icon(Icons.chat_bubble),
                label: Text(l10n.chats),
              ),
              NavigationRailDestination(
                icon: const Icon(Icons.call_outlined),
                selectedIcon: const Icon(Icons.call),
                label: Text(l10n.calls),
              ),
              NavigationRailDestination(
                icon: const Icon(Icons.settings_outlined),
                selectedIcon: const Icon(Icons.settings),
                label: Text(l10n.settings),
              ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: child),
        ],
      ),
    );
  }
}
