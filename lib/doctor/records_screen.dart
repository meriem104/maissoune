// lib/doctor/records_screen.dart
// Medical Records — Create, Edit, Delete records + Add Diagnoses + X-Ray images
// Firebase collection: patientRecords  ← matches your Firestore rules exactly
// X-Rays stored in: top-level 'xray' collection (matches your existing Firebase structure)
 
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:image_picker/image_picker.dart';
import 'doctor_colors.dart';
 
// Helper: renders base64 data: URI or regular https:// URL
Widget _xrayImg(String data, {BoxFit fit = BoxFit.cover, double? height}) {
  if (data.isEmpty) {
    return Icon(Icons.image_outlined, color: DC.textMuted, size: 28);
  }
  if (data.startsWith('data:')) {
    final comma = data.indexOf(',');
    final b64 = comma >= 0 ? data.substring(comma + 1) : data;
    try {
      final bytes = base64Decode(b64);
      return Image.memory(bytes,
          width: double.infinity, height: height, fit: fit,
          errorBuilder: (_, __, ___) =>
              Icon(Icons.broken_image_outlined, color: DC.textMuted, size: 28));
    } catch (_) {
      return Icon(Icons.broken_image_outlined, color: DC.textMuted, size: 28);
    }
  }
  return Image.network(data,
      width: double.infinity, height: height, fit: fit,
      errorBuilder: (_, __, ___) =>
          Icon(Icons.broken_image_outlined, color: DC.textMuted, size: 28));
}

class RecordsScreen extends StatefulWidget {
  const RecordsScreen({super.key});
  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}
 
class _RecordsScreenState extends State<RecordsScreen> {
  String _search = '';
  final String _uid = FirebaseAuth.instance.currentUser!.uid;
 
  // ── Stream: all records this doctor created ──────────────────────────────
  // ✅ FIX: Use only .where() — no .orderBy() — to avoid requiring a Firestore
  // composite index. Sorting is done client-side below. This makes the stream
  // work immediately without needing to create an index in the Firebase console.
  Stream<QuerySnapshot> get _stream => FirebaseFirestore.instance
      .collection('patientRecords')
      .where('doctorId', isEqualTo: _uid)
      .snapshots();
 
