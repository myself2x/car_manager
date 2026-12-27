import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

/// 아이폰 웹 앱: 브라우저 저장소에 SQLite를 둡니다.
void setupDatabase() => databaseFactory = databaseFactoryFfiWeb;
