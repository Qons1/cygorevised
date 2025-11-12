import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:io';
import 'dart:convert';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';

class EditProfilePage extends StatefulWidget {
  final String currentUserName;
  final String currentProfileImageUrl;

  const EditProfilePage({
    super.key,
    required this.currentUserName,
    required this.currentProfileImageUrl,
  });

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  late TextEditingController _lastNameController;
  late TextEditingController _firstNameController;
  late TextEditingController _middleInitialController;
  late TextEditingController _profileImageController;
  late TextEditingController _contactController;
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _passwordConfirmController = TextEditingController();
  final ImagePicker _picker = ImagePicker();
  File? _newAvatar;
  bool _saving = false;

  static const String _cloudName = 'dy5kbbskp';
  static const String _uploadPreset = 'reports_img';

  @override
  void initState() {
    super.initState();
    _lastNameController = TextEditingController(text: '');
    _firstNameController = TextEditingController(text: '');
    _middleInitialController = TextEditingController(text: '');
    _profileImageController = TextEditingController(text: widget.currentProfileImageUrl);
    _contactController = TextEditingController(text: '');
    _loadCurrentFromDb();
  }

  @override
  void dispose() {
    _lastNameController.dispose();
    _firstNameController.dispose();
    _middleInitialController.dispose();
    _profileImageController.dispose();
    _contactController.dispose();
    _passwordController.dispose();
    _passwordConfirmController.dispose();
    super.dispose();
  }

  Future<void> _loadCurrentFromDb() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final snap = await FirebaseDatabase.instance.ref('users/' + user.uid).get();
    if (snap.exists && snap.value is Map) {
      final data = Map<String, dynamic>.from(snap.value as Map);
      if (data['displayName'] is String && (data['displayName'] as String).isNotEmpty) {
        final dn = (data['displayName'] as String).trim();
        // Parse pattern: Last, First M.
        final parts = dn.split(',');
        if (parts.length >= 2) {
          _lastNameController.text = parts[0].trim();
          final rest = parts.sublist(1).join(',').trim();
          final restParts = rest.split(' ');
          if (restParts.isNotEmpty) _firstNameController.text = restParts[0].trim();
          if (restParts.length >= 2) {
            final mi = restParts[1].replaceAll('.', '').trim();
            if (mi.isNotEmpty) _middleInitialController.text = mi[0].toUpperCase();
          }
        } else {
          _firstNameController.text = dn;
        }
      }
      if (data['profileImageUrl'] is String && (data['profileImageUrl'] as String).isNotEmpty) {
        _profileImageController.text = data['profileImageUrl'] as String;
      }
      if (data['contactNumber'] is String) {
        _contactController.text = data['contactNumber'] as String;
      }
      setState(() {});
    }
  }

  Future<void> _pickNewAvatar() async {
    final XFile? picked = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 85);
    if (picked != null) {
      setState(() {
        _newAvatar = File(picked.path);
      });
    }
  }

  Future<String?> _uploadAvatar(File file) async {
    final uri = Uri.parse('https://api.cloudinary.com/v1_1/' + _cloudName + '/image/upload');
    final req = http.MultipartRequest('POST', uri)
      ..fields['upload_preset'] = _uploadPreset
      ..files.add(await http.MultipartFile.fromPath('file', file.path));
    final resp = await req.send();
    final body = await resp.stream.bytesToString();
    if (resp.statusCode != 200 && resp.statusCode != 201) return null;
    final decoded = json.decode(body) as Map<String, dynamic>;
    return decoded['secure_url'] as String?;
  }

  Future<void> _saveProfile() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    // Compose display name: Last, First M.
    final last = _lastNameController.text.trim();
    final first = _firstNameController.text.trim();
    final miTxt = _middleInitialController.text.trim();
    final updatedName = (last.isEmpty && first.isEmpty)
        ? ''
        : (last + (last.isNotEmpty ? ', ' : '') + first + (miTxt.isNotEmpty ? ' ' + miTxt[0].toUpperCase() + '.' : ''));
    String updatedImageUrl = _profileImageController.text.trim();
    final String contact = _contactController.text.trim();

    setState(() => _saving = true);
    try {
      if (_newAvatar != null) {
        final url = await _uploadAvatar(_newAvatar!);
        if (url != null) {
          updatedImageUrl = url;
          _profileImageController.text = url;
        }
      }

      // Validate PH contact number: must be 11 digits and start with 09
      final contactRe = RegExp(r'^09\d{9}$');
      if (contact.isNotEmpty && !contactRe.hasMatch(contact)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Contact number must be 11 digits and start with 09.')),
          );
        }
        setState(() => _saving = false);
        return;
      }

      // Update Firebase Auth profile
      await user.updateDisplayName(updatedName);
      if (updatedImageUrl.isNotEmpty) {
        await user.updatePhotoURL(updatedImageUrl);
      }

      // Update password if provided and confirmed; enforce strength
      final newPassword = _passwordController.text.trim();
      final newPassword2 = _passwordConfirmController.text.trim();
      if (newPassword.isNotEmpty) {
        final re = RegExp(r'^(?=.*[a-z])(?=.*[A-Z])(?=.*\d)(?=.*[^\w\s]).{8,}$');
        if (!re.hasMatch(newPassword)) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Password must be 8+ characters with upper, lower, number, and special character.')),
            );
          }
          setState(() => _saving = false);
          return;
        }
        if (newPassword2 != newPassword) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Passwords do not match')),
            );
          }
          setState(() => _saving = false);
          return;
        }
        await user.updatePassword(newPassword);
      }

      // Update Realtime Database profile
      final updates = <String, dynamic>{
        'displayName': updatedName,
        'profileImageUrl': updatedImageUrl,
      };
      if (contact.isNotEmpty) {
        updates['contactNumber'] = contact;
      }
      await FirebaseDatabase.instance.ref('users/' + user.uid).update(updates);

      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Profile updated!')));
      Navigator.pop(context, {
        'userName': updatedName,
        'profileImageUrl': updatedImageUrl,
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Update failed: ' + e.toString())));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: const Text('Edit Profile'),
        backgroundColor: Colors.amber,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            CircleAvatar(
              radius: 48,
              backgroundImage: _newAvatar != null
                  ? FileImage(_newAvatar!)
                  : (widget.currentProfileImageUrl.isNotEmpty
                      ? NetworkImage(widget.currentProfileImageUrl) as ImageProvider
                      : (FirebaseAuth.instance.currentUser?.photoURL != null
                          ? NetworkImage(FirebaseAuth.instance.currentUser!.photoURL!)
                          : const AssetImage('assets/profile.png'))),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _pickNewAvatar,
              child: const Text('Change Photo'),
            ),
            Row(
              children: [
                Expanded(
                  flex: 4,
                  child: TextField(
                    controller: _lastNameController,
                    decoration: const InputDecoration(
                      labelText: 'Last Name',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 4,
                  child: TextField(
                    controller: _firstNameController,
                    decoration: const InputDecoration(
                      labelText: 'First Name',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _middleInitialController,
                    inputFormatters: [LengthLimitingTextInputFormatter(1)],
                    decoration: const InputDecoration(
                      labelText: 'M.I.',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _contactController,
              keyboardType: TextInputType.phone,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(11),
              ],
              decoration: const InputDecoration(
                labelText: 'Contact Number (11 digits, starts with 09)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _profileImageController,
              decoration: const InputDecoration(
                labelText: 'Profile Image URL',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _passwordController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'New Password',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passwordConfirmController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Re-type New Password',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.amber,
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _saving ? null : _saveProfile,
              child: const Text(
                'Save',
                style: TextStyle(fontSize: 18),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
