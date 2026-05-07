import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../theme/app_colors.dart';

class XRayImagesPage extends StatelessWidget {
  const XRayImagesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: AppColors.bgGradient),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 20, 0),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back_ios_new_rounded,
                          color: AppColors.neonCyan),
                      onPressed: () => Navigator.pop(context),
                    ),
                    const SizedBox(width: 4),
                    const Text('My X-Ray Images',
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: AppColors.text)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.neonCyan.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.neonCyan.withOpacity(0.25)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.info_outline_rounded,
                          color: AppColors.neonCyan, size: 16),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'X-Rays shared by your doctor appear here automatically.',
                          style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(child: _XRayList(uid: uid)),
            ],
          ),
        ),
      ),
    );
  }
}

class _XRayList extends StatelessWidget {
  final String uid;
  const _XRayList({required this.uid});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('xray')
          .where('patientId', isEqualTo: uid)
          .orderBy('createdAt', descending: true)
          .snapshots(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(
              child: CircularProgressIndicator(
                  color: AppColors.neonCyan, strokeWidth: 2));
        }

        final docs = snap.data?.docs ?? [];
        if (docs.isNotEmpty) return _buildList(docs);

        // Fallback: patientId in Firestore might be a name not a UID
        return FutureBuilder<String?>(
          future: _getPatientName(uid),
          builder: (context, nameSnap) {
            if (!nameSnap.hasData) {
              return const Center(
                  child: CircularProgressIndicator(
                      color: AppColors.neonCyan, strokeWidth: 2));
            }
            final name = nameSnap.data;
            if (name == null || name.isEmpty) return _emptyState();
            return StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('xray')
                  .where('patientName', isEqualTo: name)
                  .orderBy('createdAt', descending: true)
                  .snapshots(),
              builder: (context, fb) {
                if (fb.connectionState == ConnectionState.waiting) {
                  return const Center(
                      child: CircularProgressIndicator(
                          color: AppColors.neonCyan, strokeWidth: 2));
                }
                final fbDocs = fb.data?.docs ?? [];
                if (fbDocs.isEmpty) return _emptyState();
                return _buildList(fbDocs);
              },
            );
          },
        );
      },
    );
  }

  Future<String?> _getPatientName(String uid) async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('patients')
          .doc(uid)
          .get();
      final data = doc.data();
      if (data == null) return null;
      return (data['name'] ?? data['fullName'] ?? '').toString().trim();
    } catch (_) {
      return null;
    }
  }

  Widget _buildList(List<QueryDocumentSnapshot> docs) {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: docs.length,
      itemBuilder: (context, i) => _XRayCard(doc: docs[i]),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.image_not_supported_rounded,
              size: 60, color: AppColors.textMuted.withOpacity(0.35)),
          const SizedBox(height: 14),
          const Text('No X-Ray images yet',
              style: TextStyle(
                  color: AppColors.textMuted,
                  fontWeight: FontWeight.bold,
                  fontSize: 15)),
          const SizedBox(height: 6),
          const Text(
            'When your doctor shares an X-Ray\nit will appear here automatically.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _XRayCard extends StatelessWidget {
  final QueryDocumentSnapshot doc;
  const _XRayCard({required this.doc});

  @override
  Widget build(BuildContext context) {
    final d = doc.data() as Map<String, dynamic>;
    final imageData = (d['fileUrl'] ?? d['imageUrl'] ?? '') as String;
    final label = (d['label'] ?? 'X-Ray') as String;
    final ts = d['createdAt'] as Timestamp?;
    final dateStr = ts != null
        ? '${ts.toDate().day}/${ts.toDate().month}/${ts.toDate().year}'
        : '';

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: AppColors.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.neonCyan.withOpacity(0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.neonCyan.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.image_rounded,
                      color: AppColors.neonCyan, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label,
                          style: const TextStyle(
                              color: AppColors.text,
                              fontWeight: FontWeight.bold,
                              fontSize: 14)),
                      if (dateStr.isNotEmpty)
                        Text(dateStr,
                            style: const TextStyle(
                                color: AppColors.textMuted, fontSize: 11)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => _FullscreenXRay(imageData: imageData)),
            ),
            child: _XRayImage(imageData: imageData, height: 200),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: AppColors.neonCyan.withOpacity(0.5)),
                  foregroundColor: AppColors.neonCyan,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
                icon: const Icon(Icons.fullscreen_rounded, size: 16),
                label: const Text('View Full Screen',
                    style: TextStyle(fontSize: 13)),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => _FullscreenXRay(imageData: imageData)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Renders a base64 data: URI or a regular https:// image URL
class _XRayImage extends StatelessWidget {
  final String imageData;
  final double height;
  const _XRayImage({required this.imageData, this.height = 200});

  bool get _isBase64 => imageData.startsWith('data:');

  @override
  Widget build(BuildContext context) {
    if (imageData.isEmpty) {
      return Container(
        height: height,
        color: Colors.black12,
        alignment: Alignment.center,
        child: const Icon(Icons.image_not_supported_rounded,
            color: Colors.grey, size: 36),
      );
    }

    if (_isBase64) {
      final comma = imageData.indexOf(',');
      final b64 = comma >= 0 ? imageData.substring(comma + 1) : imageData;
      try {
        final bytes = base64Decode(b64);
        return Image.memory(
          bytes,
          width: double.infinity,
          height: height,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(
            height: height,
            color: Colors.black12,
            alignment: Alignment.center,
            child: const Icon(Icons.broken_image_rounded,
                color: Colors.grey, size: 36),
          ),
        );
      } catch (_) {
        return Container(
          height: height,
          color: Colors.black12,
          alignment: Alignment.center,
          child: const Icon(Icons.broken_image_rounded,
              color: Colors.grey, size: 36),
        );
      }
    }

    return Image.network(
      imageData,
      width: double.infinity,
      height: height,
      fit: BoxFit.cover,
      loadingBuilder: (ctx, child, prog) {
        if (prog == null) return child;
        return Container(
          height: height,
          color: Colors.black12,
          alignment: Alignment.center,
          child: const CircularProgressIndicator(
              color: AppColors.neonCyan, strokeWidth: 2),
        );
      },
      errorBuilder: (_, __, ___) => Container(
        height: height,
        color: Colors.black12,
        alignment: Alignment.center,
        child: const Icon(Icons.broken_image_rounded,
            color: Colors.grey, size: 36),
      ),
    );
  }
}

class _FullscreenXRay extends StatelessWidget {
  final String imageData;
  const _FullscreenXRay({required this.imageData});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text('X-Ray', style: TextStyle(color: Colors.white)),
      ),
      body: InteractiveViewer(
        minScale: 0.5,
        maxScale: 6.0,
        child: Center(child: _XRayImage(imageData: imageData, height: 500)),
      ),
    );
  }
}
