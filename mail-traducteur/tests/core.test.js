'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const core = require('../Resources/mailtrad-core.js');

const to64 = value => Buffer.from(value, typeof value === 'string' ? 'utf8' : undefined).toString('base64');
const from64 = value => Buffer.from(value, 'base64').toString('utf8');
const htmlMessage = (html, extra = '') => 'From: Example <sender@example.test>\r\nTo: You <you@example.test>\r\nSubject: =?UTF-8?Q?Weekly_update?=\r\nMIME-Version: 1.0\r\nContent-Type: text/html; charset=UTF-8\r\nContent-Transfer-Encoding: 8bit\r\n' + extra + '\r\n' + html;
const dictionary = { 'Hello':'Bonjour', 'world':'monde', 'Read more':'En savoir plus', 'Weekly update':'Mise à jour hebdomadaire', 'Your order is ready.':'Votre commande est prête.', 'Please visit our store.':'Veuillez visiter notre boutique.', 'Thanks for your order!':'Merci pour votre commande !', 'Order details':'Détails de la commande', 'A & B':'A et B' };
const translate = result => Object.fromEntries(result.segments.filter(s => dictionary[s.text]).map(s => [s.id, dictionary[s.text]]));
const decodeQP = value => value.replace(/=\r?\n/g, '').replace(/=([0-9A-F]{2})/gi, (_, hex) => String.fromCharCode(parseInt(hex, 16)));

function body(message) {
  const parts = message.split(/\r?\n\r?\n/);
  const headers = parts.shift();
  const raw = parts.join('\r\n\r\n');
  return /Content-Transfer-Encoding:\s*base64/i.test(headers) ? Buffer.from(raw.replace(/\s/g, ''), 'base64').toString('utf8') : raw;
}

function multipart() {
  const image = Buffer.from([0, 255, 1, 2, 3, 128, 13, 10, 42]);
  return [
    'From: Store <store@example.test>', 'To: You <you@example.test>', 'Subject: Weekly update', 'MIME-Version: 1.0',
    'Content-Type: multipart/mixed; boundary="outer"', '', 'preamble untouched', '--outer',
    'Content-Type: multipart/alternative; boundary=alternative', '', '--alternative',
    'Content-Type: text/plain; charset=UTF-8', 'Content-Transfer-Encoding: 7bit', '', 'Hello', '--alternative',
    'Content-Type: multipart/related; boundary="related"', '', '--related',
    'Content-Type: text/html; charset=UTF-8', 'Content-Transfer-Encoding: quoted-printable', '',
    '<table style="width:100%"><tr><td><h1>Your order is ready.</h1><p><a href="https://example.test/order?x=1&amp;y=2">Read more</a></p><img src="cid:logo" width="42" alt="Logo"></td></tr></table>', '--related',
    'Content-Type: image/png', 'Content-ID: <logo>', 'Content-Disposition: inline; filename="logo.png"', 'Content-Transfer-Encoding: base64', '', image.toString('base64'), '--related--', '--alternative--', '--outer',
    'Content-Type: application/pdf; name="invoice.pdf"', 'Content-Disposition: attachment; filename="invoice.pdf"', 'Content-Transfer-Encoding: base64', '', 'AAEC/w0K', '--outer--', 'epilogue untouched', ''
  ].join('\r\n');
}

test('HTML keeps structure, styles, links, attributes, whitespace and entities', () => {
  const html = '<!doctype html><html lang="en"><head><style>.x{color:red}</style></head><body><table style="width:100%"><tr><td><p data-x="1">  Hello <strong>world</strong>!&nbsp;</p><a href="https://example.test/?a=1&amp;b=2" style="color:red">Read more</a><img src="cid:logo" alt="Logo"></td></tr></table></body></html>';
  const raw = htmlMessage(html), analysis = core.analyze(to64(raw));
  assert.equal(analysis.hint, 'en');
  assert.deepEqual(analysis.segments.map(s => s.text), ['Hello', 'world', 'Read more', 'Weekly update']);
  const output = from64(core.render(to64(raw), translate(analysis)));
  const rendered = body(output);
  assert.match(rendered, /<style>\.x\{color:red\}<\/style>/);
  assert.match(rendered, /<table style="width:100%"><tr><td>/);
  assert.match(rendered, /<p data-x="1">  Bonjour <strong>monde<\/strong>!&nbsp;<\/p>/);
  assert.match(rendered, /<a href="https:\/\/example\.test\/\?a=1&amp;b=2" style="color:red">En savoir plus<\/a>/);
  assert.match(rendered, /<img src="cid:logo" alt="Logo">/);
  assert.match(output, /Subject: =\?UTF-8\?B\?/);
});

