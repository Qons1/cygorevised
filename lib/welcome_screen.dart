import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'qr_code_screen.dart';
import 'package:cygo_ps/app_drawer.dart';
import 'package:slide_to_act/slide_to_act.dart';
import 'vehicle_selection_screen.dart';

class WelcomeScreen extends StatefulWidget {
  final String userName;
  final String profileImageUrl;

  const WelcomeScreen({
    super.key,
    required this.userName,
    required this.profileImageUrl,
  });

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final DatabaseReference _layoutRef =
      FirebaseDatabase.instance.ref('/configurations/layout/slotsByFloor');

  int carCount = 0;
  int motorCount = 0;
  int pwdCount = 0;
  StreamSubscription<DatabaseEvent>? _layoutSub;
  String _nowText = '';

  static const String _instructionsContent = '''
Step 1 — Swipe to Start
Begin your parking transaction by swiping on the main screen.

Step 2 — Select Vehicle Type
Choose whether you are parking a Car 🚗 or Motorcycle 🏍️.

Step 3 — Scan QR for Entry
Present and scan your personal QR code at the entrance to access the parking area.

Step 4 — Proceed to Assigned Slot
Follow the instructions on the app to locate your designated parking space.

Step 5 — Need Help? Report Issues or Incidents
Send reports for accidents, blocked slots, or assistance through the Report page so mall security and admins are alerted.

Step 6 — Pay & Exit Safely
Once your parking fee is paid through GCash, scan your QR code at the exit to finish your transaction.

Reminders
- Keep notifications enabled so you receive closing countdowns (60/30/15/5 minutes), manual violation notices, and audit actions from admins.
- Make sure your plate is readable when entering; entry snapshots are stored for security and disputes.
- Bans are enforced by email and contact number—violations or unpaid sessions may lead to a blocked account.
- Once you exit, wait for the app to confirm that your slot is cleared before attempting another entry.
''';

  @override
  void initState() {
    super.initState();
    _layoutSub = _layoutRef.onValue.listen((event) {
      final data = event.snapshot.value;
      int newCar = 0;
      int newMotor = 0;
      int newPwd = 0;
      if (data is Map) {
        data.forEach((floor, types) {
          if (types is Map) {
            final carList = types['Car'];
            final motorList = types['Motorcycle'];
            final pwdList = types['PWD'];
            newCar += _countSlots(carList);
            newMotor += _countSlots(motorList);
            newPwd += _countSlots(pwdList);
          }
        });
      } else if (data is List) {
        for (final types in data) {
          if (types is Map) {
            final carList = types['Car'];
            final motorList = types['Motorcycle'];
            final pwdList = types['PWD'];
            newCar += _countSlots(carList);
            newMotor += _countSlots(motorList);
            newPwd += _countSlots(pwdList);
          }
        }
      }
      // subtract occupied
      int occCar = 0, occMotor = 0, occPwd = 0;
      // read once for current value
      // use occupied path; if missing, treat as zero
      // we do a quick async read; UI updates next tick
      FirebaseDatabase.instance.ref('/configurations/layout/occupied').get().then((snap){
        if (snap.exists && snap.value is Map) {
          final occ = Map<String, dynamic>.from(snap.value as Map);
          occ.forEach((k,v){
            if (v is Map) {
              final st = (v['status'] ?? '').toString().toUpperCase();
              if (st == 'OCCUPIED') {
              final type = (v['vehicleType'] ?? '').toString().toUpperCase();
              if (type == 'MOTORCYCLE') {
                occMotor++;
              } else if (type == 'PWD') {
                occPwd++;
              } else {
                occCar++;
              }
              }
            }
          });
        }
        if (!mounted) return;
        setState((){
          carCount = (newCar - occCar).clamp(0, newCar);
          motorCount = (newMotor - occMotor).clamp(0, newMotor);
          pwdCount = (newPwd - occPwd).clamp(0, newPwd);
        });
      });
    });

    // live clock
    _nowText = _formatNow();
    _tickClock();
    WidgetsBinding.instance.addPostFrameCallback((_) => _presentInstructions());
  }

  int _countSlots(dynamic list) {
    if (list is List) {
      // list items can be strings or objects {id, name}
      return list.length;
    }
    return 0;
  }

  void _tickClock() async {
    // simple timer using periodic Future
    while (mounted) {
      await Future.delayed(const Duration(seconds: 1));
      setState(() { _nowText = _formatNow(); });
    }
  }

  String _formatNow(){
    final now = DateTime.now();
    return "${now.month}/${now.day}/${now.year} ${now.hour % 12 == 0 ? 12 : now.hour % 12}:${now.minute.toString().padLeft(2,'0')} ${now.hour>=12?'PM':'AM'}";
  }

  @override
  void dispose() {
    _layoutSub?.cancel();
    super.dispose();
  }

  Future<void> _presentInstructions() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final double availableWidth = MediaQuery.of(ctx).size.width * 0.9;
        final double dialogWidth = availableWidth > 420 ? 420 : availableWidth;
        return AlertDialog(
          title: const Text('How CYGO Parking Works'),
          content: SizedBox(
            width: dialogWidth,
            height: 360,
            child: Scrollbar(
              thumbVisibility: true,
              child: SingleChildScrollView(
                child: Text(
                  _instructionsContent,
                  style: const TextStyle(height: 1.4, fontSize: 13),
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Got it'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      drawer: AppDrawer(
        userName: widget.userName,
        profileImageUrl: widget.profileImageUrl,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 25.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Image.asset('assets/image.png', height: 50),
                  Builder(
                    builder: (context) => IconButton(
                      icon: const Icon(Icons.menu, size: 28),
                      onPressed: () => Scaffold.of(context).openDrawer(),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              "Welcome To CYGO Parking System!",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 20),
            const Text("Available Slots", style: TextStyle(fontSize: 18)),
            const SizedBox(height: 6),
            Text(_nowText, style: const TextStyle(fontSize: 14)),
            const SizedBox(height: 10),
            Container(
              width: 520,
              height: 150,
              margin: const EdgeInsets.symmetric(horizontal: 28),
              decoration: BoxDecoration(
                color: Colors.yellow[200],
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text("Car", style: TextStyle(fontSize: 16)),
                        const SizedBox(height: 8),
                        Text(
                          "$carCount",
                          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                  Container(width: 1, color: Colors.white),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text("Motorcycle", style: TextStyle(fontSize: 16)),
                        const SizedBox(height: 8),
                        Text(
                          "$motorCount",
                          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                  Container(width: 1, color: Colors.white),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text("PWD", style: TextStyle(fontSize: 16)),
                        const SizedBox(height: 8),
                        Text(
                          "$pwdCount",
                          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: SizedBox(
                width: 400,
                child: SlideAction(
                  borderRadius: 25,
                  text: "Slide to Proceed to Parking",
                  textStyle: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                  outerColor: Colors.amber,
                  innerColor: Colors.white,
                  onSubmit: () async {
                    try {
                      final u = FirebaseAuth.instance.currentUser;
                      if (u != null) {
                        final snap = await FirebaseDatabase.instance.ref('users/' + u.uid).get();
                        final activeTx = snap.child('activeTransaction').value?.toString();
                        if (activeTx != null && activeTx.isNotEmpty) {
                          Navigator.of(context).pushReplacement(
                            MaterialPageRoute(builder: (_) => QRCodeScreen(vehicleType: 'CAR', existingTxId: activeTx)),
                          );
                          return;
                        }
                      }
                    } catch (_) {}
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const VehicleSelectionScreen()),
                    );
                  },
                  sliderButtonIcon: const Icon(Icons.arrow_forward, color: Colors.black),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
