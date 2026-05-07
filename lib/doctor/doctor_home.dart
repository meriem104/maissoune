// lib/doctor/doctor_home.dart
// Updated: added AI Assistant tab (index 3), Requests moved to index 4

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'doctor_colors.dart';
import 'dashboard_screen.dart';
import 'patient_screen.dart';
import 'appointment_screen.dart';
import 'assistant_screen.dart';
import 'requests_profile_screen.dart';
import 'profile_screen.dart';

class DoctorHome extends StatefulWidget {
  const DoctorHome({super.key});
  @override
  State<DoctorHome> createState() => _DoctorHomeState();
}

class _DoctorHomeState extends State<DoctorHome> {
  int _currentIndex = 0;

  final List<Widget> _screens = const [
    DashboardScreen(),    // 0 – Home
    PatientListScreen(),  // 1 – Patients
    AppointmentScreen(),  // 2 – Schedule
    AssistantScreen(),    // 3 – Assistant  ← NEW
    RequestsScreen(),     // 4 – Requests
    ProfileScreen(),      // 5 – Profile
  ];

  // Live pending count badge for Requests tab
  Stream<int> get _pendingStream {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    return FirebaseFirestore.instance
        .collection('appointments')
        .where('doctorId', isEqualTo: uid)
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .map((s) => s.docs.length);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DC.bg,
      body: IndexedStack(index: _currentIndex, children: _screens),
      bottomNavigationBar: StreamBuilder<int>(
        stream: _pendingStream,
        builder: (context, snap) {
          final pendingCount = snap.data ?? 0;
          return Container(
            decoration: BoxDecoration(
              color: DC.surface,
              border: Border(top: BorderSide(color: DC.border, width: 1)),
            ),
            child: BottomNavigationBar(
              currentIndex: _currentIndex,
              onTap: (i) => setState(() => _currentIndex = i),
              backgroundColor: Colors.transparent,
              elevation: 0,
              selectedItemColor: DC.green,
              unselectedItemColor: DC.textMuted,
              type: BottomNavigationBarType.fixed,
              selectedLabelStyle:
                  const TextStyle(fontSize: 9, fontWeight: FontWeight.w600),
              unselectedLabelStyle: const TextStyle(fontSize: 9),
              items: [
                const BottomNavigationBarItem(
                  icon: Icon(Icons.grid_view_rounded),
                  label: 'Home',
                ),
                const BottomNavigationBarItem(
                  icon: Icon(Icons.people_alt_rounded),
                  label: 'Patients',
                ),
                const BottomNavigationBarItem(
                  icon: Icon(Icons.calendar_today_rounded),
                  label: 'Schedule',
                ),
                // ── Assistant tab ──────────────────────────────────────────
                const BottomNavigationBarItem(
                  icon: Icon(Icons.psychology_rounded),
                  label: 'Assistant',
                ),
                // ── Requests tab with live badge ───────────────────────────
                BottomNavigationBarItem(
                  icon: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const Icon(Icons.mark_email_unread_rounded),
                      if (pendingCount > 0)
                        Positioned(
                          top: -6,
                          right: -8,
                          child: Container(
                            width: 16, height: 16,
                            decoration: const BoxDecoration(
                              color: DC.danger,
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: Text(
                                pendingCount > 9 ? '9+' : '$pendingCount',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 8,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  label: 'Requests',
                ),
                const BottomNavigationBarItem(
                  icon: Icon(Icons.person_rounded),
                  label: 'Profile',
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
