import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/models.dart';

void main() {
  test('Track reads every shape of %(upstream:track)', () {
    final none = Track.parse('');
    expect((none.ahead, none.behind, none.gone, none.canFastForward), (0, 0, false, false));
    final ahead = Track.parse('[ahead 2]');
    expect((ahead.ahead, ahead.behind, ahead.canFastForward), (2, 0, false));
    final behind = Track.parse('[behind 3]');
    expect((behind.ahead, behind.behind, behind.canFastForward), (0, 3, true));
    final both = Track.parse('[ahead 2, behind 1]');
    expect((both.ahead, both.behind, both.canFastForward), (2, 1, false));
    final gone = Track.parse('[gone]');
    expect((gone.gone, gone.ahead, gone.behind, gone.canFastForward), (true, 0, 0, false));
  });

  test('RemoteBranch keeps a nested name whole and gives the full ref', () {
    final b = RemoteBranch({'remote': 'm1', 'name': 'mac-run/main', 'sha': 'abc', 'date': 0, 'subject': 's'});
    expect(b.full, 'm1/mac-run/main');
    expect(b.ref, 'refs/remotes/m1/mac-run/main');
  });

  test('RemoteBranches reads upstreams and tracks; none() is empty', () {
    final r = RemoteBranches({
      'remotes': [
        {'name': 'origin', 'url': 'https://example.com/a.git'},
      ],
      'branches': [
        {'remote': 'origin', 'name': 'main', 'sha': 'a', 'date': 0, 'subject': 's'},
      ],
      'upstream': {'main': 'origin/main'},
      'track': {'main': '[behind 1]'},
    });
    expect(r.remotes.single.url, 'https://example.com/a.git');
    expect(r.upstream['main'], 'origin/main');
    expect(r.track['main']!.canFastForward, isTrue);
    expect(RemoteBranches.none().branches, isEmpty);
  });
}
