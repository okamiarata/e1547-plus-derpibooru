import 'package:e1547/app/app.dart';
import 'package:flutter/material.dart';

/// §609: a detached tab window launches this same
/// executable with --fluffyhoofs-tab <mode> <identity>
/// <route>; --new-window (desktop action, §608) opens a
/// plain new FluffyHoofs window. Args are parsed once
/// here and applied when Settings is created.
void main(List<String> args) {
  DetachedTabArgs.parse(args);
  runApp(const App());
}