  String _fmt(Timestamp? ts) {
    if (ts == null) return '';
    final dt = ts.toDate();
    const m = ['', 'Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    return '${dt.day} ${m[dt.month]} ${dt.year}';
  }
 
  // ── Load doctor's patients for the picker ────────────────────────────────
  Future<List<Map<String, String>>> _fetchMyPatients() async {
    final db = FirebaseFirestore.instance;
    final Map<String, Map<String, String>> seen = {};
 
    // SOURCE 1: doctors/{uid}/patients subcollection (manually registered)
    try {
      final snap = await db
          .collection('doctors')
          .doc(_uid)
          .collection('patients')
          .get();
      for (final d in snap.docs) {
        final name = (d.data()['name'] ?? '').toString().trim();
        seen[d.id] = {'id': d.id, 'name': name.isNotEmpty ? name : 'Patient'};
      }
    } catch (_) {}
 
    // SOURCE 2: appointments — pick up patients who booked online
    try {
      final apptSnap = await db
          .collection('appointments')
          .where('doctorId', isEqualTo: _uid)
          .get();
      for (final doc in apptSnap.docs) {
        final data = doc.data();
        final patientId   = data['patientId']   as String? ?? '';
        final patientName = data['patientName'] as String? ?? '';
        if (patientId.isEmpty || seen.containsKey(patientId)) continue;
        seen[patientId] = {
          'id'  : patientId,
          'name': patientName.isNotEmpty ? patientName : 'Patient',
        };
      }
    } catch (_) {}
 
    final list = seen.values.toList();
    list.sort((a, b) => a['name']!.compareTo(b['name']!));
    return list;
  }
 
  // ══════════════════════════════════════════════════════════════════════════
  //  CREATE RECORD
  // ══════════════════════════════════════════════════════════════════════════
  void _createRecord() async {
    final patients = await _fetchMyPatients();
    if (!mounted) return;
 
    final diagnosisCtrl  = TextEditingController();
    final treatmentCtrl  = TextEditingController();
    final notesCtrl      = TextEditingController();
    final allergiesCtrl  = TextEditingController();
    final bloodTypeCtrl  = TextEditingController();
    String? selectedId;
    String? selectedName;
 
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: DC.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, ss) => Padding(
          padding: EdgeInsets.only(
            left: 20, right: 20, top: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Icon(Icons.folder_open_rounded, color: DC.info, size: 22),
                  const SizedBox(width: 10),
                  const Text('Create Medical Record',
                      style: TextStyle(color: DC.text, fontSize: 18, fontWeight: FontWeight.bold)),
                ]),
                const SizedBox(height: 4),
                const Text("Fill in the patient's medical information",
                    style: TextStyle(color: DC.textSub, fontSize: 12)),
                const SizedBox(height: 20),
 
                // Patient picker
                if (patients.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: DC.warning.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: DC.warning.withOpacity(0.3)),
                    ),
                    child: const Row(children: [
                      Icon(Icons.warning_amber_rounded, color: DC.warning, size: 18),
                      SizedBox(width: 8),
                      Expanded(child: Text(
                        'No patients registered yet. Add patients first.',
                        style: TextStyle(color: DC.warning, fontSize: 13),
                      )),
                    ]),
                  )
                else
                  DropdownButtonFormField<String>(
                    value: selectedId,
                    dropdownColor: DC.surface,
                    style: const TextStyle(color: DC.text),
                    decoration: _inputDeco('Select Patient', Icons.person_outline),
                    items: patients.map((p) => DropdownMenuItem(
                      value: p['id'],
                      child: Text(p['name']!, style: const TextStyle(color: DC.text)),
                    )).toList(),
                    onChanged: (val) {
                      ss(() {
                        selectedId = val;
                        selectedName = patients.firstWhere((p) => p['id'] == val)['name'];
                      });
                    },
                  ),
 
                const SizedBox(height: 14),
                _sectionLabel('Primary Diagnosis'),
                _field(diagnosisCtrl, 'Diagnosis / Chief Complaint', Icons.medical_services_outlined),
                const SizedBox(height: 12),
                _field(treatmentCtrl, 'Treatment Plan', Icons.medication_outlined),
                const SizedBox(height: 14),
                _sectionLabel('Additional Info'),
                _field(bloodTypeCtrl, 'Blood Type (e.g. A+)', Icons.bloodtype_outlined),
                const SizedBox(height: 12),
                _field(allergiesCtrl, 'Known Allergies', Icons.warning_amber_rounded),
                const SizedBox(height: 12),
                _field(notesCtrl, 'Clinical Notes', Icons.note_outlined, maxLines: 3),
                const SizedBox(height: 20),
 
                SizedBox(
                  width: double.infinity, height: 50,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: DC.green, foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.save_rounded, size: 18),
                    label: const Text('Save Record', style: TextStyle(fontWeight: FontWeight.bold)),
                    onPressed: () async {
                      if (selectedId == null || diagnosisCtrl.text.trim().isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text('Select a patient and enter a diagnosis'),
                          backgroundColor: Colors.orange,
                        ));
                        return;
                      }
                      // FIX 1: saving to 'patientRecords' to match rules
                      await FirebaseFirestore.instance.collection('patientRecords').add({
                        'doctorId'   : _uid,
                        'patientId'  : selectedId,
                        'patientName': selectedName ?? '',
                        'diagnosis'  : diagnosisCtrl.text.trim(),
                        'treatment'  : treatmentCtrl.text.trim(),
                        'bloodType'  : bloodTypeCtrl.text.trim(),
                        'allergies'  : allergiesCtrl.text.trim(),
                        'notes'      : notesCtrl.text.trim(),
                        'diagnoses'  : [],
                        'xrays'      : [],   // X-Ray references stored here too
                        'createdAt'  : Timestamp.now(),
                        'updatedAt'  : Timestamp.now(),
                      });
                      if (mounted) Navigator.pop(context);
                    },
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
 
  // ══════════════════════════════════════════════════════════════════════════
  //  EDIT RECORD
  // ══════════════════════════════════════════════════════════════════════════
  void _editRecord(String docId, Map<String, dynamic> data) {
    final diagnosisCtrl = TextEditingController(text: data['diagnosis'] ?? '');
    final treatmentCtrl = TextEditingController(text: data['treatment'] ?? '');
    final notesCtrl     = TextEditingController(text: data['notes']     ?? '');
    final allergiesCtrl = TextEditingController(text: data['allergies'] ?? '');
    final bloodTypeCtrl = TextEditingController(text: data['bloodType'] ?? '');
 
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: DC.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: EdgeInsets.only(
          left: 20, right: 20, top: 20,
          bottom: MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.edit_note_rounded, color: DC.green, size: 22),
                const SizedBox(width: 10),
                Expanded(child: Text(
                  'Edit Record — ${data['patientName'] ?? ''}',
                  style: const TextStyle(color: DC.text, fontSize: 17, fontWeight: FontWeight.bold),
                )),
              ]),
              const SizedBox(height: 4),
              Text(_fmt(data['createdAt'] as Timestamp?),
                  style: const TextStyle(color: DC.textMuted, fontSize: 11)),
              const SizedBox(height: 20),
              _sectionLabel('Primary Diagnosis'),
              _field(diagnosisCtrl, 'Diagnosis / Chief Complaint', Icons.medical_services_outlined),
              const SizedBox(height: 12),
              _field(treatmentCtrl, 'Treatment Plan', Icons.medication_outlined),
              const SizedBox(height: 14),
              _sectionLabel('Additional Info'),
              _field(bloodTypeCtrl, 'Blood Type', Icons.bloodtype_outlined),
              const SizedBox(height: 12),
              _field(allergiesCtrl, 'Known Allergies', Icons.warning_amber_rounded),
              const SizedBox(height: 12),
              _field(notesCtrl, 'Clinical Notes', Icons.note_outlined, maxLines: 3),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity, height: 50,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: DC.green, foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.save_rounded, size: 18),
                  label: const Text('Save Changes', style: TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: () async {
                    await FirebaseFirestore.instance
                        .collection('patientRecords')
                        .doc(docId)
                        .update({
                      'diagnosis' : diagnosisCtrl.text.trim(),
                      'treatment' : treatmentCtrl.text.trim(),
                      'notes'     : notesCtrl.text.trim(),
                      'allergies' : allergiesCtrl.text.trim(),
                      'bloodType' : bloodTypeCtrl.text.trim(),
                      'updatedAt' : Timestamp.now(),
                    });
                    if (mounted) Navigator.pop(context);
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
 
  // ══════════════════════════════════════════════════════════════════════════
  //  ADD DIAGNOSIS ENTRY
  // ══════════════════════════════════════════════════════════════════════════
  void _addDiagnosis(String docId, String patientName) {
    final titleCtrl    = TextEditingController();
    final findingsCtrl = TextEditingController();
    final prescCtrl    = TextEditingController();
    final followupCtrl = TextEditingController();
 
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: DC.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: EdgeInsets.only(
          left: 20, right: 20, top: 20,
          bottom: MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: DC.info.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.add_circle_outline_rounded, color: DC.info, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Add Diagnosis Entry',
                        style: TextStyle(color: DC.text, fontSize: 17, fontWeight: FontWeight.bold)),
                    Text(patientName, style: const TextStyle(color: DC.textSub, fontSize: 12)),
                  ],
                )),
              ]),
              const SizedBox(height: 20),
              _field(titleCtrl, 'Diagnosis Title *', Icons.medical_services_outlined),
              const SizedBox(height: 12),
              _field(findingsCtrl, 'Clinical Findings', Icons.search_rounded, maxLines: 2),
              const SizedBox(height: 12),
              _field(prescCtrl, 'Prescription / Medication', Icons.medication_outlined),
              const SizedBox(height: 12),
              _field(followupCtrl, 'Follow-up Instructions', Icons.calendar_today_outlined),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity, height: 50,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: DC.info, foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add Diagnosis', style: TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: () async {
                    if (titleCtrl.text.trim().isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('Diagnosis title is required'),
                        backgroundColor: Colors.orange,
                      ));
                      return;
                    }
                    final entry = {
                      'title'       : titleCtrl.text.trim(),
                      'findings'    : findingsCtrl.text.trim(),
                      'prescription': prescCtrl.text.trim(),
                      'followup'    : followupCtrl.text.trim(),
                      'date'        : Timestamp.now(),
                    };
                    await FirebaseFirestore.instance
                        .collection('patientRecords')
                        .doc(docId)
                        .update({
                      'diagnoses' : FieldValue.arrayUnion([entry]),
                      'updatedAt' : Timestamp.now(),
                    });
                    if (mounted) Navigator.pop(context);
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
 
  // ══════════════════════════════════════════════════════════════════════════
  //  ADD X-RAY IMAGE
  //  Reads image → sends to Cloudinary → saves fileUrl to:
  //    1. patientRecords doc (xrays array)
  //    2. top-level 'xray' collection (matches your existing Firebase structure)
  // ══════════════════════════════════════════════════════════════════════════
  void _addXray(String docId, String patientId, String patientName) async {
    // Let doctor choose: camera or gallery
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: DC.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Add X-Ray Image',
                style: TextStyle(color: DC.text, fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text('For patient: $patientName',
                style: const TextStyle(color: DC.textSub, fontSize: 12)),
            const SizedBox(height: 20),
            _sourceBtn(Icons.photo_camera_rounded, 'Take Photo', 'Use the camera', () {
              Navigator.pop(context, ImageSource.camera);
            }),
            const SizedBox(height: 12),
            _sourceBtn(Icons.photo_library_rounded, 'Choose from Gallery', 'Pick an existing image', () {
              Navigator.pop(context, ImageSource.gallery);
            }),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
 
    if (source == null || !mounted) return;
 
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: source, imageQuality: 85);
    if (picked == null || !mounted) return;
 
    // Show uploading indicator
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        backgroundColor: Color(0xFF1E2430),
        content: Row(children: [
          CircularProgressIndicator(color: Color(0xFF4ADE80)),
          SizedBox(width: 16),
          Text('Uploading X-Ray...', style: TextStyle(color: Colors.white)),
        ]),
      ),
    );
 
    try {
      // Encode image as base64 data URI and store directly in Firestore.
      // Replaces the previous Cloudinary upload which failed because
      // the ml_default preset requires signed uploads (the app uses unsigned).
      final bytes = await picked.readAsBytes();
      final fileUrl = 'data:image/jpeg;base64,${base64Encode(bytes)}';
 
      final now = Timestamp.now();
 
      // 1. Save to top-level 'xray' collection (matches your existing structure)
      await FirebaseFirestore.instance.collection('xray').add({
        'fileUrl'    : fileUrl,
        'patientId'  : patientId,
        'patientName': patientName,
        'doctorId'   : _uid,
        'recordId'   : docId,
        'createdAt'  : now,
      });
 
      // 2. Also add fileUrl to the patientRecords doc xrays array
      await FirebaseFirestore.instance
          .collection('patientRecords')
          .doc(docId)
          .update({
        'xrays'    : FieldValue.arrayUnion([{
          'fileUrl'   : fileUrl,
          'patientId' : patientId,
          'uploadedAt': now,
          'uploadedBy': _uid,
        }]),
        'updatedAt': now,
      });
 
      if (mounted) {
        Navigator.pop(context); // close loading
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('X-Ray uploaded successfully'),
          backgroundColor: Color(0xFF4ADE80),
        ));
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context); // close loading
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Upload failed: $e'),
          backgroundColor: Colors.red,
        ));
      }
    }
  }
 
  Widget _sourceBtn(IconData icon, String title, String sub, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: DC.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: DC.border),
        ),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: DC.green.withOpacity(0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: DC.green, size: 22),
          ),
          const SizedBox(width: 14),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(color: DC.text, fontWeight: FontWeight.bold, fontSize: 14)),
            Text(sub, style: const TextStyle(color: DC.textSub, fontSize: 12)),
          ]),
          const Spacer(),
          const Icon(Icons.chevron_right_rounded, color: DC.textMuted, size: 18),
        ]),
      ),
    );
  }
 
  // ══════════════════════════════════════════════════════════════════════════
  //  DELETE RECORD
  // ══════════════════════════════════════════════════════════════════════════
  Future<void> _deleteRecord(String docId, String patientName) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: DC.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: DC.border),
        ),
        title: const Row(children: [
          Icon(Icons.warning_amber_rounded, color: DC.danger, size: 22),
          SizedBox(width: 8),
          Text('Delete Record', style: TextStyle(color: DC.text)),
        ]),
        content: Text(
          'Delete the medical record for $patientName?\nThis action cannot be undone.',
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
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await FirebaseFirestore.instance.collection('patientRecords').doc(docId).delete();
    }
  }
 
  // ══════════════════════════════════════════════════════════════════════════
  //  VIEW FULL RECORD
  // ══════════════════════════════════════════════════════════════════════════
  void _viewRecord(String docId, Map<String, dynamic> data) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _RecordDetailPage(
          docId: docId,
          data: data,
          uid: _uid,
          onAddXray: (patientId, patientName) =>
              _addXray(docId, patientId, patientName),
        ),
      ),
    );
  }
 
  // ══════════════════════════════════════════════════════════════════════════
  //  BUILD
  // ══════════════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DC.bg,
      appBar: AppBar(
        backgroundColor: DC.surface,
        elevation: 0,
        title: const Text('Medical Records',
            style: TextStyle(color: DC.text, fontWeight: FontWeight.bold)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: DC.border),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: DC.green,
        foregroundColor: Colors.black,
        onPressed: _createRecord,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New Record', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: Column(
        children: [
          // Search bar
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              onChanged: (v) => setState(() => _search = v),
              style: const TextStyle(color: DC.text),
              decoration: InputDecoration(
                hintText: 'Search by patient name...',
                hintStyle: const TextStyle(color: DC.textMuted),
                prefixIcon: const Icon(Icons.search, color: DC.green, size: 20),
                suffixIcon: _search.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close, color: DC.textMuted, size: 18),
                        onPressed: () => setState(() => _search = ''),
                      )
                    : null,
                filled: true, fillColor: DC.card,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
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
                  borderSide: const BorderSide(color: DC.green, width: 1.5),
                ),
              ),
            ),
          ),
 
          // List
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _stream,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator(color: DC.green));
                }
                if (snapshot.hasError) {
                  final err = snapshot.error.toString();
                  // ✅ FIX: Detect missing Firestore index and give actionable message
                  final isIndexError = err.contains('indexes') ||
                      err.contains('index') ||
                      err.contains('FAILED_PRECONDITION');
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(
                          isIndexError ? Icons.build_circle_outlined : Icons.error_outline,
                          color: isIndexError ? DC.warning : DC.danger,
                          size: 48,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          isIndexError
                            ? 'Firestore index required.\n\nGo to Firebase Console → Firestore → Indexes → Add composite index:\n• Collection: patientRecords\n• doctorId (Ascending)\n• createdAt (Descending)'
                            : 'Error: $err',
                          style: const TextStyle(color: DC.textSub),
                          textAlign: TextAlign.center,
                        ),
                      ]),
                    ),
                  );
                }
 
                // FIX 2: sort client-side by createdAt descending
                var docs = snapshot.data?.docs ?? [];
                docs = List.from(docs)..sort((a, b) {
                  final aTs = (a.data() as Map)['createdAt'] as Timestamp?;
                  final bTs = (b.data() as Map)['createdAt'] as Timestamp?;
                  if (aTs == null && bTs == null) return 0;
                  if (aTs == null) return 1;
                  if (bTs == null) return -1;
                  return bTs.compareTo(aTs);
                });
 
                if (_search.isNotEmpty) {
                  docs = docs.where((d) {
                    final data = d.data() as Map<String, dynamic>;
                    return (data['patientName'] ?? '').toString()
                        .toLowerCase().contains(_search.toLowerCase());
                  }).toList();
                }
 
                if (docs.isEmpty) {
                  return Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.folder_open_outlined,
                          color: DC.textMuted, size: 56),
                      const SizedBox(height: 12),
                      Text(
                        _search.isNotEmpty ? 'No records found' : 'No medical records yet',
                        style: const TextStyle(
                            color: DC.text, fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      const Text('Tap + New Record to create one.',
                          style: TextStyle(color: DC.textSub, fontSize: 13)),
                    ]),
                  );
                }
 
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                  itemCount: docs.length,
                  itemBuilder: (_, i) => _buildRecordCard(docs[i]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
 
  // ── Record card ────────────────────────────────────────────────────────────
  Widget _buildRecordCard(DocumentSnapshot doc) {
    final data        = doc.data() as Map<String, dynamic>;
    final diagnoses   = (data['diagnoses'] as List?)?.cast<Map>() ?? [];
    final xrays       = (data['xrays'] as List?)?.cast<Map>() ?? [];
    final dateStr     = _fmt(data['createdAt'] as Timestamp?);
    final updStr      = _fmt(data['updatedAt'] as Timestamp?);
    final patientId   = data['patientId'] ?? '';
    final patientName = data['patientName'] ?? '—';
    final diagnosis   = data['diagnosis']   ?? '—';
    final treatment   = data['treatment']   ?? '';
    final allergies   = data['allergies']   ?? '';
    final bloodType   = data['bloodType']   ?? '';
    final notes       = data['notes']       ?? '';
 
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: DC.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: DC.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // ── Card header ──────────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: DC.info.withOpacity(0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.folder_rounded, color: DC.info, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(patientName,
                  style: const TextStyle(color: DC.text, fontWeight: FontWeight.bold, fontSize: 15)),
              const SizedBox(height: 2),
              Text(diagnosis,
                  style: const TextStyle(color: DC.textSub, fontSize: 12),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            ])),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(dateStr, style: const TextStyle(color: DC.textMuted, fontSize: 10)),
              const SizedBox(height: 4),
              Row(mainAxisSize: MainAxisSize.min, children: [
                if (diagnoses.isNotEmpty) _badgePill('${diagnoses.length} diag.', DC.info),
                if (xrays.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  _badgePill('${xrays.length} X-Ray', DC.warning),
                ],
              ]),
            ]),
          ]),
        ),
 
        // ── Quick info chips ─────────────────────────────────────────────────
        if (bloodType.isNotEmpty || allergies.isNotEmpty || treatment.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: Wrap(spacing: 8, runSpacing: 6, children: [
              if (bloodType.isNotEmpty) _chip(Icons.bloodtype_outlined, bloodType, DC.danger),
              if (allergies.isNotEmpty) _chip(Icons.warning_amber_rounded, allergies, DC.warning),
              if (treatment.isNotEmpty) _chip(Icons.medication_outlined, treatment, DC.green),
            ]),
          ),
 
        // ── Notes preview ────────────────────────────────────────────────────
        if (notes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: DC.bg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: DC.border),
              ),
              child: Text(notes,
                  style: const TextStyle(color: DC.textSub, fontSize: 12),
                  maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          ),
 
        // ── X-Ray thumbnail preview ──────────────────────────────────────────
        if (xrays.isNotEmpty) ...[
          Container(height: 1, color: DC.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.image_rounded, color: DC.warning, size: 14),
                const SizedBox(width: 6),
                const Text('X-Ray Images',
                    style: TextStyle(color: DC.textSub, fontSize: 11, fontWeight: FontWeight.w600)),
              ]),
              const SizedBox(height: 8),
              SizedBox(
                height: 72,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: xrays.length,
                  itemBuilder: (_, i) {
                    final url = xrays[i]['fileUrl']?.toString() ?? '';
                    return GestureDetector(
                      onTap: () => _viewRecord(doc.id, data),
                      child: Container(
                        width: 72, height: 72,
                        margin: const EdgeInsets.only(right: 8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: DC.warning.withOpacity(0.4)),
                          color: DC.bg,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(7),
                          child: _xrayImg(url, fit: BoxFit.cover),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ]),
          ),
        ],
 
        // ── Latest diagnosis preview ─────────────────────────────────────────
        if (diagnoses.isNotEmpty) ...[
          Container(height: 1, color: DC.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: Row(children: [
              const Icon(Icons.history_edu_rounded, color: DC.info, size: 14),
              const SizedBox(width: 6),
              const Text('Latest Diagnosis Entry',
                  style: TextStyle(color: DC.textSub, fontSize: 11, fontWeight: FontWeight.w600)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: DC.info.withOpacity(0.05),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: DC.info.withOpacity(0.2)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(diagnoses.last['title']?.toString() ?? '—',
                    style: const TextStyle(color: DC.text, fontSize: 13, fontWeight: FontWeight.w600)),
                if ((diagnoses.last['prescription'] ?? '').isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text('Rx: ${diagnoses.last['prescription']}',
                      style: const TextStyle(color: DC.textSub, fontSize: 11)),
                ],
              ]),
            ),
          ),
        ],
 
        // ── Action row ───────────────────────────────────────────────────────
        Container(height: 1, color: DC.border),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            _cardBtn(Icons.visibility_outlined, 'View', DC.info,
                () => _viewRecord(doc.id, data)),
            const SizedBox(width: 6),
            _cardBtn(Icons.add_circle_outline, 'Diagnosis', DC.green,
                () => _addDiagnosis(doc.id, patientName)),
            const SizedBox(width: 6),
            _cardBtn(Icons.image_outlined, 'X-Ray', DC.warning,
                () => _addXray(doc.id, patientId, patientName)),
            const SizedBox(width: 6),
            _cardBtn(Icons.edit_outlined, 'Edit', DC.textSub,
                () => _editRecord(doc.id, data)),
            const Spacer(),
            GestureDetector(
              onTap: () => _deleteRecord(doc.id, patientName),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: DC.danger.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: DC.danger.withOpacity(0.3)),
                ),
                child: const Icon(Icons.delete_outline_rounded, color: DC.danger, size: 16),
              ),
            ),
          ]),
        ),
 
        if (updStr.isNotEmpty && updStr != dateStr)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: Text('Last updated: $updStr',
                style: const TextStyle(color: DC.textMuted, fontSize: 10)),
          ),
      ]),
    );
  }
 
  Widget _badgePill(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: color.withOpacity(0.1),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: color.withOpacity(0.3)),
    ),
    child: Text(label, style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.bold)),
  );
 
  Widget _chip(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: color, size: 12),
        const SizedBox(width: 4),
        Text(label,
            style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w500),
            maxLines: 1, overflow: TextOverflow.ellipsis),
      ]),
    );
  }
 
  Widget _cardBtn(IconData icon, String label, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withOpacity(0.25)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: color, size: 13),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
 
  InputDecoration _inputDeco(String label, IconData icon) => InputDecoration(
    labelText: label,
    labelStyle: const TextStyle(color: DC.textMuted),
    prefixIcon: Icon(icon, color: DC.green, size: 18),
    filled: true, fillColor: DC.card,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: DC.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: DC.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: DC.green, width: 1.5),
    ),
  );
 
  Widget _sectionLabel(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(text,
        style: const TextStyle(color: DC.textSub, fontSize: 12, fontWeight: FontWeight.w600,
            letterSpacing: 0.5)),
  );
 
  Widget _field(TextEditingController c, String label, IconData icon, {int maxLines = 1}) =>
      TextField(
        controller: c,
        maxLines: maxLines,
        style: const TextStyle(color: DC.text),
        decoration: _inputDeco(label, icon),
      );
}
 
