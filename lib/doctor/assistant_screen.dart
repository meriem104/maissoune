// lib/doctor/assistant_screen.dart
// AI Medical Assistant — powered by Claude, with full Firebase context injection

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'doctor_colors.dart';

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key});
  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final TextEditingController _ctrl   = TextEditingController();
  final ScrollController       _scroll = ScrollController();
  final List<Map<String, String>> _messages = [];
  bool _loading = false;

  // Quick-prompt suggestions
  final List<Map<String, dynamic>> _suggestions = [
    {'label': 'Today\'s appointments', 'icon': Icons.calendar_today_outlined,
     'prompt': 'Summarize my appointments for today and any pending requests.'},
    {'label': 'Diagnose cavity',       'icon': Icons.search_rounded,
     'prompt': 'What are the clinical signs and treatment protocol for a dental cavity?'},
    {'label': 'Drug interactions',     'icon': Icons.medication_outlined,
     'prompt': 'What are common drug interactions I should know about for dental pain medication?'},
    {'label': 'Patient follow-up',     'icon': Icons.people_outline,
     'prompt': 'Give me best practices for patient follow-up after a dental procedure.'},
    {'label': 'X-Ray interpretation',  'icon': Icons.image_outlined,
     'prompt': 'How do I interpret a dental periapical X-ray correctly?'},
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  // ── Build context string from Firestore ─────────────────────────────────────
  Future<String> _buildContext() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return '';

    final db = FirebaseFirestore.instance;
    final buffer = StringBuffer();

    try {
      // Doctor info
      final doctorDoc = await db.collection('doctors').doc(uid).get();
      if (doctorDoc.exists) {
        final d = doctorDoc.data()!;
        buffer.writeln('Doctor: Dr. ${d['firstName'] ?? ''} ${d['lastName'] ?? ''}');
        if ((d['specialty'] ?? '').isNotEmpty)
          buffer.writeln('Specialty: ${d['specialty']}');
      }

      // Today's appointments
      final now   = DateTime.now();
      final start = DateTime(now.year, now.month, now.day);
      final end   = start.add(const Duration(days: 1));
      final todaySnap = await db.collection('appointments')
          .where('doctorId', isEqualTo: uid)
          .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
          .where('date', isLessThan: Timestamp.fromDate(end))
          .get();
      final todayActive = todaySnap.docs.where((d) =>
          (d.data()['status'] ?? '') != 'cancelled').toList();
      buffer.writeln('Today\'s appointments: ${todayActive.length}');
      for (final doc in todayActive) {
        final d = doc.data();
        buffer.writeln('  - ${d['patientName'] ?? 'Patient'} at ${d['time'] ?? '—'} (${d['status'] ?? ''}): ${d['service'] ?? ''}');
      }

      // Pending requests
      final pendingSnap = await db.collection('appointments')
          .where('doctorId', isEqualTo: uid)
          .where('status', isEqualTo: 'pending')
          .get();
      buffer.writeln('Pending appointment requests: ${pendingSnap.docs.length}');

      // Total patients
      final patientsSnap = await db.collection('doctors')
          .doc(uid).collection('patients').get();
      buffer.writeln('Total registered patients: ${patientsSnap.docs.length}');

    } catch (_) {}

    return buffer.toString();
  }

  Future<void> _send(String text) async {
    if (text.trim().isEmpty || _loading) return;
    _ctrl.clear();
    setState(() {
      _messages.add({'role': 'user', 'content': text.trim()});
      _loading = true;
    });
    _scrollToBottom();

    final context = await _buildContext();

    try {
      final response = await _callClaude(text.trim(), context);
      if (mounted) setState(() {
        _messages.add({'role': 'assistant', 'content': response});
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        _messages.add({'role': 'assistant',
          'content': 'Sorry, an error occurred. Please check your API key or try again.',
        });
        _loading = false;
      });
    }
    _scrollToBottom();
  }

  Future<String> _callClaude(String userMessage, String ctx) async {
    final uri = Uri.parse('https://api.anthropic.com/v1/messages');

    // Build conversation history
    final msgs = _messages.take(_messages.length - 1).map((m) => {
      'role': m['role'],
      'content': m['content'],
    }).toList();
    msgs.add({'role': 'user', 'content': userMessage});

    final body = jsonEncode({
      'model'     : 'claude-sonnet-4-20250514',
      'max_tokens': 1000,
      'system'    : '''You are an intelligent medical assistant for a doctor.
You respond in clear, professional English.
You help with diagnoses, patient management, clinical protocols, medication, and medical record advice.
Be concise but thorough. Use bullet points when listing multiple items.

Current clinic context:
$ctx''',
      'messages'  : msgs,
    });

    final response = await http.post(
      uri,
      headers: {
        'Content-Type'      : 'application/json',
        'x-api-key'         : 'YOUR_API_KEY_HERE',  // ← Replace with your key
        'anthropic-version' : '2023-06-01',
      },
      body: body,
    );

    if (response.statusCode == 200) {
      final json = jsonDecode(response.body);
      return (json['content'] as List).firstWhere(
        (c) => c['type'] == 'text', orElse: () => {'text': 'No response.'})['text'];
    } else {
      throw Exception('API error ${response.statusCode}: ${response.body}');
    }
  }

  void _clearChat() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: DC.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: DC.border),
        ),
        title: const Text('Clear conversation', style: TextStyle(color: DC.text)),
        content: const Text('Start a new conversation?',
            style: TextStyle(color: DC.textSub)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel', style: TextStyle(color: DC.textSub)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: DC.green, foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () {
              setState(() => _messages.clear());
              Navigator.pop(context);
            },
            child: const Text('Clear'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DC.bg,
      appBar: AppBar(
        backgroundColor: DC.surface,
        elevation: 0,
        title: Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF10D7C8), Color(0xFF2EF3FF)],
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.psychology_rounded, color: Colors.black, size: 18),
          ),
          const SizedBox(width: 10),
          const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('AI Assistant', style: TextStyle(color: DC.text, fontWeight: FontWeight.bold, fontSize: 16)),
            Text('Powered by Claude', style: TextStyle(color: DC.textSub, fontSize: 10)),
          ]),
        ]),
        actions: [
          if (_messages.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.refresh_rounded, color: DC.textSub),
              onPressed: _clearChat,
              tooltip: 'New conversation',
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: DC.border),
        ),
      ),
      body: Column(children: [
        Expanded(
          child: _messages.isEmpty ? _buildWelcome() : _buildChat(),
        ),
        _buildInput(),
      ]),
    );
  }

  // ── Welcome screen ──────────────────────────────────────────────────────────
  Widget _buildWelcome() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 20),
        // Icon
        Center(child: Container(
          width: 72, height: 72,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: [Color(0xFF10D7C8), Color(0xFF2EF3FF)],
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [BoxShadow(color: DC.green.withOpacity(0.25), blurRadius: 20, offset: const Offset(0,6))],
          ),
          child: const Icon(Icons.psychology_rounded, color: Colors.black, size: 36),
        )),
        const SizedBox(height: 20),
        const Center(child: Text('How can I help you today?',
            style: TextStyle(color: DC.text, fontSize: 20, fontWeight: FontWeight.bold))),
        const SizedBox(height: 6),
        const Center(child: Text('Ask me about your patients, diagnoses,\nmedications, or clinical guidelines.',
            textAlign: TextAlign.center,
            style: TextStyle(color: DC.textSub, fontSize: 13, height: 1.5))),
        const SizedBox(height: 28),

        // Capabilities chips
        Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
          _capChip(Icons.people_outline, 'Patient management'),
          _capChip(Icons.medical_services_outlined, 'Diagnosis support'),
          _capChip(Icons.medication_outlined, 'Drug information'),
          _capChip(Icons.assignment_outlined, 'Medical records'),
          _capChip(Icons.calendar_today_outlined, 'Schedule overview'),
          _capChip(Icons.image_outlined, 'X-Ray guidance'),
        ]),
        const SizedBox(height: 28),

        const Text('Quick prompts',
            style: TextStyle(color: DC.textSub, fontSize: 12, fontWeight: FontWeight.w600,
                letterSpacing: 0.5)),
        const SizedBox(height: 12),
        ..._suggestions.map((s) => GestureDetector(
          onTap: () => _send(s['prompt'] as String),
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: DC.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: DC.border),
            ),
            child: Row(children: [
              Icon(s['icon'] as IconData, color: DC.green, size: 18),
              const SizedBox(width: 12),
              Expanded(child: Text(s['label'] as String,
                  style: const TextStyle(color: DC.text, fontSize: 13, fontWeight: FontWeight.w500))),
              const Icon(Icons.arrow_forward_ios_rounded, color: DC.textMuted, size: 12),
            ]),
          ),
        )),
      ],
    );
  }

  Widget _capChip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: DC.green.withOpacity(0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: DC.green.withOpacity(0.2)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: DC.green, size: 13),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(color: DC.green, fontSize: 11, fontWeight: FontWeight.w500)),
      ]),
    );
  }

  // ── Chat messages ───────────────────────────────────────────────────────────
  Widget _buildChat() {
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.all(16),
      itemCount: _messages.length + (_loading ? 1 : 0),
      itemBuilder: (_, i) {
        if (i == _messages.length) return _typingIndicator();
        final m   = _messages[i];
        final isUser = m['role'] == 'user';
        return Align(
          alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.82),
            margin: EdgeInsets.only(
              bottom: 12,
              left:  isUser ? 40 : 0,
              right: isUser ? 0  : 40,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: isUser ? DC.green.withOpacity(0.15) : DC.card,
              borderRadius: BorderRadius.only(
                topLeft:     const Radius.circular(16),
                topRight:    const Radius.circular(16),
                bottomLeft:  Radius.circular(isUser ? 16 : 4),
                bottomRight: Radius.circular(isUser ? 4  : 16),
              ),
              border: Border.all(
                color: isUser ? DC.green.withOpacity(0.3) : DC.border,
              ),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (!isUser)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(children: [
                    const Icon(Icons.psychology_rounded, color: DC.green, size: 14),
                    const SizedBox(width: 4),
                    const Text('Assistant',
                        style: TextStyle(color: DC.green, fontSize: 10, fontWeight: FontWeight.bold)),
                  ]),
                ),
              Text(m['content']!,
                  style: const TextStyle(color: DC.text, fontSize: 14, height: 1.5)),
            ]),
          ),
        );
      },
    );
  }

  Widget _typingIndicator() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: DC.card,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(16), topRight: Radius.circular(16),
            bottomRight: Radius.circular(16), bottomLeft: Radius.circular(4),
          ),
          border: Border.all(color: DC.border),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 40, child: LinearProgressIndicator(
            color: DC.green, backgroundColor: DC.green.withOpacity(0.15),
            borderRadius: BorderRadius.circular(4),
          )),
          const SizedBox(width: 10),
          const Text('Thinking...', style: TextStyle(color: DC.textSub, fontSize: 12)),
        ]),
      ),
    );
  }

  // ── Input bar ───────────────────────────────────────────────────────────────
  Widget _buildInput() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
      decoration: BoxDecoration(
        color: DC.surface,
        border: Border(top: BorderSide(color: DC.border)),
      ),
      child: SafeArea(
        top: false,
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _ctrl,
              style: const TextStyle(color: DC.text),
              maxLines: null,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              decoration: InputDecoration(
                hintText: 'Ask a medical question...',
                hintStyle: const TextStyle(color: DC.textMuted),
                filled: true, fillColor: DC.card,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: const BorderSide(color: DC.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: const BorderSide(color: DC.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: const BorderSide(color: DC.green, width: 1.5),
                ),
              ),
              onSubmitted: (v) => _send(v),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => _send(_ctrl.text),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 46, height: 46,
              decoration: BoxDecoration(
                color: _loading ? DC.textMuted : DC.green,
                shape: BoxShape.circle,
                boxShadow: _loading ? [] : [
                  BoxShadow(color: DC.green.withOpacity(0.35),
                      blurRadius: 12, offset: const Offset(0, 4)),
                ],
              ),
              child: _loading
                  ? const Center(child: SizedBox(
                      width: 18, height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white)))
                  : const Icon(Icons.send_rounded, color: Colors.black, size: 20),
            ),
          ),
        ]),
      ),
    );
  }
}
