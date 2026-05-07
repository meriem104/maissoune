import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'doctor_colors.dart';
import 'add_patient_screen.dart';
import 'patient_detail_screen.dart';
 
class PatientListScreen extends StatefulWidget {
  const PatientListScreen({super.key});
  @override
  State<PatientListScreen> createState() => _PatientListScreenState();
}
 
class _PatientListScreenState extends State<PatientListScreen> {
  bool _isLoading = true;
  String _search = '';
  List<Map<String, dynamic>> _patients = [];
 
  static const List<Color> _avatarColors = [
    Color(0xFF4ADE80),
    Color(0xFF60A5FA),
    Color(0xFFF472B6),
    Color(0xFFFBBF24),
    Color(0xFFA78BFA),
    Color(0xFF34D399),
    Color(0xFFFB923C),
  ];
 
  List<Map<String, dynamic>> get _filtered => _patients
      .where((p) => (p['name'] as String)
          .toLowerCase()
          .contains(_search.toLowerCase()))
      .toList();
 
  @override
  void initState() {
    super.initState();
    _loadPatients();
  }
 
  Future<void> _loadPatients() async {
    setState(() => _isLoading = true);
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) {
        setState(() => _isLoading = false);
        return;
      }
 
      final Map<String, Map<String, dynamic>> seen = {};
      int colorIndex = 0;
 
      // SOURCE 1: Doctor-registered patients (doctors/{uid}/patients subcollection)
      // This is the PRIMARY source — written by add_patient_screen.dart.
      // The doctor fully owns this path, so no permission issues.
      final doctorPatientsSnap = await FirebaseFirestore.instance
          .collection('doctors')
          .doc(uid)
          .collection('patients')
          .get();
      for (final doc in doctorPatientsSnap.docs) {
        if (seen.containsKey(doc.id)) continue;
        final data = doc.data();
        final name = (data['name'] ?? 'Patient') as String;
        seen[doc.id] = {
          'id': doc.id,
          'name': name,
          'init': _initials(name),
          'color': _avatarColors[colorIndex % _avatarColors.length],
          'phone': data['phone'] ?? '',
          'nextVisit': '',
          'source': 'doctor_registered',
        };
        colorIndex++;
      }
 
      // 3. ALL appointments for this doctor — pick up any patient not yet seen
      final apptSnap = await FirebaseFirestore.instance
          .collection('appointments')
          .where('doctorId', isEqualTo: uid)
          .get();
 
      final Set<String> appointmentPatientIds = {};
      final Map<String, Map<String, dynamic>> appointmentDataByPatient = {};
 
      for (final doc in apptSnap.docs) {
        final data = doc.data();
        final patientId = data['patientId'] as String? ?? '';
        if (patientId.isEmpty) continue;
        appointmentPatientIds.add(patientId);
        if (!appointmentDataByPatient.containsKey(patientId)) {
          appointmentDataByPatient[patientId] = data;
        }
      }
 
      for (final patientId in appointmentPatientIds) {
        if (seen.containsKey(patientId)) continue;
 
        final apptData = appointmentDataByPatient[patientId]!;
        String name = (apptData['patientName'] ?? 'Patient') as String;
        String phone = '';
 
        try {
          final userDoc = await FirebaseFirestore.instance
              .collection('users')
              .doc(patientId)
              .get();
          if (userDoc.exists) {
            final ud = userDoc.data()!;
            final fullName =
                '${ud['firstName'] ?? ''} ${ud['lastName'] ?? ''}'.trim();
            if (fullName.isNotEmpty) name = fullName;
            phone = ud['phone'] ?? '';
          }
        } catch (_) {}
 
        final ts = apptData['date'] as Timestamp?;
        String nextVisit = '';
        if (ts != null) {
          final dt = ts.toDate();
          nextVisit = '${dt.day} ${_monthName(dt.month)} ${dt.year}';
        }
        seen[patientId] = {
          'id': patientId,
          'name': name,
          'init': _initials(name),
          'color': _avatarColors[colorIndex % _avatarColors.length],
          'phone': phone,
          'nextVisit': nextVisit,
          'source': 'appointment',
        };
        colorIndex++;
      }
 