// ══════════════════════════════════════════════════════════════════════════════
//  RECORD DETAIL PAGE — full record + all diagnoses + all X-Ray images
// ══════════════════════════════════════════════════════════════════════════════
class _RecordDetailPage extends StatelessWidget {
  final String docId;
  final Map<String, dynamic> data;
  final String uid;
  final void Function(String patientId, String patientName) onAddXray;
 
  const _RecordDetailPage({
    required this.docId,
    required this.data,
    required this.uid,
    required this.onAddXray,
  });
 
  String _fmt(Timestamp? ts) {
    if (ts == null) return '—';
    final dt = ts.toDate();
    const m = ['','Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    return '${dt.day} ${m[dt.month]} ${dt.year}  ${dt.hour.toString().padLeft(2,'0')}:${dt.minute.toString().padLeft(2,'0')}';
  }
 
  @override
  Widget build(BuildContext context) {
    final diagnoses = (data['diagnoses'] as List?)?.cast<Map>().toList() ?? [];
    final xrays     = (data['xrays']     as List?)?.cast<Map>().toList() ?? [];
    final patientId   = data['patientId']   as String? ?? '';
    final patientName = data['patientName'] as String? ?? '—';
 
    return Scaffold(
      backgroundColor: DC.bg,
      appBar: AppBar(
        backgroundColor: DC.surface,
        elevation: 0,
        iconTheme: const IconThemeData(color: DC.text),
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(patientName,
              style: const TextStyle(color: DC.text, fontWeight: FontWeight.bold, fontSize: 16)),
          const Text('Medical Record', style: TextStyle(color: DC.textSub, fontSize: 11)),
        ]),
        actions: [
          // Quick X-Ray button in app bar
          TextButton.icon(
            onPressed: () => onAddXray(patientId, patientName),
            icon: const Icon(Icons.add_a_photo_outlined, size: 16, color: DC.warning),
            label: const Text('X-Ray', style: TextStyle(color: DC.warning, fontSize: 12)),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: DC.border),
        ),
      ),
      body: StreamBuilder<DocumentSnapshot>(
        // Live updates so X-Rays appear instantly after upload
        stream: FirebaseFirestore.instance
            .collection('patientRecords')
            .doc(docId)
            .snapshots(),
        builder: (context, snap) {
          final liveData = snap.hasData && snap.data!.exists
              ? snap.data!.data() as Map<String, dynamic>
              : data;
          final liveDiagnoses = (liveData['diagnoses'] as List?)?.cast<Map>().toList() ?? [];
          final liveXrays     = (liveData['xrays']     as List?)?.cast<Map>().toList() ?? [];
 
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // ── Primary record info ────────────────────────────────────────
              _section('Primary Information', [
                _row(Icons.medical_services_outlined, 'Diagnosis', liveData['diagnosis'] ?? '—'),
                _row(Icons.medication_outlined, 'Treatment', liveData['treatment'] ?? '—'),
                _row(Icons.bloodtype_outlined, 'Blood Type', liveData['bloodType'] ?? '—'),
                _row(Icons.warning_amber_rounded, 'Allergies', liveData['allergies'] ?? '—'),
                _row(Icons.calendar_today_outlined, 'Created', _fmt(liveData['createdAt'] as Timestamp?)),
              ]),
 
              if ((liveData['notes'] ?? '').isNotEmpty) ...[
                const SizedBox(height: 16),
                const Text('Clinical Notes',
                    style: TextStyle(color: DC.textSub, fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: DC.card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: DC.border),
                  ),
                  child: Text(liveData['notes'] as String,
                      style: const TextStyle(color: DC.text, fontSize: 14, height: 1.5)),
                ),
              ],
 
              // ── X-Ray Images section ───────────────────────────────────────
              const SizedBox(height: 20),
              Row(children: [
                const Icon(Icons.image_rounded, color: DC.warning, size: 18),
                const SizedBox(width: 8),
                const Text('X-Ray Images',
                    style: TextStyle(color: DC.text, fontWeight: FontWeight.bold, fontSize: 15)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: DC.warning.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: DC.warning.withOpacity(0.3)),
                  ),
                  child: Text('${liveXrays.length} images',
                      style: const TextStyle(color: DC.warning, fontSize: 11, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => onAddXray(patientId, patientName),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: DC.warning.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: DC.warning.withOpacity(0.3)),
                    ),
                    child: const Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.add_a_photo_outlined, color: DC.warning, size: 14),
                      SizedBox(width: 4),
                      Text('Add', style: TextStyle(color: DC.warning, fontSize: 12, fontWeight: FontWeight.bold)),
                    ]),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
 
