import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:cygo_ps/utils/ban_utils.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final lastNameController = TextEditingController();
  final firstNameController = TextEditingController();
  final middleInitialController = TextEditingController();
  final contactController = TextEditingController();
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmPasswordController = TextEditingController();
  final pwdNumberController = TextEditingController();
  String _selectedUserType = 'regular';
  bool loading = false;
  @override
  void dispose() {
    lastNameController.dispose();
    firstNameController.dispose();
    middleInitialController.dispose();
    contactController.dispose();
    emailController.dispose();
    passwordController.dispose();
    confirmPasswordController.dispose();
    pwdNumberController.dispose();
    super.dispose();
  }

  String generateUniqueId() {
    final random = Random();
    return DateTime.now().millisecondsSinceEpoch.toString() +
        random.nextInt(999999).toString();
  }

  Future<void> register() async {
    setState(() => loading = true);
    try {
      // Build display name: Last, First M
      String last = lastNameController.text.trim();
      String first = firstNameController.text.trim();
      String mi = middleInitialController.text.trim();
      String displayName = last.isEmpty && first.isEmpty
          ? ''
          : (last + (last.isNotEmpty ? ', ' : '') + first + (mi.isNotEmpty ? ' ' + mi[0].toUpperCase() + '.' : ''));

      // Validate PH contact number: must be 11 digits and start with 09
      final contact = contactController.text.trim();
      final contactRe = RegExp(r'^09\d{9}$');
      if (!contactRe.hasMatch(contact)) {
        setState(() => loading = false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Contact number must be 11 digits and start with 09.')),
          );
        }
        return;
      }
      // Validate modern password rules: >=8, upper, lower, number, special
      final pwd = passwordController.text.trim();
      final re = RegExp(r'^(?=.*[a-z])(?=.*[A-Z])(?=.*\d)(?=.*[^\w\s]).{8,}$');
      if (!re.hasMatch(pwd)) {
        setState(() => loading = false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Password must be 8+ characters with upper, lower, number, and special character.')),
          );
        }
        return;
      }
      // Validate passwords match
      if (confirmPasswordController.text.trim() != passwordController.text.trim()) {
        setState(() => loading = false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Passwords do not match')),
          );
        }
        return;
      }
      final wantsPwd = _selectedUserType == 'pwd';
      final pwdNumberText = pwdNumberController.text.trim();
      if (wantsPwd && pwdNumberText.isEmpty) {
        setState(() => loading = false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Please enter your PWD ID number.')),
          );
        }
        return;
      }

      // Create Firebase Auth user
      final banRecord = await findBanRecord(
        email: emailController.text.trim(),
        contact: contact,
      );
      if (banRecord != null) {
        setState(() => loading = false);
        if (mounted) {
          final reason = (banRecord['reason'] ?? 'This account has been banned.').toString();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(reason.length > 120 ? reason.substring(0, 120) : reason)),
          );
        }
        return;
      }

      UserCredential userCred = await FirebaseAuth.instance
          .createUserWithEmailAndPassword(
        email: emailController.text.trim(),
        password: passwordController.text.trim(),
      );

      String uid = userCred.user!.uid;
      try {
        await userCred.user!.sendEmailVerification();
      } catch(_) {}
      String qrCodeData = generateUniqueId();

      final DatabaseReference rootRef = FirebaseDatabase.instance.ref();

      // Save user details in Realtime Database
      await rootRef.child("users/$uid").set({
        "displayName": displayName,
        "contactNumber": contactController.text.trim(),
        "email": emailController.text.trim(),
        "isPWD": false,
        "pwdStatus": wantsPwd ? "pending" : "none",
        "pwdNumber": wantsPwd ? pwdNumberText : "",
        "userType": _selectedUserType,
        "qrCodeData": qrCodeData,
        "activeTransaction": null
      });

      if (wantsPwd) {
        await rootRef.child("pwdRequests/$uid").set({
          "status": "pending",
          "pwdNumber": pwdNumberText,
          "submittedAt": DateTime.now().toIso8601String(),
          "source": "registration"
        });
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            wantsPwd
                ? 'Check your email to verify your account. PWD status will be reviewed.'
                : 'Check your email to verify your account.',
          ),
        ),
      );
      if (mounted) Navigator.pop(context);
    } on FirebaseAuthException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message ?? 'Error')),
      );
    } finally {
      if (mounted) {
        setState(() => loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: SingleChildScrollView( // prevents overflow when keyboard opens
          child: Column(
            children: [
              Image.asset(
                'assets/image.png',
                height: 200,
                width: 200,
              ),
              const SizedBox(height: 20.0),

              // Name inputs: Last, First, M.I.
              Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: TextField(
                      controller: lastNameController,
                      decoration: const InputDecoration(
                        labelText: "Last Name",
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 4,
                    child: TextField(
                      controller: firstNameController,
                      decoration: const InputDecoration(
                        labelText: "First Name",
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: middleInitialController,
                      inputFormatters: [LengthLimitingTextInputFormatter(1)],
                      decoration: const InputDecoration(
                        labelText: "M.I.",
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16.0),

              // Contact input
              TextField(
                controller: contactController,
                keyboardType: TextInputType.phone,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(11),
                ],
                decoration: const InputDecoration(
                  labelText: "Contact Number",
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16.0),
              DropdownButtonFormField<String>(
                value: _selectedUserType,
                decoration: const InputDecoration(
                  labelText: "User Type",
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'regular',
                    child: Text('Regular User'),
                  ),
                  DropdownMenuItem(
                    value: 'pwd',
                    child: Text('PWD (requires verification)'),
                  ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    _selectedUserType = value;
                    if (_selectedUserType != 'pwd') {
                      pwdNumberController.clear();
                    }
                  });
                },
              ),
              if (_selectedUserType == 'pwd') ...[
                const SizedBox(height: 16.0),
                TextField(
                  controller: pwdNumberController,
                  keyboardType: TextInputType.number,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(12),
                  ],
                  decoration: const InputDecoration(
                    labelText: "PWD ID Number",
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 6),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    "Upload of supporting documents is still required after registration.",
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ),
              ],
              if (_selectedUserType != 'pwd') const SizedBox(height: 16.0) else const SizedBox(height: 12),

              // Email input
              TextField(
                controller: emailController,
                decoration: const InputDecoration(
                  labelText: "Email",
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16.0),

              // Password input
              TextField(
                controller: passwordController,
                decoration: const InputDecoration(
                  labelText: "Password",
                  border: OutlineInputBorder(),
                ),
                obscureText: true,
              ),
              const SizedBox(height: 12.0),
              TextField(
                controller: confirmPasswordController,
                decoration: const InputDecoration(
                  labelText: "Re-type Password",
                  border: OutlineInputBorder(),
                ),
                obscureText: true,
              ),
              const SizedBox(height: 30.0),

              // Register button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color.fromRGBO(251, 255, 18, 1),
                  ),
                  onPressed: loading ? null : register,
                  child: loading
                      ? const CircularProgressIndicator()
                      : const Text("Register"),
                ),
              ),

              // Cancel button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context); // go back to home
                  },
                  child: const Text("Cancel"),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
