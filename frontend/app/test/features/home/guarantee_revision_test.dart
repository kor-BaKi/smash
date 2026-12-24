import 'package:app/dev/screens/fake_dues_admin.dart';
import 'package:app/dev/screens/fake_free_period.dart';
import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/features/dues_admin/dues_admin_models.dart';
import 'package:app/features/dues_admin/dues_admin_provider.dart';
import 'package:app/features/dues_admin/dues_admin_remote.dart';
import 'package:app/features/free_period_admin/free_period_provider.dart';
import 'package:app/features/free_period_admin/free_period_remote.dart';
import 'package:app/features/home/provider/guarantee_revision.dart';
import 'package:app/features/semester_admin/semester_admin_provider.dart';
import 'package:app/features/semester_admin/semester_admin_remote.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 보장 횟수를 바꾸는 저장(회비 회차, 자유활동 기간, 학기)마다 갱신 신호가 간다.
/// 저장됐는지 모를 때도 보내고(바뀌었을 수 있다), 확실히 실패했을 때는 보내지 않는다
void main() {
  final timeout = DioException(
    requestOptions: RequestOptions(path: '/x'),
    type: DioExceptionType.receiveTimeout,
  );
  final refused = fakeDuesError(500, 'X');
  DateTime d(int m, int day) => DateTime(2027, m, day);

  late FakeDuesAdminRemote dues;
  late FakeFreePeriodRemote free;
  late FakeSemesterAdminRemote semesters;
  late ProviderContainer c;

  setUp(() {
    dues = FakeDuesAdminRemote();
    free = FakeFreePeriodRemote(periods: []);
    semesters = FakeSemesterAdminRemote(semesters: []);
    c = ProviderContainer(
      overrides: [
        duesAdminRemoteProvider.overrideWithValue(dues),
        freePeriodRemoteProvider.overrideWithValue(free),
        semesterAdminRemoteProvider.overrideWithValue(semesters),
      ],
    );
    addTearDown(c.dispose);
    c.listen(duesAdminProvider, (_, _) {});
    c.listen(freePeriodAdminProvider, (_, _) {});
    c.listen(semesterAdminProvider, (_, _) {});
  });

  int revision() => c.read(guaranteeRevisionProvider);

  final draft = DuesRoundDraft(
    name: '5월 회비',
    start: d(5, 3),
    end: d(5, 28),
    due: d(5, 10),
    baseFee: 5000,
    perSessionFee: 2000,
  );

  test('회차: 만들기, 수정, 삭제마다 한 번씩', () async {
    final n = c.read(duesAdminProvider.notifier);
    await n.load();
    expect((await n.create(draft)).ok, isTrue);
    expect(revision(), 1);
    final id = dues.rounds.firstWhere((r) => r.name == '5월 회비').id;
    expect((await n.update(id, draft)).ok, isTrue);
    expect(revision(), 2);
    expect((await n.delete(id)).ok, isTrue);
    expect(revision(), 3);
  });

  test('자유활동 기간: 추가, 수정, 삭제마다 한 번씩', () async {
    final n = c.read(freePeriodAdminProvider.notifier);
    await n.load();
    expect((await n.add(d(5, 3), d(5, 7))).ok, isTrue);
    expect(revision(), 1);
    final id = free.periods.single.id;
    expect((await n.update(id, d(5, 4), d(5, 7))).ok, isTrue);
    expect(revision(), 2);
    expect((await n.delete(id)).ok, isTrue);
    expect(revision(), 3);
  });

  test('학기: 추가, 수정, 삭제마다 한 번씩', () async {
    final n = c.read(semesterAdminProvider.notifier);
    await n.load();
    expect((await n.add(d(3, 2), d(6, 20))).ok, isTrue);
    expect(revision(), 1);
    final id = semesters.semesters.single.id;
    expect((await n.update(id, d(3, 2), d(6, 21))).ok, isTrue);
    expect(revision(), 2);
    expect((await n.delete(id)).ok, isTrue);
    expect(revision(), 3);
  });

  test('실패하면 보내지 않고, 저장됐는지 모르면 보낸다', () async {
    final n = c.read(duesAdminProvider.notifier);
    await n.load();
    dues.writeErrors.add(refused);
    expect((await n.create(draft)).ok, isFalse);
    expect(revision(), 0);
    dues.writeErrors.add(timeout);
    dues.fetchErrors.add(timeout);
    expect((await n.create(draft)).ok, isFalse);
    expect(revision(), 1);

    final f = c.read(freePeriodAdminProvider.notifier);
    await f.load();
    free.createErrors.add(refused);
    await f.add(d(5, 3), d(5, 7));
    expect(revision(), 1);
    free.createErrors.add(timeout);
    free.fetchErrors.add(timeout);
    await f.add(d(5, 3), d(5, 7));
    expect(revision(), 2);

    final s = c.read(semesterAdminProvider.notifier);
    await s.load();
    semesters.createErrors.add(refused);
    await s.add(d(3, 2), d(6, 20));
    expect(revision(), 2);
    semesters.createErrors.add(timeout);
    semesters.fetchErrors.add(timeout);
    await s.add(d(3, 2), d(6, 20));
    expect(revision(), 3);
  });
}
