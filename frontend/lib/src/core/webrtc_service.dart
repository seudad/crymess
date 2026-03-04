import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'ws_client.dart';

enum CallState { idle, calling, ringing, connected, ended }

class WebRTCService {
  WebRTCService(this._ws);

  final WSClient _ws;

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;

  final _localStreamController = StreamController<MediaStream?>.broadcast();
  final _remoteStreamController = StreamController<MediaStream?>.broadcast();
  final _callStateController = StreamController<CallState>.broadcast();

  Stream<MediaStream?> get localStream => _localStreamController.stream;
  Stream<MediaStream?> get remoteStream => _remoteStreamController.stream;
  Stream<CallState> get callState => _callStateController.stream;

  CallState _state = CallState.idle;
  int? _currentCallDialogId;
  int? _currentCallUserId;

  final _iceServers = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
    ]
  };

  void init() {
    _ws.addHandler(_onSignalingMessage);
  }

  void dispose() {
    _ws.removeHandler(_onSignalingMessage);
    hangUp();
    _localStreamController.close();
    _remoteStreamController.close();
    _callStateController.close();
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

  Future<void> startCall(int dialogId, int targetUserId, {bool video = false}) async {
    if (_state != CallState.idle) return;

    _currentCallDialogId = dialogId;
    _currentCallUserId = targetUserId;
    _setState(CallState.calling);

    try {
      await _initLocalStream(video: video);
      await _createPeerConnection();

      final offer = await _peerConnection!.createOffer();
      await _peerConnection!.setLocalDescription(offer);

      _ws.send('call_offer', {
        'dialog_id': dialogId,
        'target_user_id': targetUserId,
        'sdp': offer.sdp,
        'type': offer.type,
        'video': video,
      });
    } catch (e) {
      _setState(CallState.idle);
      rethrow;
    }
  }

  Future<void> answerCall(int dialogId, int callerUserId, Map<String, dynamic> offerData) async {
    if (_state != CallState.ringing) return;

    _currentCallDialogId = dialogId;
    _currentCallUserId = callerUserId;

    try {
      final video = offerData['video'] as bool? ?? false;
      await _initLocalStream(video: video);
      await _createPeerConnection();

      final offer = RTCSessionDescription(
        offerData['sdp'] as String,
        offerData['type'] as String,
      );
      await _peerConnection!.setRemoteDescription(offer);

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
      hangUp();
      rethrow;
    }
  }

  void declineCall(int dialogId, int callerUserId) {
    _ws.send('call_hangup', {
      'dialog_id': dialogId,
      'target_user_id': callerUserId,
    });
    _setState(CallState.idle);
  }

  Future<void> hangUp() async {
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
    if (_localStream != null) {
      final audioTracks = _localStream!.getAudioTracks();
      for (final track in audioTracks) {
        track.enableSpeakerphone(!track.enabled);
      }
    }
  }

  Future<void> _initLocalStream({required bool video}) async {
    final constraints = {
      'audio': true,
      'video': video ? {'facingMode': 'user'} : false,
    };

    _localStream = await navigator.mediaDevices.getUserMedia(constraints);
    _localStreamController.add(_localStream);
  }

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

    _peerConnection!.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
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
    _setState(CallState.ringing);

    _incomingCallData = data;
  }

  Map<String, dynamic>? _incomingCallData;
  Map<String, dynamic>? get incomingCallData => _incomingCallData;

  Future<void> _handleAnswer(Map<String, dynamic> data) async {
    if (_state != CallState.calling) return;

    final answer = RTCSessionDescription(
      data['sdp'] as String,
      data['type'] as String,
    );
    await _peerConnection?.setRemoteDescription(answer);
    _setState(CallState.connected);
  }

  Future<void> _handleIceCandidate(Map<String, dynamic> data) async {
    if (_peerConnection == null) return;

    final candidate = RTCIceCandidate(
      data['candidate'] as String?,
      data['sdpMid'] as String?,
      data['sdpMLineIndex'] as int?,
    );
    await _peerConnection!.addCandidate(candidate);
  }

  void _handleRemoteHangup(Map<String, dynamic> data) {
    _cleanup();
    _setState(CallState.ended);
    Future.delayed(const Duration(milliseconds: 500), () {
      _setState(CallState.idle);
    });
  }

  Future<void> _cleanup() async {
    _localStream?.getTracks().forEach((track) => track.stop());
    _localStream?.dispose();
    _localStream = null;
    _localStreamController.add(null);

    _remoteStream?.dispose();
    _remoteStream = null;
    _remoteStreamController.add(null);

    await _peerConnection?.close();
    _peerConnection = null;

    _currentCallDialogId = null;
    _currentCallUserId = null;
    _incomingCallData = null;
  }

  void _setState(CallState state) {
    _state = state;
    _callStateController.add(state);
  }

  CallState get currentState => _state;
}