test('scripts, styles, code, translate=no, notranslate, comments and URL-only text are not translated', () => {
  const html = '<html><head><title>Hello</title><style>Hello</style></head><body><!-- Hello --><script>Hello</script><pre><code>Hello</code></pre><span translate="no">Hello</span><span class="other notranslate">Hello</span><a href="https://example.test">https://example.test</a><p>Hello</p></body></html>';
  const raw = htmlMessage(html), analysis = core.analyze(to64(raw));
  assert.deepEqual(analysis.segments.filter(s => s.kind === 'html').map(s => s.text), ['Hello']);
  const output = body(from64(core.render(to64(raw), translate(analysis))));
  assert.match(output, /<script>Hello<\/script>/);
  assert.match(output, /<code>Hello<\/code>/);
  assert.match(output, /<!-- Hello -->/);
  assert.match(output, /<span translate="no">Hello<\/span>/);
  assert.match(output, /https:\/\/example\.test/);
  assert.match(output, /<p>Bonjour<\/p>/);
});

test('multipart alternatives, related CID images, binary attachments and preambles are byte-preserved', () => {
  const raw = multipart(), analysis = core.analyze(to64(raw));
  assert.deepEqual(analysis.segments.map(s => s.text), ['Hello', 'Your order is ready.', 'Read more', 'Weekly update']);
  const output = from64(core.render(to64(raw), translate(analysis)));
  assert.match(output, /preamble untouched/);
  assert.match(output, /epilogue untouched/);
  assert.match(output, /Content-ID: <logo>\r\nContent-Disposition: inline; filename="logo.png"\r\nContent-Transfer-Encoding: base64\r\n\r\nAP8BAgOADQoq/);
  assert.match(output, /Content-Disposition: attachment; filename="invoice.pdf"\r\nContent-Transfer-Encoding: base64\r\n\r\nAAEC\/w0K/);
  const rendered = Buffer.from(decodeQP(output), 'latin1').toString('utf8');
  assert.match(rendered, /<img src="cid:logo" width="42" alt="Logo">/);
  assert.match(rendered, /<h1>Votre commande est prête\.<\/h1>/);
  assert.match(rendered, /<a href="https:\/\/example\.test\/order\?x=1&amp;y=2">En savoir plus<\/a>/);
  assert.match(output, /Content-Type: text\/plain; charset=UTF-8\r\nContent-Transfer-Encoding: base64\r\n\r\nQm9uam91cg==/);
});

test('quoted-printable and ISO-8859-1 text decodes and translates without corrupting accents', () => {
  const raw = 'Content-Type: text/html; charset=iso-8859-1\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\n<p>caf=E9 &amp; Hello</p>';
  const analysis = core.analyze(to64(raw));
  assert.equal(analysis.segments[0].text, 'café & Hello');
  const output = from64(core.render(to64(raw), { [analysis.segments[0].id]:'café et Bonjour' }));
  assert.match(output, /charset=UTF-8/);
  assert.match(output, /Content-Transfer-Encoding: quoted-printable/);
  assert.match(output, /caf=C3=A9 et Bonjour/);
});

test('plain text keeps line endings, quotes, indentation and list markers', () => {
  const raw = 'Content-Type: text/plain; charset=UTF-8\r\nContent-Transfer-Encoding: 7bit\r\n\r\n  Hello  \r\n> Hello\r\n- Read more\r\n\r\nhttps://example.test';
  const analysis = core.analyze(to64(raw));
  assert.deepEqual(analysis.segments.map(s => s.text), ['Hello', 'Hello', 'Read more']);
  const output = from64(core.render(to64(raw), translate(analysis)));
  assert.equal(body(output), '  Bonjour  \r\n> Bonjour\r\n- En savoir plus\r\n\r\nhttps://example.test');
});

test('a no-op returns the exact input, including headers and transfer encoding', () => {
  const raw = multipart();
  const encoded = to64(raw);
  assert.equal(core.render(encoded, {}), encoded);
  const analysis = core.analyze(encoded);
  const same = Object.fromEntries(analysis.segments.map(s => [s.id, s.text]));
  assert.equal(core.render(encoded, same), encoded);
});

