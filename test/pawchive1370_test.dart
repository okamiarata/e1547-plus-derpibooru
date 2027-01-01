import 'dart:io';
import 'package:e1547/post/data/pawchive.dart';
import 'package:flutter_test/flutter_test.dart';
void main(){
 test('§1370 noteRateLimited arms once, Retry-After clamped',(){
  final g=PawchiveProfileGate(); final t=DateTime(2027);
  expect(g.noteRateLimited(retryAfter:const Duration(seconds:2),now:t),isTrue);
  expect(g.tryAcquire('patreon/1',now:t.add(const Duration(seconds:29))),isFalse);
  expect(g.noteRateLimited(now:t),isFalse);
  expect(g.tryAcquire('patreon/1',now:t.add(const Duration(minutes:6))),isTrue);
  expect(pawchiveRetryAfter('45'),const Duration(seconds:45));
  expect(pawchiveRetryAfter('x'),isNull);
 });
 test('§1370 shared gate, serial profiles, batched feed',(){
  final c=File('lib/post/data/client.dart').readAsStringSync();
  final pool=File('lib/pool/data/client.dart').readAsStringSync();
  expect(c,contains('pawchiveProfileGate.noteRateLimited'));
  expect(pool,contains('pawchiveProfileGate.noteRateLimited'));
  expect(c,contains('wanted.skip(i).take(1)'));
  expect(c,contains('creators.skip(i).take(4)'));
  expect(c,contains('if (pawchiveProfileGate.rateLimited) break;'));
 });
}
