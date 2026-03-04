import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/ws_client.dart';
import '../chat/chat_screen.dart';

class DialogsScreen extends StatefulWidget {
  const DialogsScreen({
    super.key,
    required this.api,
    required this.ws,
    required this.currentUserID,
    required this.currentUsername,
  });

  final ApiClient api;
  final WSClient ws;
  final int currentUserID;
  final String currentUsername;

  @override
  State<DialogsScreen> createState() => _DialogsScreenState();
}

class _DialogsScreenState extends State<DialogsScreen> {
  List<Map<String, dynamic>> _dialogs = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    widget.ws.addHandler(_onWS);
  }

  @override
  void dispose() {
    widget.ws.removeHandler(_onWS);
    super.dispose();
  }

  void _onWS(String type, Map<String, dynamic> data) {
    if (type == 'message_new') {
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final res = await widget.api.get('/api/v1/dialogs', auth: true);
      final items = (res['items'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      if (mounted) setState(() { _dialogs = items; _loading = false; });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _newDialog() async {
    final username = await _showSearchDialog();
    if (username == null || username.isEmpty) return;

    try {
      final searchRes = await widget.api.get(
        '/api/v1/users/search?q=$username',
        auth: true,
      );
      final users = (searchRes['items'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      if (users.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('User not found')),
          );
        }
        return;
      }

      final targetUser = users.first;
      final createRes = await widget.api.post(
        '/api/v1/dialogs',
        {'user_id': targetUser['id'], 'is_group': false},
        auth: true,
      );
      final dialogID = createRes['id'] as int;
      await _load();
      if (!mounted) return;
      _openChat(dialogID, targetUser['username'] as String);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e')),
        );
      }
    }
  }

  Future<String?> _showSearchDialog() async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Chat'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Enter username',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.search),
          ),
          onSubmitted: (value) => Navigator.pop(ctx, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Start Chat'),
          ),
        ],
      ),
    );
  }

  void _openChat(int dialogID, String peerName) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          api: widget.api,
          ws: widget.ws,
          dialogID: dialogID,
          peerName: peerName,
          currentUserID: widget.currentUserID,
        ),
      ),
    ).then((_) => _load());
  }

  String _dialogTitle(Map<String, dynamic> d) {
    final participants = (d['participants'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final other = participants.where(
      (p) => (p['user_id'] as int) != widget.currentUserID,
    );
    if (other.isNotEmpty) return other.first['username'] as String;
    return 'Dialog #${d['id']}';
  }

  String _lastMessagePreview(Map<String, dynamic> d) {
    final last = d['last_message'] as Map<String, dynamic>?;
    if (last == null) return 'No messages yet';
    final ct = last['ciphertext'] as String? ?? '';
    if (ct.length > 40) return '${ct.substring(0, 40)}...';
    return ct;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chats'),
        centerTitle: false,
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_square),
            tooltip: 'New Chat',
            onPressed: _newDialog,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _dialogs.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.chat_bubble_outline,
                        size: 64,
                        color: Theme.of(context).colorScheme.outline,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'No chats yet',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: _newDialog,
                        icon: const Icon(Icons.add),
                        label: const Text('Start a Chat'),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.builder(
                    itemCount: _dialogs.length,
                    itemBuilder: (context, index) {
                      final d = _dialogs[index];
                      final title = _dialogTitle(d);
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                          child: Text(
                            title[0].toUpperCase(),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
                        subtitle: Text(
                          _lastMessagePreview(d),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                        onTap: () => _openChat(d['id'] as int, title),
                      );
                    },
                  ),
                ),
    );
  }
}