      _patients = seen.values.toList();
      // Sort alphabetically
      _patients.sort((a, b) =>
          (a['name'] as String).compareTo(b['name'] as String));
    } catch (e) {
      debugPrint('Error loading patients: $e');
    }
    if (mounted) setState(() => _isLoading = false);
  }
 
  String _initials(String name) {
    final init = name
        .trim()
        .split(' ')
        .where((s) => s.isNotEmpty)
        .map((s) => s[0])
        .take(2)
        .join()
        .toUpperCase();
    return init.isNotEmpty ? init : '?';
  }
 
  Future<void> _deletePatient(Map<String, dynamic> p) async {
    final name = p['name'] as String? ?? 'this patient';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: DC.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: DC.border),
        ),
        title: Row(
          children: const [
            Icon(Icons.warning_amber_rounded, color: DC.danger, size: 22),
            SizedBox(width: 8),
            Text('Remove Patient', style: TextStyle(color: DC.text)),
          ],
        ),
        content: Text(
          'Remove $name from your patient list? This cannot be undone.',
          style: const TextStyle(color: DC.textSub),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel', style: TextStyle(color: DC.textSub)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: DC.danger, foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
 
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;
      final db = FirebaseFirestore.instance;
      final patientId = p['id'] as String;
 
      // 1. Remove from doctor's patients subcollection
      try {
        await db
            .collection('doctors')
            .doc(uid)
            .collection('patients')
            .doc(patientId)
            .delete();
      } catch (_) {}

      // 2. Remove from doctor's appointments subcollection
      try {
        final appts = await db
            .collection('doctors')
            .doc(uid)
            .collection('appointments')
            .where('patientId', isEqualTo: patientId)
            .get();
        for (final doc in appts.docs) {
          await doc.reference.delete();
        }
      } catch (_) {}

      // 3. Cancel (or delete) from global appointments collection.
      //    Rules allow delete when resource.data.doctorId == request.auth.uid ✅
      try {
        final globalAppts = await db
            .collection('appointments')
            .where('doctorId', isEqualTo: uid)
            .where('patientId', isEqualTo: patientId)
            .get();
        for (final doc in globalAppts.docs) {
          await doc.reference.delete();
        }
      } catch (_) {}

      // 4. Update UI immediately
      if (mounted) {
        setState(() => _patients.removeWhere((x) => x['id'] == patientId));
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('$name removed from your list.',
              style: const TextStyle(color: DC.text)),
          backgroundColor: DC.card,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: DC.danger.withOpacity(0.4)),
          ),
        ));
      }
    } catch (e) {
      debugPrint('Delete error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Error: $e', style: const TextStyle(color: DC.text)),
          backgroundColor: DC.card,
        ));
      }
    }
  }
 
  String _monthName(int m) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return months[m - 1];
  }
 
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DC.bg,
      appBar: AppBar(
        backgroundColor: DC.surface,
        elevation: 0,
        title: const Text('Mes Patients',
            style: TextStyle(color: DC.text, fontWeight: FontWeight.bold)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: DC.border),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: DC.green),
            onPressed: _loadPatients,
            tooltip: 'Refresh',
          ),
          IconButton(
            icon: const Icon(Icons.person_add_rounded, color: DC.green),
            onPressed: () async {
              final result = await Navigator.push(context,
                  MaterialPageRoute(
                      builder: (_) => const AddPatientScreen()));
              if (result == true) _loadPatients();
            },
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: DC.green))
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    onChanged: (v) => setState(() => _search = v),
                    style: const TextStyle(color: DC.text),
                    decoration: InputDecoration(
                      hintText: 'Rechercher un patient...',
                      hintStyle: const TextStyle(color: DC.textMuted),
                      prefixIcon: const Icon(Icons.search,
                          color: DC.green, size: 20),
                      filled: true,
                      fillColor: DC.card,
                      contentPadding:
                          const EdgeInsets.symmetric(vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: DC.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: DC.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            const BorderSide(color: DC.green, width: 1.5),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      Text(
                        '${_filtered.length} patient(s)',
                        style:
                            const TextStyle(color: DC.textSub, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: _patients.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: const [
                              Icon(Icons.people_outline_rounded,
                                  color: DC.textMuted, size: 56),
                              SizedBox(height: 12),
                              Text('Aucun patient',
                                  style: TextStyle(
                                      color: DC.text,
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold)),
                              SizedBox(height: 6),
                              Text(
                                'Inscrivez un patient ou acceptez\nune demande de rendez-vous.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: DC.textSub, fontSize: 13),
                              ),
                            ],
                          ),
                        )
                      : _filtered.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: const [
                                  Icon(Icons.search_off_rounded,
                                      color: DC.textMuted, size: 48),
                                  SizedBox(height: 12),
                                  Text('Aucun patient trouvé',
                                      style:
                                          TextStyle(color: DC.textSub)),
                                ],
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16),
                              physics: const BouncingScrollPhysics(),
                              itemCount: _filtered.length,
                              itemBuilder: (context, i) =>
                                  _buildCard(context, _filtered[i]),
                            ),
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: DC.green,
        foregroundColor: Colors.black,
        onPressed: () async {
          final result = await Navigator.push(context,
              MaterialPageRoute(
                  builder: (_) => const AddPatientScreen()));
          if (result == true) _loadPatients();
        },
        child: const Icon(Icons.person_add_rounded),
      ),
    );
  }
 
  Widget _buildCard(BuildContext context, Map<String, dynamic> p) {
    final color = p['color'] as Color;
    return Dismissible(
      key: Key('patient_${p['id']}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        // Show confirm dialog before actually dismissing
        final ok = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            backgroundColor: DC.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: DC.border),
            ),
            title: Row(
              children: const [
                Icon(Icons.warning_amber_rounded, color: DC.danger, size: 22),
                SizedBox(width: 8),
                Text('Remove Patient', style: TextStyle(color: DC.text)),
              ],
            ),
            content: Text(
              'Remove ${p['name']} from your patient list? This cannot be undone.',
              style: const TextStyle(color: DC.textSub),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel', style: TextStyle(color: DC.textSub)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: DC.danger, foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10))),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Remove'),
              ),
            ],
          ),
        );
        return ok ?? false;
      },
      onDismissed: (_) => _deletePatient(p),
      background: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: DC.danger.withOpacity(0.15),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: DC.danger.withOpacity(0.4)),
        ),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.delete_outline_rounded, color: DC.danger, size: 24),
            SizedBox(height: 4),
            Text('Remove', style: TextStyle(color: DC.danger, fontSize: 11,
                fontWeight: FontWeight.bold)),
          ],
        ),
      ),
      child: Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: DC.cardDecoration,
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: Hero(
          tag: 'patient_${p['id']}',
          child: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('appointments')
                .where('patientId', isEqualTo: p['id'] as String)
                .where('doctorId',
                    isEqualTo: FirebaseAuth.instance.currentUser?.uid ?? '')
                .where('status', isEqualTo: 'pending')
                .snapshots(),
            builder: (context, snapshot) {
              final pendingCount = snapshot.data?.docs.length ?? 0;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: color.withOpacity(0.15),
                    child: Text(p['init'] as String,
                        style: TextStyle(
                            color: color, fontWeight: FontWeight.bold)),
                  ),
                  if (pendingCount > 0)
                    Positioned(
                      top: -4,
                      right: -4,
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: const BoxDecoration(
                          color: Color(0xFFF59E0B),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Text(
                            '$pendingCount',
                            style: const TextStyle(
                                color: Colors.black,
                                fontSize: 10,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        title: Text(p['name'] as String,
            style: const TextStyle(
                color: DC.text, fontWeight: FontWeight.bold)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 3),
            if ((p['phone'] as String).isNotEmpty)
              Text(p['phone'] as String,
                  style:
                      const TextStyle(color: DC.textSub, fontSize: 11)),
            if ((p['nextVisit'] as String).isNotEmpty) ...[
              const SizedBox(height: 2),
              Row(
                children: [
                  const Icon(Icons.calendar_today_outlined,
                      color: DC.green, size: 11),
                  const SizedBox(width: 4),
                  Text('Prochain: ${p['nextVisit']}',
                      style: const TextStyle(
                          color: DC.green, fontSize: 11)),
                ],
              ),
            ],
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded,
                  color: DC.danger, size: 18),
              onPressed: () => _deletePatient(p),
              tooltip: 'Remove patient',
            ),
            const Icon(Icons.chevron_right_rounded,
                color: DC.textMuted, size: 18),
          ],
        ),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PatientDetailScreen(
              patientId: p['id'] as String,
              name: p['name'] as String,
              initials: p['init'] as String,
              avatarColor: color,
            ),
          ),
        ),
      ),
    ),   // closes Dismissible child Container
    );   // closes Dismissible
  }
}