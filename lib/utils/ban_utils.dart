import 'dart:convert';

import 'package:firebase_database/firebase_database.dart';

String encodeBanKey(String value) {
  final lower = value.trim().toLowerCase();
  final encoded = base64Url.encode(utf8.encode(lower));
  return encoded.replaceAll('=', '');
}

Future<Map<String, dynamic>?> findBanRecord({
  String? email,
  String? contact,
}) async {
  final DatabaseReference root = FirebaseDatabase.instance.ref();
  try {
    if (email != null && email.trim().isNotEmpty) {
      final snapshot =
          await root.child('banned/index/email/${encodeBanKey(email)}').get();
      if (snapshot.exists && snapshot.value is Map) {
        return Map<String, dynamic>.from(snapshot.value as Map);
      }
    }
    if (contact != null && contact.trim().isNotEmpty) {
      final snapshot =
          await root.child('banned/index/contact/${contact.trim()}').get();
      if (snapshot.exists && snapshot.value is Map) {
        return Map<String, dynamic>.from(snapshot.value as Map);
      }
    }
  } catch (_) {
    // ignore and fall through
  }
  return null;
}

