import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../../core/api_client.dart';
import '../../core/ws_client.dart';
import '../../core/webrtc_service.dart';
import '../../widgets/user_avatar.dart';
import '../../widgets/message_status_icon.dart';
import '../../widgets/online_indicator.dart';
import '../../theme/app_theme.dart';
import '../calls/call_screen.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.api,
    required this.ws,
    required this.dialogID,
    required this.peerName,
    this.peerAvatarUrl,
    required this.peerID,
    required this.currentUserID,
    required this.webrtc,
  });

  final ApiClient api;
  final WSClient ws;
  final int dialogID;
  final String peerName;
  final String? peerAvatarUrl;
  final int peerID;
  final int currentUserID;
  final WebRTCService webrtc;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  final _focusNode = FocusNode();
  List<Map<String, dynamic>> _messages = [];
  bool _loading = true;
  bool _sending = false;
  final _picker = ImagePicker();
  bool _peerOnline = false;
  DateTime? _peerLastSeen;

  @override
  void initState() {
    super.initState();
    _loadMessages();
    _loadPeerOnlineStatus();
    widget.ws.addHandler(_onWS);
  }

  Future<void> _loadPeerOnlineStatus() async {
    try {
      final res = await widget.api.get('/api/v1/users/${widget.peerID}/online', auth: true);
      if (mounted) {
        setState(() {
          _peerOnline = res['is_online'] as bool? ?? false;
          final lastSeen = res['last_seen_at'];
          if (lastSeen != null) {
            _peerLastSeen = DateTime.tryParse(lastSeen as String);
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _markMessagesRead() async {
    if (_messages.isEmpty) return;
    final lastMsg = _messages.first;
    final lastMsgId = lastMsg['id'] as int?;
    if (lastMsgId == null) return;
    final senderId = lastMsg['sender_id'] as int?;
    if (senderId == widget.currentUserID) return;
    
    try {
      await widget.api.post(
        '/api/v1/dialogs/${widget.dialogID}/messages/read',
        {'up_to_message_id': lastMsgId},
        auth: true,
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    widget.ws.removeHandler(_onWS);
    _controller.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onWS(String type, Map<String, dynamic> data) {
    if (type == 'message_new' && data['dialog_id'] == widget.dialogID) {
      setState(() {
        _messages.insert(0, data);
      });
      _markMessagesRead();
    } else if (type == 'message_status' && data['dialog_id'] == widget.dialogID) {
      final messageIds = (data['message_ids'] as List?)?.cast<int>() ?? [];
      final status = data['status'] as String?;
      if (messageIds.isNotEmpty && status != null) {
        setState(() {
          for (final msg in _messages) {
            if (messageIds.contains(msg['id'])) {
              if (status == 'delivered') {
                msg['delivered_at'] = DateTime.now().toIso8601String();
              } else if (status == 'read') {
                msg['read_at'] = DateTime.now().toIso8601String();
              }
            }
          }
        });
      }
    } else if (type == 'user_online') {
      final userId = data['user_id'] as int?;
      if (userId == widget.peerID) {
        setState(() {
          _peerOnline = data['is_online'] as bool? ?? false;
          if (!_peerOnline) {
            _peerLastSeen = DateTime.now();
          }
        });
      }
    }
  }

  Future<void> _loadMessages() async {
    try {
      final res = await widget.api.get(
        '/api/v1/dialogs/${widget.dialogID}/messages',
        auth: true,
      );
      final items = (res['items'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      if (mounted) {
        setState(() { _messages = items; _loading = false; });
        _markMessagesRead();
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    
    setState(() => _sending = true);
    _controller.clear();

    try {
      await widget.api.post(
        '/api/v1/dialogs/${widget.dialogID}/messages',
        {'ciphertext': text, 'nonce': '', 'message_type': 'text'},
        auth: true,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Send failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickImage() async {
    try {
      final picked = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 80);
      if (picked != null) {
        final bytes = await picked.readAsBytes();
        await _uploadAndSendBytes(bytes, picked.name, 'image');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to pick image: $e')),
        );
      }
    }
  }

  Future<void> _takePhoto() async {
    try {
      final picked = await _picker.pickImage(source: ImageSource.camera, imageQuality: 80);
      if (picked != null) {
        final bytes = await picked.readAsBytes();
        await _uploadAndSendBytes(bytes, picked.name, 'image');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to take photo: $e')),
        );
      }
    }
  }

  Future<void> _pickFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(withData: true);
      if (result != null && result.files.single.bytes != null) {
        final file = result.files.single;
        await _uploadAndSendBytes(file.bytes!, file.name, 'file');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to pick file: $e')),
        );
      }
    }
  }

  Future<void> _uploadAndSendBytes(Uint8List bytes, String name, String type) async {
    setState(() => _sending = true);

    try {
      final uri = Uri.parse('${widget.api.baseUrl}/api/v1/files/upload');
      final request = http.MultipartRequest('POST', uri);
      request.headers['Authorization'] = 'Bearer ${widget.api.token}';

      final mimeType = _getMimeType(name);
      request.files.add(http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: name,
        contentType: MediaType.parse(mimeType),
      ));

      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 201) {
        final fileData = widget.api.parseResponse(response);
        final fileId = fileData['id'] as int;

        String msgType = type;
        if (mimeType.startsWith('image/')) msgType = 'image';
        else if (mimeType.startsWith('video/')) msgType = 'video';
        else if (mimeType.startsWith('audio/')) msgType = 'audio';

        await widget.api.post(
          '/api/v1/dialogs/${widget.dialogID}/messages',
          {
            'ciphertext': name,
            'nonce': '',
            'message_type': msgType,
            'file_id': fileId,
          },
          auth: true,
        );
      } else {
        throw Exception('Upload failed: ${response.statusCode} ${response.body}');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Upload failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _getMimeType(String filename) {
    final ext = filename.split('.').last.toLowerCase();
    switch (ext) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'gif':
        return 'image/gif';
      case 'webp':
        return 'image/webp';
      case 'mp4':
        return 'video/mp4';
      case 'mov':
        return 'video/quicktime';
      case 'mp3':
        return 'audio/mpeg';
      case 'wav':
        return 'audio/wav';
      case 'pdf':
        return 'application/pdf';
      default:
        return 'application/octet-stream';
    }
  }

  void _showAttachmentOptions() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.blue.withAlpha(25),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.photo, color: Colors.blue),
              ),
              title: const Text('Photo'),
              onTap: () {
                Navigator.pop(ctx);
                _pickImage();
              },
            ),
            if (!kIsWeb)
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.purple.withAlpha(25),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.camera_alt, color: Colors.purple),
                ),
                title: const Text('Camera'),
                onTap: () {
                  Navigator.pop(ctx);
                  _takePhoto();
                },
              ),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.orange.withAlpha(25),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.insert_drive_file, color: Colors.orange),
              ),
              title: const Text('File'),
              onTap: () {
                Navigator.pop(ctx);
                _pickFile();
              },
            ),
          ],
        ),
      ),
    );
  }

  void _startVoiceCall() {
    widget.webrtc.startCall(widget.dialogID, widget.peerID, video: false);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CallScreen(
          webrtc: widget.webrtc,
          peerName: widget.peerName,
          peerAvatarUrl: widget.peerAvatarUrl,
          isVideo: false,
          isIncoming: false,
        ),
      ),
    );
  }

  void _startVideoCall() {
    widget.webrtc.startCall(widget.dialogID, widget.peerID, video: true);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CallScreen(
          webrtc: widget.webrtc,
          peerName: widget.peerName,
          peerAvatarUrl: widget.peerAvatarUrl,
          isVideo: true,
          isIncoming: false,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: InkWell(
          onTap: () {
            // TODO: Open profile
          },
          child: Row(
            children: [
              UserAvatar(
                name: widget.peerName,
                avatarUrl: widget.peerAvatarUrl,
                radius: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.peerName,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                    OnlineIndicator(
                      isOnline: _peerOnline,
                      lastSeenAt: _peerLastSeen,
                      showText: true,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.call_outlined),
            tooltip: 'Voice call',
            onPressed: _startVoiceCall,
          ),
          IconButton(
            icon: const Icon(Icons.videocam_outlined),
            tooltip: 'Video call',
            onPressed: _startVideoCall,
          ),
          PopupMenuButton(
            itemBuilder: (ctx) => [
              const PopupMenuItem(
                value: 'search',
                child: Row(
                  children: [
                    Icon(Icons.search, size: 20),
                    SizedBox(width: 12),
                    Text('Search'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'mute',
                child: Row(
                  children: [
                    Icon(Icons.notifications_off_outlined, size: 20),
                    SizedBox(width: 12),
                    Text('Mute'),
                  ],
                ),
              ),
            ],
            onSelected: (value) {
              // TODO: Implement
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _messages.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary.withAlpha(25),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.chat_bubble_outline,
                                size: 48,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                            const SizedBox(height: 24),
                            Text(
                              'No messages yet',
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Start the conversation!',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.outline,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollController,
                        reverse: true,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        itemCount: _messages.length,
                        itemBuilder: (context, index) {
                          final msg = _messages[index];
                          final isMine = (msg['sender_id'] as int) == widget.currentUserID;
                          final showDate = _shouldShowDate(index);
                          
                          return Column(
                            children: [
                              if (showDate) _DateSeparator(date: _parseDate(msg['sent_at'])),
                              _MessageBubble(
                                message: msg,
                                isMine: isMine,
                                baseUrl: widget.api.baseUrl,
                              ),
                            ],
                          );
                        },
                      ),
          ),
          _buildInputArea(theme),
        ],
      ),
    );
  }

  bool _shouldShowDate(int index) {
    if (index == _messages.length - 1) return true;
    
    final current = _parseDate(_messages[index]['sent_at']);
    final next = _parseDate(_messages[index + 1]['sent_at']);
    
    return current.day != next.day || 
           current.month != next.month || 
           current.year != next.year;
  }

  DateTime _parseDate(dynamic sentAt) {
    if (sentAt == null) return DateTime.now();
    try {
      return DateTime.parse(sentAt as String);
    } catch (_) {
      return DateTime.now();
    }
  }

  Widget _buildInputArea(ThemeData theme) {
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: theme.scaffoldBackgroundColor,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(13),
              blurRadius: 4,
              offset: const Offset(0, -1),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            IconButton(
              icon: const Icon(Icons.attach_file),
              onPressed: _showAttachmentOptions,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            Expanded(
              child: Container(
                constraints: const BoxConstraints(maxHeight: 120),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withAlpha(128),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  maxLines: null,
                  decoration: const InputDecoration(
                    hintText: 'Message',
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                  textInputAction: TextInputAction.newline,
                  onSubmitted: (_) => _send(),
                ),
              ),
            ),
            const SizedBox(width: 4),
            _sending
                ? Container(
                    width: 48,
                    height: 48,
                    padding: const EdgeInsets.all(12),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: theme.colorScheme.primary,
                    ),
                  )
                : IconButton(
                    icon: Icon(
                      Icons.send,
                      color: theme.colorScheme.primary,
                    ),
                    onPressed: _send,
                  ),
          ],
        ),
      ),
    );
  }
}

