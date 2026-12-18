import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_cleaner/core/models.dart';
import 'package:photo_cleaner/core/trash_logic.dart';

void main() {
  final g = PhotoGroup(kind: GroupKind.near, ids: ['a', 'b', 'c'], suggestedKeepId: 'a');
  LiveState ok() => LiveState(exists: true, favorite: false);

  test('revalidateDropsMissing', () {
    final r = revalidate({'b', 'c'}, [g], {'a': ok(), 'b': LiveState(exists: false, favorite: false), 'c': ok()});
    expect(r.ok, ['c']);
    expect(r.dropped.keys, ['b']);
  });

  test('revalidate drops photos favourited since the scan', () {
    final r = revalidate({'b'}, [g], {'a': ok(), 'b': LiveState(exists: true, favorite: true), 'c': ok()});
    expect(r.ok, isEmpty);
  });

  test('revalidate never empties a group when the keeper vanished', () {
    final r = revalidate({'b', 'c'}, [g], {'a': LiveState(exists: false, favorite: false), 'b': ok(), 'c': ok()});
    expect(r.ok.length, 1);
    expect(r.dropped.length, 1);
  });

  SafeTrash make({bool android = true, int sdk = 33, List<String>? returns, List<String>? calls}) => SafeTrash(
      isAndroid: android,
      isIOS: !android,
      androidSdk: sdk,
      androidMoveToTrash: (ids) async {
        calls?.add('android');
        return returns ?? ids;
      },
      iosMoveToRecentlyDeleted: (ids) async {
        calls?.add('ios');
        return returns ?? ids;
      });

  test('trashDeclinedKeepsMarks: user cancels system dialog, nothing reported moved', () async {
    final r = await make(returns: []).moveToTrash(['b', 'c']);
    expect(r.moved, isEmpty);
    expect(r.notMoved, ['b', 'c']);
  });

  test('partial success reported precisely', () async {
    final r = await make(returns: ['c', 'zzz']).moveToTrash(['b', 'c']);
    expect(r.moved, {'c'});
    expect(r.notMoved, ['b']);
  });

  test('refuses on Android below 11 (no trash there)', () async {
    final calls = <String>[];
    expect(() => make(sdk: 29, calls: calls).moveToTrash(['b']), throwsUnsupportedError);
    expect(calls, isEmpty);
  });

  test('uses the right platform path', () async {
    final calls = <String>[];
    await make(calls: calls).moveToTrash(['x']);
    await make(android: false, calls: calls).moveToTrash(['x']);
    expect(calls, ['android', 'ios']);
  });

  test('only safe_trash.dart may touch the photo editor (delete APIs)', () {
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart') || f.path.endsWith('platform/safe_trash.dart')) continue;
      final src = f.readAsStringSync();
      if (src.contains('PhotoManager.editor') || src.contains('deleteWithIds(') || src.contains('.editor.')) {
        offenders.add(f.path);
      }
    }
    expect(offenders, isEmpty);
    final safe = File('lib/platform/safe_trash.dart').readAsStringSync();
    // Android must never use the permanent delete call.
    final androidPart = safe.substring(safe.indexOf('androidMoveToTrash:'), safe.indexOf('iosMoveToRecentlyDeleted:'));
    expect(androidPart.contains('deleteWithIds'), isFalse);
    expect(androidPart.contains('moveToTrash'), isTrue);
  });
}
