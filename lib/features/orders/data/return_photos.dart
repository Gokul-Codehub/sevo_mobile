import 'dart:convert';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

/// The server takes up to three photos of 1 MB together, inside the return request itself.
const int kReturnPhotosMax = 3;
const int kReturnPhotosBytes = 1000 * 1000;

/// Small enough that three photos fit, still clear enough to see the damage.
Future<XFile?> pickReturnPhoto(ImageSource source) =>
    ImagePicker().pickImage(source: source, maxWidth: 1100, maxHeight: 1100, imageQuality: 65);

/// The picture type from its first bytes (a file name can say anything), or null when the server would refuse it.
String? returnPhotoType(Uint8List b) {
  bool at(int i, List<int> want) {
    if (b.length < i + want.length) return false;
    for (var n = 0; n < want.length; n++) {
      if (b[i + n] != want[n]) return false;
    }
    return true;
  }

  if (at(0, const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (at(0, const [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
  if (at(0, const [0x52, 0x49, 0x46, 0x46]) && at(8, const [0x57, 0x45, 0x42, 0x50])) return 'image/webp';
  return null;
}

/// The photos as the server wants them, or the message for the customer when they can't be sent.
Future<({List<String> photos, String? problem})> encodeReturnPhotos(List<XFile> files) async {
  final out = <String>[];
  var total = 0;
  for (final f in files.take(kReturnPhotosMax)) {
    final Uint8List bytes;
    try {
      bytes = await f.readAsBytes();
    } catch (_) {
      return (photos: const <String>[], problem: 'A photo could not be read. Please remove it and add it again.');
    }
    final type = returnPhotoType(bytes);
    if (type == null) return (photos: const <String>[], problem: 'Please use JPEG or PNG photos.');
    total += bytes.length;
    if (total > kReturnPhotosBytes) {
      return (photos: const <String>[], problem: 'The photos are too large. Please remove one, or take new photos with the camera.');
    }
    out.add('data:$type;base64,${base64Encode(bytes)}');
  }
  return (photos: out, problem: null);
}
