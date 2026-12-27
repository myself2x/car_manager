import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// 저장된 차 사진. 안드로이드는 파일 경로, 웹은 data: 문자열입니다.
ImageProvider? carPhoto(String? value) {
  if (value == null) return null;
  if (value.startsWith('data:')) {
    return MemoryImage(base64Decode(value.substring(value.indexOf(',') + 1)));
  }
  if (kIsWeb) return null;
  final file = File(value);
  return file.existsSync() ? FileImage(file) : null;
}
