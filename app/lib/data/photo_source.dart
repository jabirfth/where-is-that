import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

/// A photo returned by the camera or the gallery, in a temporary file.
class PickedPhoto {
  const PickedPhoto(this.path);

  final String path;
}

/// The camera or the photo picker cannot be opened, for example because
/// there is no camera app.
class PhotoSourceUnavailable implements Exception {
  const PhotoSourceUnavailable(this.cause);

  final Object cause;

  @override
  String toString() => 'PhotoSourceUnavailable: $cause';
}

abstract interface class PhotoSource {
  /// Opens the phone's camera app. Null when the owner cancels.
  Future<PickedPhoto?> takePhoto();

  /// Opens the system photo picker. Null when the owner cancels.
  Future<PickedPhoto?> pickFromGallery();

  /// A photo confirmed while Android had stopped the app, or null.
  Future<PickedPhoto?> retrieveLost();
}

class ImagePickerPhotoSource implements PhotoSource {
  ImagePickerPhotoSource() {
    final platform = ImagePickerPlatform.instance;
    // Gives the app only the chosen photo, with no storage permission, also
    // on Android 12 and earlier where the system photo picker is available.
    if (platform is ImagePickerAndroid) platform.useAndroidPhotoPicker = true;
  }

  final _picker = ImagePicker();

  @override
  Future<PickedPhoto?> takePhoto() async {
    try {
      return _wrap(
        await _picker.pickImage(
          source: ImageSource.camera,
          requestFullMetadata: false,
        ),
      );
    } on Exception catch (error) {
      throw PhotoSourceUnavailable(error);
    }
  }

  @override
  Future<PickedPhoto?> pickFromGallery() async {
    try {
      return _wrap(
        await _picker.pickImage(
          source: ImageSource.gallery,
          requestFullMetadata: false,
        ),
      );
    } on Exception catch (error) {
      throw PhotoSourceUnavailable(error);
    }
  }

  @override
  Future<PickedPhoto?> retrieveLost() async {
    if (!Platform.isAndroid) return null;
    final response = await _picker.retrieveLostData();
    if (response.isEmpty) return null;
    return _wrap(response.file);
  }

  PickedPhoto? _wrap(XFile? file) =>
      file == null ? null : PickedPhoto(file.path);
}
