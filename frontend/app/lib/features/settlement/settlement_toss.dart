import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// 토스 앱의 송금 화면을 여는 주소 만들기와 열기.
///
/// 주소에는 은행, 계좌번호, 금액이 들어 있으므로 **로그, 오류 보고, 화면 문구에 남기지 않는다**
/// (이 파일의 어떤 코드도 주소를 글자로 내보내지 않는다).
class SettlementToss {
  const SettlementToss._();

  static const String scheme = 'supertoss';
  static const String host = 'send';

  /// 토스를 열 수 없을 때 안내 (계좌번호는 이미 복사된 뒤에 보인다)
  static const String unavailableMessage =
      '토스 앱을 열 수 없어요. 계좌번호를 복사했어요. 직접 송금해 주세요.';

  /// `supertoss://send?bank=은행&accountNo=계좌번호(하이픈 없음)&amount=1인당 금액`.
  /// 금액은 서버가 준 1인당 금액을 그대로 쓴다. [origin]은 회비 송금처럼 출처를 밝힐 때만 붙인다 (택시 정산은 붙이지 않는다). 한글과 공백은 %로 인코딩한다 (공백이 '+'가 되지 않게 직접 인코딩).
  static Uri uri({
    required String bank,
    required String accountNumber,
    required int amount,
    String? origin,
  }) {
    final digits = accountNumber.replaceAll('-', '').trim();
    final query = [
      'bank=${Uri.encodeComponent(bank.trim())}',
      'accountNo=${Uri.encodeComponent(digits)}',
      'amount=$amount',
      if (origin != null) 'origin=${Uri.encodeComponent(origin)}',
    ].join('&');
    return Uri(scheme: scheme, host: host, query: query);
  }
}

/// 주소를 열어 본다. 열었으면 true, 열 수 없으면 false (예외는 부르는 쪽이 false와 같게 다룬다)
typedef TossLauncher = Future<bool> Function(Uri uri);

Future<bool> _launchWithUrlLauncher(Uri uri) async {
  if (!await canLaunchUrl(uri)) return false;
  return launchUrl(uri);
}

/// 테스트에서는 이것을 바꿔 끼워 실제 앱을 열지 않는다
final tossLauncherProvider = Provider<TossLauncher>(
  (ref) => _launchWithUrlLauncher,
);