class _DateSeparator extends StatelessWidget {
  const _DateSeparator({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    String text;
    
    if (date.year == now.year && date.month == now.month && date.day == now.day) {
      text = 'Today';
    } else if (date.year == now.year && date.month == now.month && date.day == now.day - 1) {
      text = 'Yesterday';
    } else if (date.year == now.year) {
      text = DateFormat.MMMd().format(date);
    } else {
      text = DateFormat.yMMMd().format(date);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withAlpha(179),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.isMine,
    required this.baseUrl,
  });

  final Map<String, dynamic> message;
  final bool isMine;
  final String baseUrl;

  @override
  Widget build(BuildContext context) {
    final msgType = message['message_type'] as String? ?? 'text';
    final file = message['file'] as Map<String, dynamic>?;
    final sentAt = message['sent_at'] as String?;
    
    String timeText = '';
    if (sentAt != null) {
      try {
        final dt = DateTime.parse(sentAt);
        timeText = DateFormat.Hm().format(dt);
      } catch (_) {}
    }

    final bubbleColor = AppTheme.getMessageBubbleColor(context, isMine);
    final textColor = AppTheme.getMessageTextColor(context, isMine);

    Widget content;
    
    if (msgType == 'image' && file != null) {
      final url = file['url'] as String?;
      content = _buildImageMessage(context, url, timeText, textColor);
    } else if (msgType == 'video' && file != null) {
      content = _buildFileMessage(context, file, Icons.videocam, Colors.purple, timeText, textColor);
    } else if (msgType == 'audio' && file != null) {
      content = _buildFileMessage(context, file, Icons.audiotrack, Colors.orange, timeText, textColor);
    } else if (msgType == 'file' && file != null) {
      content = _buildFileMessage(context, file, Icons.insert_drive_file, Colors.blue, timeText, textColor);
    } else {
      content = _buildTextMessage(context, timeText, textColor);
    }

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.75,
        ),
        decoration: BoxDecoration(
          color: bubbleColor,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isMine ? 18 : 4),
            bottomRight: Radius.circular(isMine ? 4 : 18),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(13),
              blurRadius: 2,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: content,
      ),
    );
  }

  MessageStatus _getMessageStatus() {
    if (message['read_at'] != null) return MessageStatus.read;
    if (message['delivered_at'] != null) return MessageStatus.delivered;
    if (message['sent_at'] != null) return MessageStatus.sent;
    return MessageStatus.sending;
  }

  Widget _buildTextMessage(BuildContext context, String time, Color textColor) {
    final text = message['ciphertext'] as String? ?? '';
    final status = _getMessageStatus();
    
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 15,
                color: textColor,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            time,
            style: TextStyle(
              fontSize: 11,
              color: textColor.withAlpha(153),
            ),
          ),
          if (isMine) ...[
            const SizedBox(width: 3),
            MessageStatusIcon(
              status: status,
              size: 14,
              color: status == MessageStatus.read 
                  ? Colors.blue 
                  : textColor.withAlpha(153),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildImageMessage(BuildContext context, String? url, String time, Color textColor) {
    if (url == null) return _buildTextMessage(context, time, textColor);
    
    final fullUrl = url.startsWith('http') ? url : '$baseUrl$url';
    
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        children: [
          CachedNetworkImage(
            imageUrl: fullUrl,
            width: 250,
            fit: BoxFit.cover,
            placeholder: (_, __) => Container(
              width: 250,
              height: 200,
              color: Colors.grey.withAlpha(51),
              child: const Center(child: CircularProgressIndicator()),
            ),
            errorWidget: (_, __, ___) => Container(
              width: 250,
              height: 100,
              color: Colors.grey.withAlpha(51),
              child: const Icon(Icons.broken_image),
            ),
          ),
          Positioned(
            right: 8,
            bottom: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withAlpha(128),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                time,
                style: const TextStyle(
                  fontSize: 11,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFileMessage(BuildContext context, Map<String, dynamic> file, IconData icon, Color iconColor, String time, Color textColor) {
    final name = file['original_name'] as String? ?? 'File';
    final size = file['size'] as int? ?? 0;
    
    String sizeText;
    if (size < 1024) {
      sizeText = '$size B';
    } else if (size < 1024 * 1024) {
      sizeText = '${(size / 1024).toStringAsFixed(1)} KB';
    } else {
      sizeText = '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
    }

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: iconColor.withAlpha(25),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: iconColor, size: 24),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontWeight: FontWeight.w500,
                    color: textColor,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      sizeText,
                      style: TextStyle(
                        fontSize: 12,
                        color: textColor.withAlpha(153),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      time,
                      style: TextStyle(
                        fontSize: 11,
                        color: textColor.withAlpha(153),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
