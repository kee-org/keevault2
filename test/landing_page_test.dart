// The first-visit page in web/index.html is read by people, search engines and AI agents without the app. These checks keep
// its facts in step across the places they are written (the page, its JSON-LD and web/llms.txt), its links working in
// the app, and the page within the content security policy.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/startup_link.dart';

void main() {
  final html = File('web/index.html').readAsStringSync();
  final llms = File('web/llms.txt').readAsStringSync();
  final landing = RegExp(r'<div id="kv-landing">([\s\S]*?)<!-- Loading screen').firstMatch(html)!.group(1)!;
  String text(String markup) => markup.replaceAll(RegExp(r'<[^>]+>'), ' ').replaceAll(RegExp(r'\s+'), ' ');

  Map<String, dynamic> jsonLd() =>
      json.decode(RegExp(r'<script type="application/ld\+json">([\s\S]*?)</script>').firstMatch(html)!.group(1)!)
          as Map<String, dynamic>;

  test('the price and trial agree on the page, in its JSON-LD and in llms.txt', () {
    expect(text(landing), contains('Try it free for 30 days then just £20 per year'));
    final offers = (jsonLd()['offers'] as List).cast<Map<String, dynamic>>();
    expect(offers.first['price'], '20.00');
    expect(offers.first['priceCurrency'], 'GBP');
    expect(offers.first['description'], '30 day free trial, then £20 per year');
    expect(llms, contains('30 day free trial, then £20 per year'));
    expect(offers.last['price'], '0');
    expect(text(landing), contains('Use for free on only this device'));
  });

  test('the page has one main heading, the same as Kee Vault 1', () {
    expect(RegExp('<h1').allMatches(html), hasLength(1));
    expect(landing, contains('<h1>Secure passwords, simply</h1>'));
    expect(llms, startsWith('# Kee Vault'));
  });

  test('every action is a link the app understands', () {
    final links = RegExp(r'href="(#[^"]*)"').allMatches(landing).map((m) => m.group(1)!).toSet();
    expect(links, {'#dest=register', '#dest=signin', '#dest=free'});
    for (final link in links) {
      expect(StartupLink.parse(link)?.destination, isNotNull, reason: link);
    }
    for (final link in RegExp(r'\(https://keevault\.pm/(#[^)]*)\)').allMatches(llms).map((m) => m.group(1)!)) {
      expect(StartupLink.parse(link)?.destination, isNotNull, reason: link);
    }
  });

  test('the temporary line for returning Kee Vault 1 users is next to Sign in and marked for removal', () {
    expect(text(landing), contains('Already use Kee Vault? Sign in with your usual email and password.'));
    final signIn = landing.indexOf('href="#dest=signin"');
    final line = landing.indexOf('Already use Kee Vault?');
    final marker = landing.indexOf('TEMPORARY');
    final free = landing.indexOf('href="#dest=free"');
    expect(signIn, isNonNegative);
    expect(marker, inInclusiveRange(signIn, line), reason: 'the comment comes straight before the line');
    expect(line, lessThan(free), reason: 'near Sign in, above the free option');
    expect(landing.substring(marker, line), contains('remove'));
    // The line is not a claim for search engines or agents to index
    expect(llms, isNot(contains('Already use Kee Vault?')));
    expect(jsonEncode(jsonLd()), isNot(contains('Already use')));
  });

  test('only scripts from the site itself, as the content security policy requires, and the mode is chosen first', () {
    expect(html, isNot(matches(RegExp(r'\son[a-z]+='))), reason: 'inline event handlers are blocked');
    final scripts = RegExp(r'<script([^>]*)>([\s\S]*?)</script>').allMatches(html).toList();
    for (final script in scripts) {
      final attributes = script.group(1)!;
      if (attributes.contains('application/ld+json')) continue;
      expect(attributes, contains('src="'), reason: 'inline scripts are blocked');
      expect(script.group(2)!.trim(), isEmpty);
    }
    final head = html.substring(0, html.indexOf('</head>'));
    expect(head, contains('<script src="landing_mode.js"></script>'), reason: 'synchronous, before the first paint');
  });
}
