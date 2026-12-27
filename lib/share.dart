/// 지도 앱이 공유한 글에서 정비소 이름·주소·전화번호를 뽑습니다.
/// 보통 '[네이버 지도] / 상호 / 주소 / 링크' 모양이고 전화번호는 없을 수 있습니다.
Map<String, String> parseSharedPlace(String raw) {
  final phonePattern = RegExp(r'0\d{1,3}[-. )]?\d{3,4}[-. ]?\d{4}|1[568]\d{2}-?\d{4}');
  final phone = phonePattern.firstMatch(raw)?.group(0) ?? '';
  final lines = [
    for (final line in raw
        .replaceAll(RegExp(r'https?://\S+'), '')
        .replaceAll(RegExp(r'\[(네이버 ?지도|카카오 ?맵)\]'), '')
        .replaceAll(phonePattern, '')
        .split('\n'))
      if (line.trim().length > 1) line.trim()
  ];
  // 지도에서 그 장소 페이지를 바로 여는 링크
  final url = RegExp(r'https://(naver\.me|[a-z.]*map\.naver\.com|m\.place\.naver\.com|kko\.to|place\.map\.kakao\.com)/\S+')
          .firstMatch(raw)
          ?.group(0) ??
      '';
  return {
    'url': url,
    'name': lines.isEmpty ? '' : lines.first,
    'address': lines.length > 1 ? lines[1] : '',
    'phone': phone,
  };
}
