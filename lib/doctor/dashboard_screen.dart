import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'doctor_colors.dart';

import 'add_patient_screen.dart';
import 'records_screen.dart';
import 'reports_screen.dart';
import 'appointment_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  String _doctorName = 'Doctor';
  int _totalPatients = 0;

  // Realtime stream subscriptions
  StreamSubscription<QuerySnapshot>? _todaySub;
  StreamSubscription<QuerySnapshot>? _pendingSub;
  StreamSubscription<QuerySnapshot>? _patientsSub;

  List<Map<String, dynamic>> _todayApts = [];
  List<Map<String, dynamic>> _pendingApts = [];

  final String _uid = FirebaseAuth.instance.currentUser?.uid ?? '';

  @override
  void initState() {
    super.initState();
    _loadDoctorName();
    _subscribeStreams();
  }

  @override
  void dispose() {
    _todaySub?.cancel();
    _pendingSub?.cancel();
    _patientsSub?.cancel();
    super.dispose();
  }

  Future<void> _loadDoctorName() async {
    if (_uid.isEmpty) return;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('doctors')
          .doc(_uid)
          .get();
      if (doc.exists && mounted) {
        final data = doc.data()!;
        final first = data['firstName'] ?? '';
        final last = data['lastName'] ?? '';
        setState(() => _doctorName = 'Dr. $first $last'.trim());
      }
    } catch (_) {}
  }

  void _subscribeStreams() {
    if (_uid.isEmpty) return;
    final db = FirebaseFirestore.instance;

    // ── Today's appointments (real-time) ────────────────────────────────────
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    final endOfDay = startOfDay.add(const Duration(days: 1));

    _todaySub = db
        .collection('appointments')
        .where('doctorId', isEqualTo: _uid)
        .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay))
        .where('date', isLessThan: Timestamp.fromDate(endOfDay))
        .snapshots()
        .listen((snap) {
      final active = snap.docs.where((d) {
        final s = (d.data()['status'] as String? ?? '');
        return s != 'cancelled' && s != 'declined';
      }).toList();

      final apts = active.map((d) {
        final data = d.data();
        String time = data['time'] as String? ?? '';
        if (time.isEmpty) {
          final ts = data['date'] as Timestamp?;
          if (ts != null) {
            final dt = ts.toDate();
            time = '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
          } else {
            time = '--:--';
          }
        }
        return {
          'id': d.id,
          'name': data['patientName'] ?? 'Patient',
          'time': time,
          'type': data['service'] ?? data['type'] ?? 'Appointment',
          'status': data['status'] ?? 'confirmed',
          'patientId': data['patientId'] ?? '',
        };
      }).toList();

      apts.sort((a, b) => (a['time'] as String).compareTo(b['time'] as String));
      if (mounted) setState(() => _todayApts = apts);
    });

    // ── Pending requests (real-time) ─────────────────────────────────────────
    _pendingSub = db
        .collection('appointments')
        .where('doctorId', isEqualTo: _uid)
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .listen((snap) {
      final pending = snap.docs.map((d) {
        final data = d.data();
        DateTime? date;
        if (data['date'] is Timestamp) {
          date = (data['date'] as Timestamp).toDate();
        }
        return {
          'id': d.id,
          'name': data['patientName'] ?? 'Patient',
          'service': data['service'] ?? '—',
          'time': data['time'] ?? '—',
          'phone': data['patientPhone'] ?? '',
          'notes': data['notes'] ?? '',
          'patientId': data['patientId'] ?? '',
          'date': date,
          'rawData': data,
        };
      }).toList();
      if (mounted) setState(() => _pendingApts = pending);
    });

    // ── Total patients (real-time) ───────────────────────────────────────────
    _patientsSub = db
        .collection('doctors')
        .doc(_uid)
        .collection('patients')
        .snapshots()
        .listen((snap) {
      if (mounted) setState(() => _totalPatients = snap.docs.length);
    });
  }

  // ── Accept / Decline ────────────────────────────────────────────────────────
  Future<void> _updateStatus(
      String appointmentId, String status, Map<String, dynamic> data) async {
    try {
      final db = FirebaseFirestore.instance;

      // 1. Update global appointments collection
      await db.collection('appointments').doc(appointmentId).update({'status': status});

      // 2. Update doctor's subcollection (best-effort)
      try {
        await db
            .collection('doctors')
            .doc(_uid)
            .collection('appointments')
            .doc(appointmentId)
            .update({'status': status});
      } catch (_) {}

      // 3. Send patient notification
      final patientId = data['patientId'] as String?;
      if (patientId != null && patientId.isNotEmpty) {
        try {
          await db
              .collection('patients')
              .doc(patientId)
              .collection('notifications')
              .add({
            'type': 'appointment_update',
            'appointmentId': appointmentId,
            'doctorId': _uid,
            'doctorName': data['doctorName'] ?? '',
            'service': data['service'] ?? '',
            'date': data['date'],
            'time': data['time'] ?? '',
            'status': status,
            'message': status == 'confirmed'
                ? 'Your appointment has been confirmed by the doctor.'
                : 'Your appointment request was declined.',
            'createdAt': Timestamp.now(),
          });
        } catch (_) {}
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
            status == 'confirmed' ? '✅ Appointment confirmed' : '❌ Appointment declined',
            style: const TextStyle(color: DC.text),
          ),
          backgroundColor: DC.card,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: (status == 'confirmed' ? DC.green : Colors.red).withOpacity(0.5),
            ),
          ),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: DC.danger),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DC.bg,
      body: Container(
        decoration: const BoxDecoration(gradient: DC.bgGrad),
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(context),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  physics: const BouncingScrollPhysics(),
                  children: [
                    _buildStatsRow(),
                    const SizedBox(height: 20),
                    _buildQuickActions(context),
                    const SizedBox(height: 20),
                    _buildTodaySchedule(),
                    const SizedBox(height: 20),
                    _buildPendingRequests(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Header ───────────────────────────────────────────────────────────────────
  Widget _buildHeader(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Row(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Good morning,', style: TextStyle(fontSize: 12, color: DC.textSub)),
              const SizedBox(height: 2),
              Text(_doctorName,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: DC.text)),
            ],
          ),
          const Spacer(),
          Container(
            decoration: BoxDecoration(
              color: DC.card,
              shape: BoxShape.circle,
              border: Border.all(color: DC.border),
            ),
            child: IconButton(
              icon: Stack(
                clipBehavior: Clip.none,
                children: [
                  const Icon(Icons.notifications_outlined, color: DC.green),
                  if (_pendingApts.isNotEmpty)
                    Positioned(
                      top: -4,
                      right: -4,
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: const BoxDecoration(
                          color: DC.warning,
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Text(
                            '${_pendingApts.length}',
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              onPressed: () => _showNotifications(context),
            ),
          ),
        ],
      ),
    );
  }

  void _showNotifications(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: DC.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Notifications',
                style: TextStyle(color: DC.text, fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            if (_pendingApts.isEmpty)
              const Center(
                child: Column(
                  children: [
                    Icon(Icons.notifications_none_rounded, color: DC.textMuted, size: 40),
                    SizedBox(height: 8),
                    Text('No notifications yet', style: TextStyle(color: DC.textSub)),
                  ],
                ),
              )
            else
              ...(_pendingApts.take(5).map((p) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: DC.warning.withOpacity(0.12),
                      child: const Icon(Icons.pending_actions_rounded,
                          color: DC.warning, size: 18),
                    ),
                    title: Text('${p['name']} requested an appointment',
                        style: const TextStyle(color: DC.text, fontSize: 13)),
                    subtitle: Text(p['service'] as String,
                        style: const TextStyle(color: DC.textSub, fontSize: 11)),
                  ))),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  // ── Stats row ─────────────────────────────────────────────────────────────────
  Widget _buildStatsRow() {
    final todayCount = _todayApts
        .where((a) =>
            (a['status'] as String) == 'confirmed' ||
            (a['status'] as String) == 'pending')
        .length;

    return Row(
      children: [
        _statCard(_totalPatients.toString(), 'Total Patients', Icons.people_outline, DC.green),
        const SizedBox(width: 12),
        _statCard(todayCount.toString(), 'Today Visits', Icons.calendar_today_outlined, DC.info),
        const SizedBox(width: 12),
        _statCard(_pendingApts.length.toString(), 'Pending', Icons.pending_actions_outlined, DC.warning),
      ],
    );
  }

  Widget _statCard(String val, String label, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: DC.cardDecoration,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(height: 10),
            Text(val,
                style: const TextStyle(color: DC.text, fontSize: 20, fontWeight: FontWeight.bold)),
            Text(label, style: const TextStyle(color: DC.textSub, fontSize: 10)),
          ],
        ),
      ),
    );
  }

  // ── Quick actions ─────────────────────────────────────────────────────────────
  Widget _buildQuickActions(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Quick Actions',
            style: TextStyle(color: DC.text, fontWeight: FontWeight.bold, fontSize: 15)),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _actionBtn(Icons.person_add_rounded, 'Add Patient', DC.green, () async {
              await Navigator.push(
                  context, MaterialPageRoute(builder: (_) => const AddPatientScreen()));
            }),
            _actionBtn(Icons.assignment_rounded, 'Records', DC.info, () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const RecordsScreen()));
            }),
            _actionBtn(Icons.bar_chart_rounded, 'Reports', DC.danger, () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const ReportsScreen()));
            }),
          ],
        ),
      ],
    );
  }

  Widget _actionBtn(IconData icon, String label, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 56, height: 56,
            decoration: BoxDecoration(
              color: color.withOpacity(0.1),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: color.withOpacity(0.3)),
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(height: 6),
          Text(label, style: const TextStyle(color: DC.textSub, fontSize: 10)),
        ],
      ),
    );
  }

  // ── Today's Schedule ──────────────────────────────────────────────────────────
  Widget _buildTodaySchedule() {
    final visible = _todayApts
        .where((a) =>
            (a['status'] as String) == 'confirmed' ||
            (a['status'] as String) == 'pending')
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text("Today's Schedule",
                style: TextStyle(color: DC.text, fontWeight: FontWeight.bold, fontSize: 15)),
            const Spacer(),
            Text('${visible.length} apt${visible.length == 1 ? '' : 's'}',
                style: const TextStyle(color: DC.textSub, fontSize: 12)),
          ],
        ),
        const SizedBox(height: 12),
        if (visible.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: DC.cardDecoration,
            child: const Center(
              child: Column(
                children: [
                  Icon(Icons.calendar_today_outlined, color: DC.textMuted, size: 36),
                  SizedBox(height: 8),
                  Text('No appointments today', style: TextStyle(color: DC.textSub, fontSize: 13)),
                ],
              ),
            ),
          )
        else
          ...visible.map((a) => _aptCard(
                a['name'] as String,
                a['time'] as String,
                a['type'] as String,
                a['status'] as String,
              )),
      ],
    );
  }

  Widget _aptCard(String name, String time, String type, String status) {
    final isConfirmed = status == 'confirmed';
    final color = isConfirmed ? DC.green : DC.warning;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: DC.cardDecoration,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color.withOpacity(0.3)),
            ),
            child: Text(time,
                style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 13)),
          ),
          const SizedBox(width: 14),
          CircleAvatar(
            radius: 18,
            backgroundColor: color.withOpacity(0.1),
            child: Text(name.isNotEmpty ? name[0] : '?',
                style: TextStyle(color: color, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(color: DC.text, fontWeight: FontWeight.w600)),
                Text(type, style: const TextStyle(color: DC.textSub, fontSize: 12)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: color.withOpacity(0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color.withOpacity(0.35)),
            ),
            child: Text(
              isConfirmed ? 'CONFIRMED' : 'PENDING',
              style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  // ── Pending Requests ──────────────────────────────────────────────────────────
  Widget _buildPendingRequests() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('Pending Requests',
                style: TextStyle(color: DC.text, fontWeight: FontWeight.bold, fontSize: 15)),
            const Spacer(),
            if (_pendingApts.isNotEmpty)
              GestureDetector(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AppointmentScreen()),
                ),
                child: const Text('View All', style: TextStyle(color: DC.green, fontSize: 12)),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (_pendingApts.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: DC.cardDecoration,
            child: const Center(
              child: Column(
                children: [
                  Icon(Icons.pending_actions_outlined, color: DC.textMuted, size: 36),
                  SizedBox(height: 8),
                  Text('No pending requests', style: TextStyle(color: DC.textSub, fontSize: 13)),
                ],
              ),
            ),
          )
        else
          ..._pendingApts.map((p) => _pendingCard(p)),
      ],
    );
  }

  Widget _pendingCard(Map<String, dynamic> p) {
    final name = p['name'] as String;
    final service = p['service'] as String;
    final time = p['time'] as String;
    final date = p['date'] as DateTime?;
    final phone = p['phone'] as String;
    final rawData = p['rawData'] as Map<String, dynamic>;
    final docId = p['id'] as String;

    final dateStr = date != null
        ? '${_weekday(date.weekday)}, ${date.day} ${_month(date.month)} ${date.year}'
        : '—';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: DC.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: DC.warning.withOpacity(0.45), width: 1.2),
        boxShadow: [BoxShadow(color: DC.warning.withOpacity(0.06), blurRadius: 10)],
      ),
      child: Column(
        children: [
          // Card header
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: DC.warning.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text('NEW',
                      style: TextStyle(
                          color: DC.warning, fontSize: 10, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 10),
                CircleAvatar(
                  radius: 20,
                  backgroundColor: DC.warning.withOpacity(0.12),
                  child: Text(
                    name.isNotEmpty ? name[0].toUpperCase() : 'P',
                    style: const TextStyle(color: DC.warning, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          style: const TextStyle(
                              color: DC.text, fontWeight: FontWeight.bold, fontSize: 14)),
                      Text(service,
                          style: const TextStyle(color: DC.textSub, fontSize: 12)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(height: 1, color: DC.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              children: [
                _detailRow(Icons.calendar_today_outlined, 'Date', dateStr),
                _detailRow(Icons.access_time_rounded, 'Time', time),
                if (phone.isNotEmpty) _detailRow(Icons.phone_outlined, 'Phone', phone),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _actionButton(
                        label: 'Accept',
                        icon: Icons.check_circle_rounded,
                        color: DC.green,
                        onTap: () => _updateStatus(docId, 'confirmed', rawData),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _actionButton(
                        label: 'Decline',
                        icon: Icons.cancel_rounded,
                        color: Colors.red,
                        onTap: () => _updateStatus(docId, 'cancelled', rawData),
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

  Widget _detailRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, color: DC.green, size: 15),
          const SizedBox(width: 8),
          Text(label, style: const TextStyle(color: DC.textSub, fontSize: 12)),
          const Spacer(),
          Text(value,
              style: const TextStyle(
                  color: DC.text, fontWeight: FontWeight.w600, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _actionButton({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.4)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 17),
            const SizedBox(width: 6),
            Text(label,
                style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 13)),
          ],
        ),
      ),
    );
  }

  String _weekday(int w) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return days[(w - 1).clamp(0, 6)];
  }

  String _month(int m) {
    const months = [
      '', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return months[m.clamp(1, 12)];
  }
}
