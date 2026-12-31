/// 화면에 보일 부원 이름. 이름이 같은 부원이 있어 임원이 구분 이름을 정했으면 "김민준 (키 큰)", 아니면 이름 그대로이다.
///
/// 다른 부원의 이름을 보이는 모든 화면이 이 함수만 쓴다. 보이는 글자일 뿐이라서 사람을 가려내는 데는 쓰지 않는다
/// (나, 결제자, 조장인지는 언제나 id로 본다). 이름과 구분 이름은 로그나 오류 문구에 넣지 않는다
String personName(String name, String? distinctName) {
  final distinct = distinctName?.trim() ?? '';
  return distinct.isEmpty ? name : '$name ($distinct)';
}