              if (liveXrays.isEmpty)
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: DC.card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: DC.border),
                  ),
                  child: const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.image_outlined, color: DC.textMuted, size: 36),
                    SizedBox(height: 8),
                    Text('No X-Ray images yet',
                        style: TextStyle(color: DC.textSub, fontSize: 13)),
                    SizedBox(height: 4),
                    Text('Tap "Add" above to upload an X-Ray',
                        style: TextStyle(color: DC.textMuted, fontSize: 11)),
                  ])),
                )
              else
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: liveXrays.length,
                  itemBuilder: (_, i) {
                    final xray = liveXrays[i];
                    final url  = xray['fileUrl']?.toString() ?? '';
                    final ts   = xray['uploadedAt'] as Timestamp?;
                    return GestureDetector(
                      onTap: () => _showXrayFullscreen(context, url, ts),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: DC.warning.withOpacity(0.4)),
                          color: DC.card,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: Stack(fit: StackFit.expand, children: [
                            _xrayImg(url, fit: BoxFit.cover),
                            Positioned(
                              bottom: 0, left: 0, right: 0,
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                color: Colors.black54,
                                child: Text(
                                  ts != null
                                    ? '${ts.toDate().day}/${ts.toDate().month}/${ts.toDate().year}'
                                    : '',
                                  style: const TextStyle(color: Colors.white, fontSize: 9),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
 
              // ── Diagnosis history ──────────────────────────────────────────
              const SizedBox(height: 20),
              Row(children: [
                const Icon(Icons.history_edu_rounded, color: DC.info, size: 18),
                const SizedBox(width: 8),
                const Text('Diagnosis History',
                    style: TextStyle(color: DC.text, fontWeight: FontWeight.bold, fontSize: 15)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: DC.info.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: DC.info.withOpacity(0.3)),
                  ),
                  child: Text('${liveDiagnoses.length} entries',
                      style: const TextStyle(color: DC.info, fontSize: 11, fontWeight: FontWeight.bold)),
                ),
              ]),
              const SizedBox(height: 12),
 
              if (liveDiagnoses.isEmpty)
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: DC.card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: DC.border),
                  ),
                  child: const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.inbox_outlined, color: DC.textMuted, size: 36),
                    SizedBox(height: 8),
                    Text('No diagnosis entries yet',
                        style: TextStyle(color: DC.textSub, fontSize: 13)),
                    SizedBox(height: 4),
                    Text('Tap "Diagnosis" on the record card to add one',
                        style: TextStyle(color: DC.textMuted, fontSize: 11)),
                  ])),
                )
              else
                ...liveDiagnoses.reversed.toList().asMap().entries.map((e) {
                  final idx = liveDiagnoses.length - e.key;
                  final d = e.value;
                  final ts = d['date'];
                  final dateStr = ts is Timestamp ? _fmt(ts) : '—';
                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: DC.card,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: DC.border),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Container(
                          width: 26, height: 26,
                          decoration: BoxDecoration(
                            color: DC.info.withOpacity(0.15),
                            shape: BoxShape.circle,
                          ),
                          child: Center(child: Text('$idx',
                              style: const TextStyle(color: DC.info, fontSize: 12, fontWeight: FontWeight.bold))),
                        ),
                        const SizedBox(width: 10),
                        Expanded(child: Text(d['title']?.toString() ?? '—',
                            style: const TextStyle(color: DC.text, fontWeight: FontWeight.bold, fontSize: 14))),
                        Text(dateStr.split('  ').first,
                            style: const TextStyle(color: DC.textMuted, fontSize: 10)),
                      ]),
                      if ((d['findings'] ?? '').isNotEmpty) ...[
                        const SizedBox(height: 10),
                        _diagRow(Icons.search_rounded, 'Findings', d['findings']),
                      ],
                      if ((d['prescription'] ?? '').isNotEmpty) ...[
                        const SizedBox(height: 6),
                        _diagRow(Icons.medication_outlined, 'Prescription', d['prescription']),
                      ],
                      if ((d['followup'] ?? '').isNotEmpty) ...[
                        const SizedBox(height: 6),
                        _diagRow(Icons.calendar_today_outlined, 'Follow-up', d['followup']),
                      ],
                    ]),
                  );
                }),
            ],
          );
        },
      ),
    );
  }
 
  void _showXrayFullscreen(BuildContext context, String url, Timestamp? ts) {
    showDialog(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: EdgeInsets.zero,
        child: Stack(children: [
          InteractiveViewer(
            child: Center(
              child: _xrayImg(url, fit: BoxFit.contain),
            ),
          ),
          Positioned(
            top: 40, right: 16,
            child: GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
              ),
            ),
          ),
          if (ts != null)
            Positioned(
              bottom: 40, left: 0, right: 0,
              child: Center(child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'Taken: ${ts.toDate().day}/${ts.toDate().month}/${ts.toDate().year}',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
              )),
            ),
        ]),
      ),
    );
  }
 
  Widget _section(String title, List<Widget> rows) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DC.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DC.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: const TextStyle(color: DC.textSub, fontSize: 11,
                fontWeight: FontWeight.w600, letterSpacing: 0.5)),
        const SizedBox(height: 12),
        ...rows,
      ]),
    );
  }
 
  Widget _row(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Icon(icon, color: DC.green, size: 15),
        const SizedBox(width: 10),
        Text(label, style: const TextStyle(color: DC.textSub, fontSize: 12)),
        const Spacer(),
        Flexible(child: Text(value.isEmpty ? '—' : value,
            style: const TextStyle(color: DC.text, fontWeight: FontWeight.w600, fontSize: 12),
            textAlign: TextAlign.right)),
      ]),
    );
  }
 
  Widget _diagRow(IconData icon, String label, dynamic value) {
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: DC.info, size: 14),
      const SizedBox(width: 8),
      Text('$label: ', style: const TextStyle(color: DC.textSub, fontSize: 12)),
      Expanded(child: Text(value?.toString() ?? '—',
          style: const TextStyle(color: DC.text, fontSize: 12))),
    ]);
  }
}