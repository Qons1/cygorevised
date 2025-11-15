import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'home_page.dart'; // your current HomePage file
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:cygo_ps/utils/ban_utils.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  // Lock orientation to portrait only
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      home: const _RootWithIncidentWatcher(child: HomePage()),
    );
  }
}

class _RootWithIncidentWatcher extends StatefulWidget {
  final Widget child;
  const _RootWithIncidentWatcher({required this.child});
  @override
  State<_RootWithIncidentWatcher> createState() => _RootWithIncidentWatcherState();
}

class _RootWithIncidentWatcherState extends State<_RootWithIncidentWatcher> {
  StreamSubscription<User?>? _authSub;
  DatabaseReference? _incidentsRef;
  StreamSubscription<DatabaseEvent>? _incidentsSub;
  DatabaseReference? _closingRef;
  StreamSubscription<DatabaseEvent>? _closingSub;
  DatabaseReference? _violationRef;
  StreamSubscription<DatabaseEvent>? _violationSub;
  Timer? _closingTimer;
  Timer? _violationTimer;

  String? _uid;
  Map<String, dynamic>? _closingInfo;
  Map<String, dynamic> _closingThresholds = {};
  final Set<String> _deliveredThresholds = {};
  final Set<String> _handledIncidents = {};
  bool _closingDialogOpen = false;

  bool _violationActive = false;
  bool _violationDialogOpen = false;
  String _violationMessage = '';
  int _violationIntervalSeconds = 180;

  @override
  void initState() {
    super.initState();
    _authSub =
        FirebaseAuth.instance.authStateChanges().listen(_handleAuthChanged);
    final current = FirebaseAuth.instance.currentUser;
    if (current != null) {
      _handleAuthChanged(current);
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _detachStreams();
    super.dispose();
  }

  Future<void> _handleAuthChanged(User? user) async {
    await _detachStreams();
    if (user == null) {
      setState(() {
        _uid = null;
      });
      return;
    }
    _uid = user.uid;
    final db = FirebaseDatabase.instance;
    String? contactNumber;
    try {
      final snapshot = await db.ref('users/${user.uid}').get();
      if (snapshot.exists && snapshot.value is Map) {
        final map = Map<String, dynamic>.from(snapshot.value as Map);
        contactNumber = map['contactNumber']?.toString();
      }
    } catch (_) {}

    final banRecord = await findBanRecord(
      email: user.email ?? '',
      contact: contactNumber,
    );
    if (banRecord != null) {
      await FirebaseAuth.instance.signOut();
      if (mounted) {
        final ctx = navigatorKey.currentContext ?? context;
        final reason =
            (banRecord['reason'] ?? 'This account has been banned.').toString();
        if (ctx != null) {
          unawaited(showDialog<void>(
            context: ctx,
            builder: (dialogCtx) => AlertDialog(
              title: const Text('Account Disabled'),
              content: Text(reason),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('OK'),
                ),
              ],
            ),
          ));
        }
      }
      return;
    }

