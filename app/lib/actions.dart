import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_state.dart';

/// Result of trying to run a supported action (FR-03).
class ActionResult {
  final bool ok;
  final String message;
  const ActionResult(this.ok, this.message);
}

class Native {
  static const _ch = MethodChannel('voicemate/native');

  static Future<List<Map<String, String>>> listApps() async {
    final r = await _ch.invokeMethod<List<dynamic>>('listApps') ?? [];
    return r.map((e) => Map<String, String>.from(e as Map)).toList();
  }

  static Future<bool> launchApp(String pkg) async =>
      await _ch.invokeMethod<bool>('launchApp', {'package': pkg}) ?? false;

  static Future<Map<String, String>?> findContact(String name) async {
    final r = await _ch.invokeMethod<Map<dynamic, dynamic>>('findContact', {'name': name});
    return r == null ? null : Map<String, String>.from(r);
  }

  static Future<bool> startCall(String number) async =>
      await _ch.invokeMethod<bool>('startCall', {'number': number}) ?? false;
}

final _fillerStart = RegExp(r'^(?:(?:please|can you|could you|will you|hey voicemate|voicemate)\s+)+');
final _digits = RegExp(r'^[\d\s+\-]{3,}$');

String _clean(String t) => t
    .toLowerCase()
    .replaceAll(RegExp(r"[^a-z0-9\s+\-']"), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Removes the trigger phrase; if the phrase is not recognised (e.g. after a user
/// correction into this intent) the first word is dropped instead.
String _afterTrigger(String text, RegExp trigger) {
  var t = _clean(text).replaceFirst(_fillerStart, '');
  final m = trigger.firstMatch(t);
  if (m != null) return t.substring(m.end).trim();
  final i = t.indexOf(' ');
  return i < 0 ? '' : t.substring(i + 1).trim();
}

String _dropArticles(String t) =>
    t.replaceFirst(RegExp(r'^(?:the|my|a|an)\s+'), '').replaceFirst(RegExp(r'\s+(?:now|please)$'), '').trim();

Future<ActionResult> executeIntent(String intent, String text) async {
  try {
    switch (intent) {
      case 'open_app':
        return await _openApp(text);
      case 'call_contact':
        return await _call(text);
      case 'send_sms':
        return await _sms(text);
      case 'web_search':
        return await _search(text);
      case 'tell_time':
        return ActionResult(true, _timeText(DateTime.now()));
      case 'show_history':
        app.tab.value = 1;
        return const ActionResult(true, 'Showing your command history.');
    }
    return const ActionResult(false, 'This action is not supported yet.');
  } catch (e) {
    return ActionResult(false, 'Could not complete the action: $e');
  }
}

Future<ActionResult> _openApp(String text) async {
  var q = _afterTrigger(text, RegExp(r'^(?:go to|fire up|open up|open|launch|start|run)\s+'));
  q = _dropArticles(q).replaceFirst(RegExp(r'\s+(?:app|application)$'), '').trim();
  if (q.isEmpty) return const ActionResult(false, 'Which app should I open?');
  final apps = await Native.listApps();
  Map<String, String>? best;
  var bestScore = 0;
  for (final a in apps) {
    final label = a['label']!.toLowerCase();
    var s = 0;
    if (label == q) {
      s = 4;
    } else if (label.startsWith(q)) {
      s = 3;
    } else if (label.contains(q)) {
      s = 2;
    } else if (q.contains(label) && label.length > 2) {
      s = 1;
    }
    if (s > bestScore) {
      bestScore = s;
      best = a;
    }
  }
  if (best == null) return ActionResult(false, 'I could not find an app called "$q".');
  final ok = await Native.launchApp(best['package']!);
  return ok
      ? ActionResult(true, 'Opened ${best['label']}.')
      : ActionResult(false, 'Could not open ${best['label']}.');
}

Future<String?> _resolveNumber(String who) async {
  if (_digits.hasMatch(who)) return who.replaceAll(RegExp(r'[\s\-]'), '');
  final st = await Permission.contacts.request();
  if (!st.isGranted) return null;
  final c = await Native.findContact(who);
  return c?['number'];
}

Future<ActionResult> _call(String text) async {
  var who = _afterTrigger(
      text,
      RegExp(r'^(?:make a call to|give a call to|start a call with|call up|call|phone|dial|ring)\s+'));
  who = _dropArticles(who).replaceFirst(RegExp(r'^(?:number)\s+'), '').trim();
  if (who.isEmpty) return const ActionResult(false, 'Whom should I call?');
  await Permission.phone.request(); // direct call if granted, otherwise the dialer opens
  final number = await _resolveNumber(who);
  if (number == null) {
    return ActionResult(false, 'No contact "$who" found (or contacts permission denied).');
  }
  final ok = await Native.startCall(number);
  return ok ? ActionResult(true, 'Calling $who ($number).') : const ActionResult(false, 'Could not start the call.');
}

Future<ActionResult> _sms(String text) async {
  var rest = _afterTrigger(
      text,
      RegExp(r'^(?:(?:send|write|compose)\s+(?:an?\s+)?)?(?:text message|text|sms|message)\s+(?:to\s+)?'));
  if (rest.startsWith('to ')) rest = rest.substring(3);
  rest = rest.replaceFirst(RegExp(r'^(?:my|the)\s+'), '');
  if (rest.isEmpty) return const ActionResult(false, 'Whom should I message?');
  String who;
  String body = '';
  final split = RegExp(r'\s+(?:saying|say|says|that)\s+').firstMatch(rest);
  if (split != null) {
    who = rest.substring(0, split.start).trim();
    body = rest.substring(split.end).trim();
  } else {
    final i = rest.indexOf(' ');
    who = i < 0 ? rest : rest.substring(0, i);
    body = i < 0 ? '' : rest.substring(i + 1).trim();
  }
  who = who.replaceFirst(RegExp(r'^(?:my|the)\s+'), '');
  final number = await _resolveNumber(who);
  if (number == null) {
    return ActionResult(false, 'No contact "$who" found (or contacts permission denied).');
  }
  final uri = Uri(scheme: 'sms', path: number, queryParameters: body.isEmpty ? null : {'body': body});
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  return ok
      ? ActionResult(true, 'Message to $who is ready in your SMS app${body.isEmpty ? '' : ': "$body"'}. Press send there.')
      : const ActionResult(false, 'Could not open the SMS app.');
}

Future<ActionResult> _search(String text) async {
  final q = _afterTrigger(
      text,
      RegExp(r'^(?:search the web for|search for|web search|search|google|look up|look for|find)\s+'));
  if (q.isEmpty) return const ActionResult(false, 'What should I search for?');
  final ok = await launchUrl(Uri.https('www.google.com', '/search', {'q': q}),
      mode: LaunchMode.externalApplication);
  return ok ? ActionResult(true, 'Searching for "$q".') : const ActionResult(false, 'Could not open the browser.');
}

String _timeText(DateTime d) {
  const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  const months = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July',
    'August', 'September', 'October', 'November', 'December'
  ];
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  final ap = d.hour >= 12 ? 'PM' : 'AM';
  return "It's $h:$m $ap, ${days[d.weekday - 1]} ${d.day} ${months[d.month - 1]} ${d.year}.";
}
