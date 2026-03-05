import 'package:flutter/material.dart';

class AppLocalizations {
  AppLocalizations(this.locale);

  final Locale locale;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static const List<Locale> supportedLocales = [
    Locale('ru'),
    Locale('en'),
  ];

  static final Map<String, Map<String, String>> _localizedValues = {
    'en': {
      'app_name': 'CryMess',
      'login': 'Login',
      'register': 'Register',
      'username': 'Username',
      'password': 'Password',
      'confirm_password': 'Confirm Password',
      'login_button': 'Sign In',
      'register_button': 'Sign Up',
      'no_account': "Don't have an account?",
      'have_account': 'Already have an account?',
      'logout': 'Logout',
      'logout_confirm': 'Are you sure you want to logout?',
      'cancel': 'Cancel',
      'ok': 'OK',
      'yes': 'Yes',
      'no': 'No',
      'error': 'Error',
      'success': 'Success',
      'loading': 'Loading...',
      'chats': 'Chats',
      'calls': 'Calls',
      'settings': 'Settings',
      'new_chat': 'New Chat',
      'search': 'Search',
      'search_users': 'Search users...',
      'no_chats': 'No chats yet',
      'no_calls': 'No calls yet',
      'start_chat': 'Start a conversation',
      'type_message': 'Type a message...',
      'send': 'Send',
      'online': 'online',
      'offline': 'offline',
      'last_seen': 'last seen',
      'last_seen_recently': 'last seen recently',
      'last_seen_today': 'last seen today at',
      'last_seen_yesterday': 'last seen yesterday at',
      'voice_call': 'Voice Call',
      'video_call': 'Video Call',
      'incoming_call': 'Incoming Call',
      'incoming_video_call': 'Incoming Video Call',
      'outgoing_call': 'Calling...',
      'call_ended': 'Call Ended',
      'call_declined': 'Call Declined',
      'call_missed': 'Missed Call',
      'accept': 'Accept',
      'decline': 'Decline',
      'end_call': 'End Call',
      'mute': 'Mute',
      'unmute': 'Unmute',
      'speaker': 'Speaker',
      'camera_off': 'Camera Off',
      'camera_on': 'Camera On',
      'profile': 'Profile',
      'edit_profile': 'Edit Profile',
      'display_name': 'Display Name',
      'change_avatar': 'Change Avatar',
      'photo': 'Photo',
      'file': 'File',
      'camera': 'Camera',
      'gallery': 'Gallery',
      'message_sent': 'Sent',
      'message_delivered': 'Delivered',
      'message_read': 'Read',
      'today': 'Today',
      'yesterday': 'Yesterday',
      'just_now': 'just now',
      'minutes_ago': 'min ago',
      'hours_ago': 'h ago',
      'connecting': 'Connecting...',
      'ringing': 'Ringing...',
      'call_duration': 'Duration',
    },
    'ru': {
      'app_name': 'CryMess',
      'login': 'Вход',
      'register': 'Регистрация',
      'username': 'Имя пользователя',
      'password': 'Пароль',
      'confirm_password': 'Подтвердите пароль',
      'login_button': 'Войти',
      'register_button': 'Зарегистрироваться',
      'no_account': 'Нет аккаунта?',
      'have_account': 'Уже есть аккаунт?',
      'logout': 'Выйти',
      'logout_confirm': 'Вы уверены, что хотите выйти?',
      'cancel': 'Отмена',
      'ok': 'OK',
      'yes': 'Да',
      'no': 'Нет',
      'error': 'Ошибка',
      'success': 'Успешно',
      'loading': 'Загрузка...',
      'chats': 'Чаты',
      'calls': 'Звонки',
      'settings': 'Настройки',
      'new_chat': 'Новый чат',
      'search': 'Поиск',
      'search_users': 'Поиск пользователей...',
      'no_chats': 'Нет чатов',
      'no_calls': 'Нет звонков',
      'start_chat': 'Начните общение',
      'type_message': 'Введите сообщение...',
      'send': 'Отправить',
      'online': 'в сети',
      'offline': 'не в сети',
      'last_seen': 'был(а)',
      'last_seen_recently': 'был(а) недавно',
      'last_seen_today': 'был(а) сегодня в',
      'last_seen_yesterday': 'был(а) вчера в',
      'voice_call': 'Голосовой звонок',
      'video_call': 'Видеозвонок',
      'incoming_call': 'Входящий звонок',
      'incoming_video_call': 'Входящий видеозвонок',
      'outgoing_call': 'Вызов...',
      'call_ended': 'Звонок завершён',
      'call_declined': 'Звонок отклонён',
      'call_missed': 'Пропущенный звонок',
      'accept': 'Принять',
      'decline': 'Отклонить',
      'end_call': 'Завершить',
      'mute': 'Выкл. микрофон',
      'unmute': 'Вкл. микрофон',
      'speaker': 'Динамик',
      'camera_off': 'Выкл. камеру',
      'camera_on': 'Вкл. камеру',
      'profile': 'Профиль',
      'edit_profile': 'Редактировать профиль',
      'display_name': 'Отображаемое имя',
      'change_avatar': 'Изменить фото',
      'photo': 'Фото',
      'file': 'Файл',
      'camera': 'Камера',
      'gallery': 'Галерея',
      'message_sent': 'Отправлено',
      'message_delivered': 'Доставлено',
      'message_read': 'Прочитано',
      'today': 'Сегодня',
      'yesterday': 'Вчера',
      'just_now': 'только что',
      'minutes_ago': 'мин назад',
      'hours_ago': 'ч назад',
      'connecting': 'Соединение...',
      'ringing': 'Звонок...',
      'call_duration': 'Длительность',
    },
  };

