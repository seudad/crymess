import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:permission_handler/permission_handler.dart';

import 'ws_client.dart';
import 'notification_service.dart';

enum CallState { idle, calling, ringing, connected, ended }

class WebRTCService {
  WebRTCService(this._ws);

  final WSClient _ws;
  final _notificationService = NotificationService();
  final _audioPlayer = AudioPlayer();

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  bool _speakerOn = false;
  bool _isVideo = false;

  final _localStreamController = StreamController<MediaStream?>.broadcast();
  final _remoteStreamController = StreamController<MediaStream?>.broadcast();
  final _callStateController = StreamController<CallState>.broadcast();
  final _incomingCallController = StreamController<Map<String, dynamic>>.broadcast();

  Stream<MediaStream?> get localStream => _localStreamController.stream;
  Stream<MediaStream?> get remoteStream => _remoteStreamController.stream;
  Stream<CallState> get callState => _callStateController.stream;
  Stream<Map<String, dynamic>> get incomingCall => _incomingCallController.stream;

  CallState _state = CallState.idle;
  int? _currentCallDialogId;
  int? _currentCallUserId;

  final _iceServers = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      {'urls': 'stun:stun2.l.google.com:19302'},
      {'urls': 'stun:stun3.l.google.com:19302'},
    ]
  };

  void init() {
    _ws.addHandler(_onSignalingMessage);
  }

  void dispose() {
    _ws.removeHandler(_onSignalingMessage);
    hangUp();
    _audioPlayer.dispose();
    _localStreamController.close();
    _remoteStreamController.close();
    _callStateController.close();
    _incomingCallController.close();
  }

  void _onSignalingMessage(String type, Map<String, dynamic> data) {
    switch (type) {
      case 'call_offer':
        _handleOffer(data);
        break;
      case 'call_answer':
        _handleAnswer(data);
        break;
      case 'call_ice_candidate':
        _handleIceCandidate(data);
        break;
      case 'call_hangup':
        _handleRemoteHangup(data);
        break;
    }
  }

  bool get isVideo => _isVideo;

  Future<void> startCall(int dialogId, int targetUserId, {bool video = false}) async {
    if (_state != CallState.idle) return;

    _currentCallDialogId = dialogId;
    _currentCallUserId = targetUserId;
    _isVideo = video;
    _setState(CallState.calling);

    try {
      await _initLocalStream(video: video);
      await _createPeerConnection();

      final offer = await _peerConnection!.createOffer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': video,
      });
      await _peerConnection!.setLocalDescription(offer);

      _ws.send('call_offer', {
        'dialog_id': dialogId,
        'target_user_id': targetUserId,
        'sdp': offer.sdp,
        'type': offer.type,
        'video': video,
      });
    } catch (e) {
      await _cleanup();
      _setState(CallState.idle);
      rethrow;
    }
  }

  Future<void> answerCall(int dialogId, int callerUserId, Map<String, dynamic> offerData) async {
    if (_state != CallState.ringing) return;

    _stopRingtone();
    _notificationService.cancelNotification(callerUserId);

    _currentCallDialogId = dialogId;
    _currentCallUserId = callerUserId;

    try {
      final video = offerData['video'] as bool? ?? false;
      _isVideo = video;
      await _initLocalStream(video: video);
      await _createPeerConnection();

      final offer = RTCSessionDescription(
        offerData['sdp'] as String,
        offerData['type'] as String,
      );
      await _peerConnection!.setRemoteDescription(offer);

      // Process any buffered ICE candidates
      for (final candidate in _pendingCandidates) {
        await _peerConnection!.addCandidate(candidate);
      }
      _pendingCandidates.clear();

      final answer = await _peerConnection!.createAnswer();
      await _peerConnection!.setLocalDescription(answer);

      _ws.send('call_answer', {
        'dialog_id': dialogId,
        'target_user_id': callerUserId,
        'sdp': answer.sdp,
        'type': answer.type,
      });

      _setState(CallState.connected);
    } catch (e) {
      await hangUp();
      rethrow;
    }
  }

  void declineCall(int dialogId, int callerUserId) {
    _stopRingtone();
    _notificationService.cancelNotification(callerUserId);

    _ws.send('call_hangup', {
      'dialog_id': dialogId,
      'target_user_id': callerUserId,
    });
    _cleanup();
    _setState(CallState.idle);
  }

  Future<void> hangUp() async {
    _stopRingtone();

    if (_currentCallDialogId != null && _currentCallUserId != null) {
      _ws.send('call_hangup', {
        'dialog_id': _currentCallDialogId,
        'target_user_id': _currentCallUserId,
      });
    }

    await _cleanup();
    _setState(CallState.ended);
    await Future.delayed(const Duration(milliseconds: 500));
    _setState(CallState.idle);
  }

  void toggleMute() {
    if (_localStream != null) {
      final audioTracks = _localStream!.getAudioTracks();
      for (final track in audioTracks) {
        track.enabled = !track.enabled;
      }
    }
  }

  void toggleVideo() {
    if (_localStream != null) {
      final videoTracks = _localStream!.getVideoTracks();
      for (final track in videoTracks) {
        track.enabled = !track.enabled;
      }
    }
  }

  void toggleSpeaker() {
    _speakerOn = !_speakerOn;
    if (_localStream != null) {
      final audioTracks = _localStream!.getAudioTracks();
      for (final track in audioTracks) {
        try {
          track.enableSpeakerphone(_speakerOn);
        } catch (_) {
          // enableSpeakerphone is not supported on desktop (macOS/Windows/Linux)
        }
      }
    }
  }

  Future<void> _initLocalStream({required bool video}) async {
    final isDesktop = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux);

    if (!kIsWeb && !isDesktop) {
      try {
        final mic = await Permission.microphone.request();
        if (!mic.isGranted) {
          throw Exception('Microphone permission denied');
        }
        if (video) {
          final cam = await Permission.camera.request();
          if (!cam.isGranted) {
            throw Exception('Camera permission denied');
          }
        }
      } on UnimplementedError catch (_) {
        // permission_handler may not support this platform; system will prompt on getUserMedia
      } on MissingPluginException catch (_) {
        // permission_handler not implemented on this platform; system will prompt on getUserMedia
      }
    }

    // Use simpler constraints for macOS/desktop compatibility
    final constraints = <String, dynamic>{
      'audio': isDesktop ? true : {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': video ? (isDesktop ? true : {'facingMode': 'user'}) : false,
    };

    _localStream = await navigator.mediaDevices.getUserMedia(constraints);
    _localStreamController.add(_localStream);
  }

  final List<RTCIceCandidate> _pendingCandidates = [];

  Future<void> _createPeerConnection() async {
    _peerConnection = await createPeerConnection(_iceServers);

    _peerConnection!.onIceCandidate = (candidate) {
      if (candidate.candidate != null && _currentCallDialogId != null) {
        _ws.send('call_ice_candidate', {
          'dialog_id': _currentCallDialogId,
          'target_user_id': _currentCallUserId,
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        });
      }
    };

    _peerConnection!.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        _remoteStream = event.streams[0];
        _remoteStreamController.add(_remoteStream);
      }
    };

    _peerConnection!.onIceConnectionState = (state) {
      if (state == RTCIceConnectionState.RTCIceConnectionStateConnected) {
        if (_state == CallState.calling) {
          _setState(CallState.connected);
        }
      } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed ||
                 state == RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
        hangUp();
      }
    };

    if (_localStream != null) {
      for (final track in _localStream!.getTracks()) {
        await _peerConnection!.addTrack(track, _localStream!);
      }
    }
  }

  Future<void> _handleOffer(Map<String, dynamic> data) async {
    if (_state != CallState.idle) {
      _ws.send('call_hangup', {
        'dialog_id': data['dialog_id'],
        'target_user_id': data['caller_id'],
      });
      return;
    }

    _currentCallDialogId = data['dialog_id'] as int?;
    _currentCallUserId = data['caller_id'] as int?;
    _isVideo = data['video'] as bool? ?? false;
    _setState(CallState.ringing);

    _incomingCallData = data;
    _incomingCallController.add(data);

    _playRingtone(outgoing: false);

    final callerName = data['caller_name'] as String? ?? 'Unknown';
    final isVideo = data['video'] as bool? ?? false;
    await _notificationService.showCallNotification(
      id: _currentCallUserId ?? 0,
      callerName: callerName,
      isVideo: isVideo,
    );
  }

  Map<String, dynamic>? _incomingCallData;
  Map<String, dynamic>? get incomingCallData => _incomingCallData;

  Future<void> _handleAnswer(Map<String, dynamic> data) async {
    if (_state != CallState.calling) return;

    _stopRingtone();

    final answer = RTCSessionDescription(
      data['sdp'] as String,
      data['type'] as String,
    );
    await _peerConnection?.setRemoteDescription(answer);

    // Process any buffered ICE candidates
    for (final candidate in _pendingCandidates) {
      await _peerConnection!.addCandidate(candidate);
    }
    _pendingCandidates.clear();

    _setState(CallState.connected);
  }

  Future<void> _handleIceCandidate(Map<String, dynamic> data) async {
    final candidate = RTCIceCandidate(
      data['candidate'] as String?,
      data['sdpMid'] as String?,
      data['sdpMLineIndex'] as int?,
    );

    if (_peerConnection != null) {
      try {
        await _peerConnection!.addCandidate(candidate);
      } catch (_) {
        _pendingCandidates.add(candidate);
      }
    } else {
      _pendingCandidates.add(candidate);
    }
  }

  void _handleRemoteHangup(Map<String, dynamic> data) {
    _stopRingtone();
    _notificationService.cancelNotification(_currentCallUserId ?? 0);
    _cleanup();
    _setState(CallState.ended);
    Future.delayed(const Duration(milliseconds: 500), () {
      _setState(CallState.idle);
    });
  }

  Future<void> _cleanup() async {
    _pendingCandidates.clear();

    if (_localStream != null) {
      for (final track in _localStream!.getTracks()) {
        track.stop();
      }
      await _localStream!.dispose();
      _localStream = null;
    }
    _localStreamController.add(null);

    if (_remoteStream != null) {
      await _remoteStream!.dispose();
      _remoteStream = null;
    }
    _remoteStreamController.add(null);

    await _peerConnection?.close();
    _peerConnection = null;

    _currentCallDialogId = null;
    _currentCallUserId = null;
    _incomingCallData = null;
    _speakerOn = false;
    _isVideo = false;
  }

  void _setState(CallState state) {
    _state = state;
    _callStateController.add(state);
  }

  CallState get currentState => _state;

  void _playRingtone({required bool outgoing}) {
    // On mobile, play a ringtone; on web, browser handles audio
  }

  void _stopRingtone() {
    try {
      _audioPlayer.stop();
    } catch (_) {
      // AudioPlayer may not be ready on desktop
    }
  }
}
