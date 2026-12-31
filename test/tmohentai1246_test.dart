import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';
const _cards='<html><head><meta property="og:title" content="TMOHentai"></head><body><a href="/library/comic/1/wolf" title="Wolf"><img src="https://tmohentai.app/u/w.jpg" alt="Wolf"></a></body></html>';
void main(){
 tearDown((){websiteDocumentReader=null;websitePageScriptRunner=null;});
 test('§1246 login shell never usable',(){
  expect(tmoHentaiHtmlUsable('<title>tmohentai</title><input type="password">'),isFalse);
  expect(tmoHentaiReadScript,contains('/library/'));
  expect(tmoHentaiReadScript,contains('favoritos'));
 });
 test('§1246 reader login falls to seeded script runner',()async{
  websiteDocumentReader=({required host,required url,seedCookies=const{},seedWebStorage=const{}})async=>'<input type="password"> tmohentai';
  Map<String,String>? seeded;
  websitePageScriptRunner=({required pageUrl,required script,waitForLoad=false,seedCookies=const{},seedWebStorage=const{}})async{seeded=seedCookies;return jsonEncode({'outcome':'ok','html':_cards});};
  final dio=Dio()..interceptors.add(InterceptorsWrapper(onRequest:(o,h)=>h.reject(DioException(requestOptions:o,response:Response(requestOptions:o,statusCode:404)))));
  final posts=await tmoHentaiSearch(dio,tags:'fav:me',sessionHeaders:const{'cookie':'session=abc'});
  expect(posts.single.isFavorited,isTrue);
  expect(seeded,containsPair('session','abc'));
 });

 test('§1246 log: /favoritos 404 falls to nav-served link',()async{
  expect(tmoHentaiReadScript,contains('not-found'));
  expect(tmoHentaiFavoritesNavScript,contains('mis favoritos'));
  expect(tmoHentaiFavoritesNavScript,contains("credentials: 'include'"));
  websiteDocumentReader=null;
  var calls=0;
  websitePageScriptRunner=({required pageUrl,required script,waitForLoad=false,seedCookies=const{},seedWebStorage=const{}})async{
   calls++;
   if(script==tmoHentaiFavoritesNavScript){
    expect(pageUrl,contains('tmohentai'));
    return jsonEncode({'outcome':'ok','html':_cards});
   }
   return jsonEncode({'outcome':'not-found','html':'<h1>404</h1>'});
  };
  final dio=Dio()..interceptors.add(InterceptorsWrapper(onRequest:(o,h)=>h.reject(DioException(requestOptions:o,response:Response(requestOptions:o,statusCode:404)))));
  final posts=await tmoHentaiSearch(dio,tags:'fav:me',sessionHeaders:const{'cookie':'session=abc'});
  expect(posts.single.isFavorited,isTrue);
  expect(calls,greaterThanOrEqualTo(1)); // §1309 nav-first
 });
}