  String get(String key) {
    return _localizedValues[locale.languageCode]?[key] ??
        _localizedValues['en']?[key] ??
        key;
  }

  String get appName => get('app_name');
  String get login => get('login');
  String get register => get('register');
  String get username => get('username');
  String get password => get('password');
  String get confirmPassword => get('confirm_password');
  String get loginButton => get('login_button');
  String get registerButton => get('register_button');
  String get noAccount => get('no_account');
  String get haveAccount => get('have_account');
  String get logout => get('logout');
  String get logoutConfirm => get('logout_confirm');
  String get cancel => get('cancel');
  String get ok => get('ok');
  String get yes => get('yes');
  String get no => get('no');
  String get error => get('error');
  String get success => get('success');
  String get loading => get('loading');
  String get chats => get('chats');
  String get calls => get('calls');
  String get settings => get('settings');
  String get newChat => get('new_chat');
  String get search => get('search');
  String get searchUsers => get('search_users');
  String get noChats => get('no_chats');
  String get noCalls => get('no_calls');
  String get startChat => get('start_chat');
  String get typeMessage => get('type_message');
  String get send => get('send');
  String get online => get('online');
  String get offline => get('offline');
  String get lastSeen => get('last_seen');
  String get lastSeenRecently => get('last_seen_recently');
  String get lastSeenToday => get('last_seen_today');
  String get lastSeenYesterday => get('last_seen_yesterday');
  String get voiceCall => get('voice_call');
  String get videoCall => get('video_call');
  String get incomingCall => get('incoming_call');
  String get incomingVideoCall => get('incoming_video_call');
  String get outgoingCall => get('outgoing_call');
  String get callEnded => get('call_ended');
  String get callDeclined => get('call_declined');
  String get callMissed => get('call_missed');
  String get accept => get('accept');
  String get decline => get('decline');
  String get endCall => get('end_call');
  String get mute => get('mute');
  String get unmute => get('unmute');
  String get speaker => get('speaker');
  String get cameraOff => get('camera_off');
  String get cameraOn => get('camera_on');
  String get profile => get('profile');
  String get editProfile => get('edit_profile');
  String get displayName => get('display_name');
  String get changeAvatar => get('change_avatar');
  String get photo => get('photo');
  String get file => get('file');
  String get camera => get('camera');
  String get gallery => get('gallery');
  String get messageSent => get('message_sent');
  String get messageDelivered => get('message_delivered');
  String get messageRead => get('message_read');
  String get today => get('today');
  String get yesterday => get('yesterday');
  String get justNow => get('just_now');
  String get minutesAgo => get('minutes_ago');
  String get hoursAgo => get('hours_ago');
  String get connecting => get('connecting');
  String get ringing => get('ringing');
  String get callDuration => get('call_duration');
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) {
    return ['en', 'ru'].contains(locale.languageCode);
  }

  @override
  Future<AppLocalizations> load(Locale locale) async {
    return AppLocalizations(locale);
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}