test('signed and encrypted messages are never altered', () => {
  for (const type of ['multipart/signed; boundary=x; protocol="application/pkcs7-signature"', 'multipart/encrypted; boundary=x', 'application/pkcs7-mime', 'application/pgp-encrypted']) {
    const raw = 'Content-Type: ' + type + '\r\n\r\nHello';
    const analysis = core.analyze(to64(raw));
    if (type.startsWith('multipart/')) {
      const complete = raw + '\r\n--x\r\nContent-Type: text/plain\r\n\r\nHello\r\n--x--';
      assert.equal(core.analyze(to64(complete)).protected, true);
      assert.equal(core.render(to64(complete), { 'b0-p0':'Bonjour' }), to64(complete));
    } else {
      assert.equal(analysis.protected, true);
      assert.equal(core.render(to64(raw), { 'b0-p0':'Bonjour' }), to64(raw));
    }
  }
});

test('invalid MIME, missing boundaries and unsupported charsets fail closed', () => {
  assert.equal(core.analyze(to64('not a MIME message')).reason, 'mime');
  assert.equal(core.analyze(to64('Content-Type: multipart/mixed; boundary=x\r\n\r\n--x\r\nContent-Type: text/plain\r\n\r\nHello')).reason, 'mime');
  const raw = 'Content-Type: text/plain; charset=x-unknown\r\n\r\nHello';
  assert.deepEqual(core.analyze(to64(raw)).segments, []);
  assert.equal(core.analyze(to64(raw)).reason, 'encoding');
  assert.equal(core.render(to64(raw), { 'b0-p0':'Bonjour' }), to64(raw));
  const withSubject = 'Subject: Weekly update\r\n' + raw;
  assert.equal(core.analyze(to64(withSubject)).reason, 'encoding');
  assert.deepEqual(core.analyze(to64(withSubject)).segments, []);
});

test('unknown HTML entities are preserved without translating the surrounding node', () => {
  const raw = htmlMessage('<p>Hello &unknown;</p><p>Read more</p>');
  const analysis = core.analyze(to64(raw));
  assert.deepEqual(analysis.segments.filter(s => s.kind === 'html').map(s => s.text), ['Read more']);
});

test('subject decoding and option to leave it untouched', () => {
  const raw = htmlMessage('<p>Hello</p>');
  assert.equal(core.analyze(to64(raw), { subject:false }).segments.some(s => s.id === 'subject'), false);
  const analysis = core.analyze(to64(raw));
  assert.equal(analysis.subject, 'Weekly update');
  assert.match(from64(core.render(to64(raw), { subject:'Mise à jour hebdomadaire' })), /Subject: =\?UTF-8\?B\?/);
});

test('the Gmail-like control strip is outside the email body and never translated', () => {
  const raw = htmlMessage('<html><body style="margin:0"><p>Hello</p></body></html>');
  const key = 'a'.repeat(64), variant = 'fr-subject';
  const options = { key, variant, targetLabel:'français', original:false };
  const controlled = core.controls(to64(raw), options);
  const rendered = body(from64(controlled));
  assert.match(rendered, /<body style="margin:0"><!--mailtrad:start--><div id="mailtrad-controls"/);
  assert.match(rendered, /Traduit en français/);
  assert.match(rendered, /Afficher l.original/);
  assert.match(rendered, /mailtrad:\/\/toggle\?key=aaaaaaaa/);
  assert.match(rendered, /<p>Hello<\/p>/);
  assert.equal(core.analyze(controlled).segments.some(s => s.text.includes('Traduit')), false);
  const restored = body(from64(core.controls(controlled, { ...options, original:true })));
  assert.match(restored, /Original affiché/);
  assert.match(restored, /Afficher la traduction/);
  assert.equal((restored.match(/mailtrad:start/g) || []).length, 1);
});

test('multipart boundaries ending in hyphens and empty part headers are parsed safely', () => {
  const raw = 'Content-Type: multipart/mixed; boundary="abc--"\r\n\r\n--abc--\r\n\r\nHello\r\n--abc----\r\n';
  const analysis = core.analyze(to64(raw));
  assert.deepEqual(analysis.segments.map(s => s.text), ['Hello']);
  const rendered = from64(core.render(to64(raw), { [analysis.segments[0].id]:'Bonjour' }));
  assert.match(rendered, /Qm9uam91cg==/);
  assert.match(rendered, /--abc--\r\nContent-(?:Type|Transfer-Encoding):[^\r\n]+\r\nContent-(?:Type|Transfer-Encoding):[^\r\n]+\r\n\r\nQm9uam91cg==/);
});

