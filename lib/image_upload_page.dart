import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

const String cloudName = 'yczjctwz';
const String uploadPreset = 'student_unsigned';

class ImageUploadPage extends StatefulWidget {
  const ImageUploadPage({super.key});

  @override
  State<ImageUploadPage> createState() => _ImageUploadPageState();
}

class _ImageUploadPageState extends State<ImageUploadPage> {
  final ImagePicker picker = ImagePicker();

  XFile? pickedFile;
  Uint8List? pickedBytes;
  String? uploadedUrl;
  bool uploading = false;

  void showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> pickImage() async {
    final file = await picker.pickImage(source: ImageSource.gallery);

    if (file == null) return;

    final bytes = await file.readAsBytes();

    if (!mounted) return;

    setState(() {
      pickedFile = file;
      pickedBytes = bytes;
      uploadedUrl = null;
    });
  }

  Future<void> uploadImage() async {
    if (uploading) return;

    final user = FirebaseAuth.instance.currentUser;

    if (user == null || user.isAnonymous) {
      showMessage('Please log in before uploading.');
      return;
    }

    final file = pickedFile;
    final bytes = pickedBytes;

    if (file == null || bytes == null) {
      showMessage('Select an image first.');
      return;
    }

    setState(() {
      uploading = true;
    });

    try {
      final request =
          http.MultipartRequest(
              'POST',
              Uri.parse(
                'https://api.cloudinary.com/v1_1/$cloudName/image/upload',
              ),
            )
            ..fields['upload_preset'] = uploadPreset
            ..files.add(
              http.MultipartFile.fromBytes('file', bytes, filename: file.name),
            );

      final streamed = await request.send();
      final response = await http.Response.fromStream(streamed);

      if (response.statusCode != 200) {
        throw Exception('Cloudinary upload failed.');
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final secureUrl = data['secure_url'] as String;

      if (FirebaseAuth.instance.currentUser?.uid != user.uid) {
        throw Exception('The account changed during upload.');
      }

      try {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .collection('uploads')
            .add({
              'imageUrl': secureUrl,
              'publicId': data['public_id'] as String,
              'createdAt': FieldValue.serverTimestamp(),
            });
      } catch (_) {
        throw Exception(
          'The image reached Cloudinary, but its record '
          'could not be saved in Firestore. '
          'Check the database before uploading again.',
        );
      }

      if (!mounted) return;

      setState(() {
        uploadedUrl = secureUrl;
      });

      showMessage('Image uploaded and linked to your account!');
    } catch (error) {
      if (!mounted) return;

      showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() {
          uploading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Upload Image')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (pickedBytes != null)
            Image.memory(pickedBytes!, height: 220, fit: BoxFit.cover)
          else
            const SizedBox(
              height: 220,
              child: Center(
                child: Icon(Icons.image, size: 80, color: Colors.grey),
              ),
            ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: uploading ? null : pickImage,
            icon: const Icon(Icons.photo_library),
            label: const Text('Choose Image'),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: uploading ? null : uploadImage,
            icon: const Icon(Icons.cloud_upload),
            label: Text(uploading ? 'Uploading...' : 'Upload to Cloudinary'),
          ),
          if (uploadedUrl != null) ...[
            const SizedBox(height: 24),
            const Text(
              'Uploaded Image URL',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            SelectableText(uploadedUrl!),
            const SizedBox(height: 12),
            Image.network(uploadedUrl!, height: 220, fit: BoxFit.cover),
          ],
        ],
      ),
    );
  }
}
