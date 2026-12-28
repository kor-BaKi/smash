import '../../core/format/person_name.dart';

/// 갤러리와 테스트가 쓰는 가장 긴 경우의 이름: 긴 이름과 10자 구분 이름 (명백한 가짜 값이다)
const galleryLongName = '남궁민수아르테미스';
const galleryLongDistinct = '가나다라마바사아자차';

/// 화면에 보여야 하는 글자
final galleryLongShown = personName(galleryLongName, galleryLongDistinct);

/// 갤러리에서 구분 이름을 보는 상태의 이름은 모두 이것으로 시작한다
const galleryDistinctLabel = '구분 이름이 있는 부원';