test('stale content lengths and checksums are removed without touching the body', () => {
  const raw = 'Content-Type: text/html; charset=UTF-8\r\nContent-Length: 12\r\nContent-MD5: stale\r\n\r\n<p>Hello</p>';
  const analysis = core.analyze(to64(raw));
  const rendered = from64(core.render(to64(raw), translate(analysis)));
  assert.doesNotMatch(rendered, /Content-(?:Length|MD5):/i);
  assert.match(body(rendered), /<p>Bonjour<\/p>/);
});

test('inline PGP armor and invalid multipart are not translated', () => {
  const pgp = 'Subject: Weekly update\r\nContent-Type: text/plain\r\n\r\n-----BEGIN PGP SIGNED MESSAGE-----\r\nHello';
  assert.equal(core.analyze(to64(pgp)).protected, true);
  assert.deepEqual(core.analyze(to64(pgp)).segments, []);
  assert.equal(core.analyze(to64('Content-Type: multipart/mixed\r\n\r\nHello')).reason, 'mime');
});

test('base64 and UTF-8 preserve emoji and arbitrary binary bytes', () => {
  const value = 'Français 😀 — 你好';
  const binary = core._internal.utf8Encode(value);
  assert.equal(core._internal.utf8Decode(binary, true), value);
  assert.equal(core._internal.fromBase64(core._internal.toBase64(binary)), binary);
  assert.equal(core._internal.fromBase64(core._internal.toBase64('\x00\xff\x80\x01')), '\x00\xff\x80\x01');
});

test('long Unicode subjects fold encoded words without splitting UTF-8 characters', () => {
  const raw = 'Subject: Hello\r\nContent-Type: text/plain; charset=UTF-8\r\n\r\nHello';
  const subject = 'A'.repeat(44) + '😀é' + 'Français — 你好 '.repeat(9);
  const output = from64(core.render(to64(raw), { subject }));
  const words = [...output.matchAll(/=\?UTF-8\?B\?([^?]+)\?=/g)].map(match => match[1]);
  assert.ok(words.length > 2);
  for (const word of words) {
    assert.ok(word.length <= 60);
    assert.doesNotMatch(Buffer.from(word, 'base64').toString('utf8'), /\ufffd/);
  }
  assert.equal(core.analyze(to64(output)).subject, subject.trim());
  assert.match(output, /\r\n /);
});

test('RFC 2231 multipart boundaries and attachment filenames are decoded', () => {
  const raw = [
    "Content-Type: multipart/mixed; boundary*0*=utf-8''ex; boundary*1*=ample", '', '--example',
    "Content-Type: text/plain; charset=UTF-8", "Content-Disposition: inline; filename*0*=utf-8''not; filename*1*=e.txt", '', 'Hello', '--example',
    'Content-Type: text/plain; charset=UTF-8', '', 'Read more', '--example--', ''
  ].join('\r\n');
  const analysis = core.analyze(to64(raw));
  assert.deepEqual(analysis.segments.map(s => s.text), ['Read more']);
  const output = from64(core.render(to64(raw), translate(analysis)));
  assert.match(output, /Hello/);
  assert.equal(core.analyze(to64(output)).segments[0].text, 'En savoir plus');
});

test('duplicate MIME headers and closing-only boundaries are rejected', () => {
  for (const raw of [
    'Content-Type: text/plain\r\nContent-Type: text/html\r\n\r\nHello',
    'Content-Type: multipart/mixed; boundary=x\r\n\r\n--x--\r\n',
    'Content-Type: multipart/mixed; boundary="bad\r\nvalue"\r\n\r\nHello'
  ]) {
    const encoded = to64(raw);
    assert.equal(core.analyze(encoded).reason, 'mime');
    assert.equal(core.render(encoded, { 'b0-p0':'Bonjour' }), encoded);
  }
});

test('quoted-printable wraps within 76 bytes without changing whitespace', () => {
  const raw = 'Content-Type: text/plain; charset=UTF-8\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\nHello';
  const translated = 'A'.repeat(71) + '  ' + 'B'.repeat(100) + '  ' + 'C'.repeat(80);
  const output = from64(core.render(to64(raw), { 'b0-p0':translated }));
  const encoded = body(output);
  assert.ok(encoded.split('\r\n').every(line => line.length <= 76));
  assert.equal(decodeQP(encoded), translated);
  assert.match(encoded, /=\r\n/);
});

test('invalid UTF-16 surrogates are rejected instead of being translated', () => {
  assert.equal(core._internal.charsetDecode('\xd8\x00', 'utf-16be'), null);
  assert.equal(core._internal.charsetDecode('\x00\xd8', 'utf-16le'), null);
  assert.equal(core._internal.charsetDecode('\xd8\x3d\xde\x00', 'utf-16be'), '😀');
});