    _incidentsRef = db.ref('incidents');
    _incidentsSub = _incidentsRef!.onValue.listen(_onIncidents);
    _closingRef = db.ref('users/${user.uid}/closingInfo');
    _closingSub = _closingRef!.onValue.listen(_onClosingInfo);
    _violationRef = db.ref('users/${user.uid}/violationNotice');
    _violationSub = _violationRef!.onValue.listen(_onViolationNotice);
  }

  Future<void> _detachStreams() async {
    await _incidentsSub?.cancel();
    await _closingSub?.cancel();
    await _violationSub?.cancel();
    _incidentsSub = null;
    _closingSub = null;
    _violationSub = null;
    _incidentsRef = null;
    _closingRef = null;
    _violationRef = null;
    _cancelClosingTimer();
    _cancelViolationTimer();
    _closingInfo = null;
    _closingThresholds = {};
    _deliveredThresholds.clear();
    _handledIncidents.clear();
    _closingDialogOpen = false;
    _violationActive = false;
    _violationDialogOpen = false;
    _violationMessage = '';
    _violationIntervalSeconds = 180;
  }

  void _cancelClosingTimer() {
    _closingTimer?.cancel();
    _closingTimer = null;
  }

  void _cancelViolationTimer() {
    _violationTimer?.cancel();
    _violationTimer = null;
  }

  int? _asInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  void _onIncidents(DatabaseEvent event) {
    if (_uid == null) return;
    final data = event.snapshot.value;
    if (data is Map) {
      data.forEach((key, raw) {
        if (raw is Map) {
          final uid = raw['uid']?.toString();
          if (uid != _uid) return;
          final status = (raw['status'] ?? '').toString().toUpperCase();
          final incidentId = key.toString();
          if (status == 'PENDING_USER_CONFIRM' &&
              !_handledIncidents.contains(incidentId)) {
            final desc = (raw['description'] ?? '').toString();
            _handledIncidents.add(incidentId);
            _promptIncidentResolution(incidentId, desc);
        } else if (status != 'PENDING_USER_CONFIRM') {
          _handledIncidents.remove(incidentId);
          }
        }
      });
    }
  }

  Future<void> _promptIncidentResolution(
      String incidentId, String description) async {
    if (!mounted) return;
    final ctx = navigatorKey.currentContext ?? context;
    if (ctx == null) return;
    final bool? resolved = await showDialog<bool>(
      context: ctx,
      barrierDismissible: true,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Issue resolved?'),
        content: Text('Issue "$description" resolved?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('No'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Yes'),
          ),
        ],
      ),
    );
    final ref = FirebaseDatabase.instance.ref('incidents/$incidentId');
    if (resolved == true) {
      await ref.update({
        'status': 'RESOLVED',
        'resolvedAt': DateTime.now().millisecondsSinceEpoch,
      });
    } else if (resolved == false) {
      await ref.update({'status': 'OPEN'});
    } else {
      _handledIncidents.remove(incidentId);
    }
  }

  void _onClosingInfo(DatabaseEvent event) {
    final previousTxId = _closingInfo?['txId']?.toString();
    final value = event.snapshot.value;
    if (value is Map) {
      _closingInfo = Map<String, dynamic>.from(value);
      final thresholds = _closingInfo?['thresholds'];
      if (thresholds is Map) {
        _closingThresholds =
            thresholds.map((key, val) => MapEntry(key.toString(), val));
      } else {
        _closingThresholds = {};
      }
      final nextTxId = _closingInfo?['txId']?.toString();
      if (previousTxId != null && nextTxId != null && previousTxId != nextTxId) {
        _deliveredThresholds.clear();
      } else if (previousTxId == null && nextTxId != null) {
        _deliveredThresholds.clear();
      }
      _deliveredThresholds.removeWhere(
        (key) =>
            (_closingThresholds[key] as Map?)?['status']?.toString().toLowerCase() ==
            'delivered',
      );
      _scheduleClosingTimer();
      _checkClosingWarnings();
    } else {
      _closingInfo = null;
      _closingThresholds = {};
      _deliveredThresholds.clear();
      _cancelClosingTimer();
    }
  }

  void _scheduleClosingTimer() {
    _cancelClosingTimer();
    _closingTimer =
        Timer.periodic(const Duration(seconds: 45), (_) => _checkClosingWarnings());
  }

  void _checkClosingWarnings() {
    if (!mounted || _uid == null || _closingInfo == null || _closingDialogOpen) {
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final entries = _closingThresholds.entries.toList()
      ..sort((a, b) {
        final aKey = int.tryParse(a.key) ?? 0;
        final bKey = int.tryParse(b.key) ?? 0;
        return aKey.compareTo(bKey);
      });
    for (final entry in entries) {
      final key = entry.key;
      final raw = entry.value;
      if (raw is Map) {
        final status = (raw['status'] ?? '').toString().toLowerCase();
        if (status == 'delivered' || _deliveredThresholds.contains(key)) {
          continue;
        }
        final notifyAt = _asInt(raw['notifyAt']);
        if (notifyAt != null && notifyAt <= now) {
          final minutesLeft = int.tryParse(key) ?? _computeMinutesLeft(notifyAt);
          _closingDialogOpen = true;
          _showClosingWarning(key, minutesLeft).whenComplete(() {
            _closingDialogOpen = false;
          });
          break;
        }
      }
    }
  }

  int _computeMinutesLeft(int notifyAt) {
    final deadline = _closingInfo != null ? _asInt(_closingInfo!['deadline']) : null;
    final target = deadline ?? notifyAt;
    final diff = target - DateTime.now().millisecondsSinceEpoch;
    if (diff <= 0) return 0;
    return (diff / 60000).ceil();
  }

  String _closingMessageForMinutes(int minutes) {
    if (minutes >= 60) {
      return 'Mall will close in 1 hour. Please be advised that we do not allow overnight parking.';
    } else if (minutes >= 30) {
      return 'Mall will close in 30 minutes. Please be advised that we do not allow overnight parking.';
    } else if (minutes >= 15) {
      return 'Mall will close in 15 minutes. Please head to the exit; overnight parking is not allowed.';
    } else if (minutes >= 5) {
      return 'Mall will close in 5 minutes. Please proceed to the exit; overnight parking is not allowed.';
    }
    return 'Mall is closing now. Please proceed to the exit; overnight parking is not allowed.';
  }

  Future<void> _showClosingWarning(String key, int minutesLeft) async {
    if (!mounted) return;
    final ctx = navigatorKey.currentContext ?? context;
    if (ctx == null) return;
    final message = _closingMessageForMinutes(minutesLeft);
    await showDialog<void>(
      context: ctx,
      barrierDismissible: true,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Mall Closing Reminder'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    _deliveredThresholds.add(key);
    await _markThresholdDelivered(key);
  }

  Future<void> _markThresholdDelivered(String key) async {
    if (_uid == null) return;
    try {
      await FirebaseDatabase.instance
          .ref('users/$_uid/closingInfo/thresholds/$key')
          .update({
        'status': 'delivered',
        'deliveredAt': ServerValue.timestamp,
      });
      final current = _closingThresholds[key];
      if (current is Map) {
        current['status'] = 'delivered';
        current['deliveredAt'] = DateTime.now().millisecondsSinceEpoch;
        _closingThresholds[key] = current;
      }
    } catch (_) {}
  }

  void _onViolationNotice(DatabaseEvent event) {
    final value = event.snapshot.value;
    if (value is Map) {
      final map = Map<String, dynamic>.from(value);
      final active = map['active'] == true;
      final message =
          (map['message'] ?? 'Parking violation reported.').toString();
      final repeat = _asInt(map['repeatSeconds']) ?? 180;
      _violationMessage = message;
      _violationIntervalSeconds = repeat.clamp(60, 600).toInt();
      if (active) {
        final wasActive = _violationActive;
        _violationActive = true;
        if (!wasActive) {
          _startViolationLoop();
        }
      } else {
        if (_violationActive) {
          _violationActive = false;
          _cancelViolationTimer();
        }
      }
    } else {
      if (_violationActive) {
        _violationActive = false;
        _cancelViolationTimer();
      }
    }
  }

  void _startViolationLoop() {
    _cancelViolationTimer();
    _showViolationDialog();
  }

  void _queueViolationReminder() {
    _cancelViolationTimer();
    if (!_violationActive) return;
    _violationTimer = Timer(
      Duration(seconds: _violationIntervalSeconds),
      () {
        if (_violationActive) {
          _showViolationDialog();
        }
      },
    );
  }

  Future<void> _showViolationDialog() async {
    if (!_violationActive || _violationDialogOpen || !mounted) {
      _queueViolationReminder();
      return;
    }
    final ctx = navigatorKey.currentContext ?? context;
    if (ctx == null) {
      _queueViolationReminder();
      return;
    }
    _violationDialogOpen = true;
    await showDialog<void>(
      context: ctx,
      barrierDismissible: false,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Violation Notice'),
        content: Text(_violationMessage.isNotEmpty
            ? _violationMessage
            : 'A parking violation has been reported.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    _violationDialogOpen = false;
    await _ackViolationNotice();
    if (_violationActive) {
      _queueViolationReminder();
    }
  }

  Future<void> _ackViolationNotice() async {
    if (_uid == null) return;
    try {
      await FirebaseDatabase.instance
          .ref('users/$_uid/violationNotice')
          .update({'lastAcknowledgedAt': ServerValue.timestamp});
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
