import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api_client.dart';
import '../../core/ws_client.dart';
import '../../core/webrtc_service.dart';
import '../../widgets/user_avatar.dart';
import '../../l10n/app_localizations.dart';
import '../chat/chat_screen.dart';

class DialogsScreen extends StatefulWidget {
  const DialogsScreen({
    super.key,
    required this.api,
    required this.ws,
    required this.currentUserID,
    required this.currentUsername,
    required this.webrtc,
  });

  final ApiClient api;
  final WSClient ws;
  final int currentUserID;
  final String currentUsername;
  final WebRTCService webrtc;

  @override
  State<DialogsScreen> createState() => _DialogsScreenState();
}

class _DialogsScreenState extends State<DialogsScreen> {
  List<Map<String, dynamic>> _dialogs = [];
  bool _loading = true;
  String _searchQuery = '';
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
    widget.ws.addHandler(_onWS);
  }

  @override
  void dispose() {
    widget.ws.removeHandler(_onWS);
    _searchController.dispose();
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
      _openChat(
        dialogID,
        targetUser['username'] as String,
        targetUser['avatar_url'] as String?,
        targetUser['id'] as int,
      );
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

  void _openChat(int dialogID, String peerName, String? avatarUrl, int peerID) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          api: widget.api,
          ws: widget.ws,
          dialogID: dialogID,
          peerName: peerName,
          peerAvatarUrl: avatarUrl,
          peerID: peerID,
          currentUserID: widget.currentUserID,
          webrtc: widget.webrtc,
        ),
      ),
    ).then((_) => _load());
  }

  Map<String, dynamic>? _getPeerInfo(Map<String, dynamic> d) {
    final participants = (d['participants'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final other = participants.where(
      (p) => (p['user_id'] as int) != widget.currentUserID,
    );
    if (other.isNotEmpty) return other.first;
    return null;
  }

  String _dialogTitle(Map<String, dynamic> d) {
    final peer = _getPeerInfo(d);
    if (peer != null) return peer['username'] as String;
    return 'Dialog #${d['id']}';
  }

  String? _dialogAvatar(Map<String, dynamic> d) {
    final peer = _getPeerInfo(d);
    return peer?['avatar_url'] as String?;
  }

  int _dialogPeerID(Map<String, dynamic> d) {
    final peer = _getPeerInfo(d);
    return peer?['user_id'] as int? ?? 0;
  }

  String _lastMessagePreview(Map<String, dynamic> d) {
    final last = d['last_message'] as Map<String, dynamic>?;
    if (last == null) return 'No messages yet';
    
    final msgType = last['message_type'] as String? ?? 'text';
    if (msgType == 'image') return 'Photo';
    if (msgType == 'video') return 'Video';
    if (msgType == 'audio') return 'Voice message';
    if (msgType == 'file') return 'File';
    
    final ct = last['ciphertext'] as String? ?? '';
    if (ct.length > 40) return '${ct.substring(0, 40)}...';
    return ct;
  }

  String _formatTime(Map<String, dynamic> d) {
    final last = d['last_message'] as Map<String, dynamic>?;
    if (last == null) return '';
    
    final sentAt = last['sent_at'] as String?;
    if (sentAt == null) return '';
    
    try {
      final dt = DateTime.parse(sentAt);
      final now = DateTime.now();
      final diff = now.difference(dt);
      
      if (diff.inDays == 0) {
        return DateFormat.Hm().format(dt);
      } else if (diff.inDays < 7) {
        return DateFormat.E().format(dt);
      } else {
        return DateFormat.MMMd().format(dt);
      }
    } catch (_) {
      return '';
    }
  }

  List<Map<String, dynamic>> get _filteredDialogs {
    if (_searchQuery.isEmpty) return _dialogs;
    return _dialogs.where((d) {
      final title = _dialogTitle(d).toLowerCase();
      return title.contains(_searchQuery.toLowerCase());
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final filtered = _filteredDialogs;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.chats),
        centerTitle: false,
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () {
              showSearch(
                context: context,
                delegate: _ChatSearchDelegate(
                  dialogs: _dialogs,
                  currentUserID: widget.currentUserID,
                  onSelect: (d) {
                    final title = _dialogTitle(d);
                    final avatar = _dialogAvatar(d);
                    final peerID = _dialogPeerID(d);
                    _openChat(d['id'] as int, title, avatar, peerID);
                  },
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.edit_square),
            tooltip: l10n.newChat,
            onPressed: _newDialog,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : filtered.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.chat_bubble_outline,
                        size: 80,
                        color: theme.colorScheme.outline.withAlpha(100),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        l10n.noChats,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.startChat,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                      const SizedBox(height: 24),
                      FilledButton.icon(
                        onPressed: _newDialog,
                        icon: const Icon(Icons.add),
                        label: const Text('New Chat'),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => Divider(
                      indent: 76,
                      color: theme.dividerTheme.color,
                    ),
                    itemBuilder: (context, index) {
                      final d = filtered[index];
                      final title = _dialogTitle(d);
                      final avatar = _dialogAvatar(d);
                      final peerID = _dialogPeerID(d);
                      final time = _formatTime(d);
                      final preview = _lastMessagePreview(d);

                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        leading: UserAvatar(
                          name: title,
                          avatarUrl: avatar,
                          radius: 28,
                        ),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 16,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (time.isNotEmpty)
                              Text(
                                time,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: theme.colorScheme.outline,
                                ),
                              ),
                          ],
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            preview,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        onTap: () => _openChat(d['id'] as int, title, avatar, peerID),
                      );
                    },
                  ),
                ),
      floatingActionButton: _dialogs.isNotEmpty
          ? FloatingActionButton(
              onPressed: _newDialog,
              child: const Icon(Icons.edit),
            )
          : null,
    );
  }
}

class _ChatSearchDelegate extends SearchDelegate<Map<String, dynamic>?> {
  _ChatSearchDelegate({
    required this.dialogs,
    required this.currentUserID,
    required this.onSelect,
  });

  final List<Map<String, dynamic>> dialogs;
  final int currentUserID;
  final void Function(Map<String, dynamic>) onSelect;

  String _dialogTitle(Map<String, dynamic> d) {
    final participants = (d['participants'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final other = participants.where((p) => (p['user_id'] as int) != currentUserID);
    if (other.isNotEmpty) return other.first['username'] as String;
    return 'Dialog #${d['id']}';
  }

  String? _dialogAvatar(Map<String, dynamic> d) {
    final participants = (d['participants'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final other = participants.where((p) => (p['user_id'] as int) != currentUserID);
    if (other.isNotEmpty) return other.first['avatar_url'] as String?;
    return null;
  }

  @override
  List<Widget>? buildActions(BuildContext context) {
    return [
      if (query.isNotEmpty)
        IconButton(
          icon: const Icon(Icons.clear),
          onPressed: () => query = '',
        ),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: () => close(context, null),
    );
  }

  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);

  @override
  Widget buildSuggestions(BuildContext context) {
    final filtered = dialogs.where((d) {
      final title = _dialogTitle(d).toLowerCase();
      return title.contains(query.toLowerCase());
    }).toList();

    return ListView.builder(
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final d = filtered[index];
        final title = _dialogTitle(d);
        final avatar = _dialogAvatar(d);

        return ListTile(
          leading: UserAvatar(name: title, avatarUrl: avatar),
          title: Text(title),
          onTap: () {
            close(context, d);
            onSelect(d);
          },
        );
      },
    );
  }
}
