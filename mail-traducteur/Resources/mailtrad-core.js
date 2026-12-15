/* MailTrad — MIME/HTML editing without serializing or rebuilding the sender's layout. */
(function (root) {
  'use strict';

  const VERSION = 1;
  const LIMIT = { bytes: 10 * 1024 * 1024, characters: 200000, segments: 1000 };
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  const voidTags = new Set('area base br col embed hr img input link meta param source track wbr'.split(' '));
  const rawTags = new Set(['script', 'style', 'textarea', 'title', 'xmp', 'iframe', 'noembed', 'noframes']);
  const skipTags = new Set(['head', 'script', 'style', 'title', 'textarea', 'xmp', 'iframe', 'noembed', 'noframes', 'noscript', 'template', 'svg', 'math', 'code', 'kbd', 'samp', 'var']);
  const entities = {
    amp:'&', lt:'<', gt:'>', quot:'"', apos:"'", nbsp:'\u00a0', ensp:'\u2002', emsp:'\u2003', thinsp:'\u2009',
    Tab:'\t', NewLine:'\n', ndash:'–', mdash:'—', hellip:'…', copy:'©', reg:'®', trade:'™', laquo:'«', raquo:'»',
    lsquo:'‘', rsquo:'’', ldquo:'“', rdquo:'”', sbquo:'‚', bdquo:'„', bull:'•', middot:'·', euro:'€', pound:'£', yen:'¥',
    cent:'¢', colon:':', sol:'/', bsol:'\\', lpar:'(', rpar:')', lbrack:'[', rbrack:']', lbrace:'{', rbrace:'}',
    excl:'!', quest:'?', num:'#', percnt:'%', plus:'+', equals:'=', commat:'@', lowbar:'_', hyphen:'‐', period:'.',
    comma:',', semi:';', ast:'*', vert:'|', tilde:'~', grave:'`', lrm:'\u200e', rlm:'\u200f', zwj:'\u200d', zwnj:'\u200c',
    Aacute:'Á', aacute:'á', Agrave:'À', agrave:'à', Acirc:'Â', acirc:'â', Atilde:'Ã', atilde:'ã', Auml:'Ä', auml:'ä',
    Eacute:'É', eacute:'é', Egrave:'È', egrave:'è', Ecirc:'Ê', ecirc:'ê', Euml:'Ë', euml:'ë', Iacute:'Í', iacute:'í',
    Igrave:'Ì', igrave:'ì', Icirc:'Î', icirc:'î', Iuml:'Ï', iuml:'ï', Oacute:'Ó', oacute:'ó', Ograve:'Ò', ograve:'ò',
    Ocirc:'Ô', ocirc:'ô', Otilde:'Õ', otilde:'õ', Ouml:'Ö', ouml:'ö', Uacute:'Ú', uacute:'ú', Ugrave:'Ù', ugrave:'ù',
    Ucirc:'Û', ucirc:'û', Uuml:'Ü', uuml:'ü', Yuml:'Ÿ', yuml:'ÿ', Ccedil:'Ç', ccedil:'ç', Ntilde:'Ñ', ntilde:'ñ',
    OElig:'Œ', oelig:'œ', AElig:'Æ', aelig:'æ', szlig:'ß', Scaron:'Š', scaron:'š', Zcaron:'Ž', zcaron:'ž',
    times:'×', divide:'÷', deg:'°', sup2:'²', sup3:'³', frac12:'½', frac14:'¼', frac34:'¾', plusmn:'±', le:'≤', ge:'≥',
    ne:'≠', minus:'−', fnof:'ƒ', not:'¬', para:'¶', sect:'§', micro:'µ', iexcl:'¡', iquest:'¿'
  };
  const cp1252 = {128:'€',130:'‚',131:'ƒ',132:'„',133:'…',134:'†',135:'‡',136:'ˆ',137:'‰',138:'Š',139:'‹',140:'Œ',142:'Ž',145:'‘',146:'’',147:'“',148:'”',149:'•',150:'–',151:'—',152:'˜',153:'™',154:'š',155:'›',156:'œ',158:'ž',159:'Ÿ'};

  function fromBase64(value) {
    const clean = String(value || '').replace(/[\t\n\r ]/g, '');
    if (!clean) return '';
    if (!/^[A-Za-z0-9+/]*={0,2}$/.test(clean) || clean.length % 4 === 1) throw new Error('Invalid base64');
    let result = '', bits = 0, count = 0;
    for (let i = 0; i < clean.length; i++) {
      const char = clean[i];
      if (char === '=') break;
      bits = (bits << 6) | alphabet.indexOf(char); count += 6;
      if (count >= 8) { count -= 8; result += String.fromCharCode((bits >>> count) & 255); bits &= (1 << count) - 1; }
    }
    return result;
  }

  function toBase64(value, width) {
    let result = '', bits = 0, count = 0;
    for (let i = 0; i < value.length; i++) {
      bits = (bits << 8) | value.charCodeAt(i); count += 8;
      while (count >= 6) { count -= 6; result += alphabet[(bits >>> count) & 63]; bits &= (1 << count) - 1; }
    }
    if (count) result += alphabet[(bits << (6 - count)) & 63];
    while (result.length % 4) result += '=';
    if (!width) return result;
    return result.match(new RegExp('.{1,' + width + '}', 'g'))?.join('\r\n') || '';
  }

  function utf8Decode(value, strict) {
    let output = '';
    for (let i = 0; i < value.length;) {
      const a = value.charCodeAt(i++);
      if (a < 128) { output += String.fromCharCode(a); continue; }
      let count, code, minimum;
      if (a >= 0xc2 && a <= 0xdf) { count = 1; code = a & 31; minimum = 128; }
      else if (a >= 0xe0 && a <= 0xef) { count = 2; code = a & 15; minimum = 2048; }
      else if (a >= 0xf0 && a <= 0xf4) { count = 3; code = a & 7; minimum = 65536; }
      else { if (strict) return null; output += '\ufffd'; continue; }
      let valid = true;
      for (let n = 0; n < count; n++) {
        if (i >= value.length) { valid = false; break; }
        const b = value.charCodeAt(i++);
        if ((b & 0xc0) !== 0x80) { valid = false; i--; break; }
        code = (code << 6) | (b & 63);
      }
      if (!valid || code < minimum || code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff)) {
        if (strict) return null;
        output += '\ufffd';
      } else output += String.fromCodePoint(code);
    }
    return output;
  }

  function utf8Encode(value) {
    let result = '';
    for (const char of value) {
      let n = char.codePointAt(0);
      if (n >= 0xd800 && n <= 0xdfff) n = 0xfffd;
      if (n < 128) result += String.fromCharCode(n);
      else if (n < 2048) result += String.fromCharCode(0xc0 | (n >> 6), 0x80 | (n & 63));
      else if (n < 65536) result += String.fromCharCode(0xe0 | (n >> 12), 0x80 | ((n >> 6) & 63), 0x80 | (n & 63));
      else result += String.fromCharCode(0xf0 | (n >> 18), 0x80 | ((n >> 12) & 63), 0x80 | ((n >> 6) & 63), 0x80 | (n & 63));
    }
    return result;
  }

  function charsetDecode(value, charset) {
    const name = String(charset || '').toLowerCase().replace(/[^a-z0-9]/g, '');
    if (!name || name === 'utf8' || name === 'unicode11utf8') {
      const utf = utf8Decode(value, true);
      if (utf !== null) return utf;
      return name ? null : charsetDecode(value, 'windows-1252');
    }
    if (name === 'usascii' || name === 'ascii') return /[^\x00-\x7f]/.test(value) ? null : value;
    if (['iso88591', 'latin1', 'isoir100', 'l1'].includes(name)) return value;
    if (['windows1252', 'cp1252', 'xcp1252', 'ibm1252'].includes(name)) {
      return value.replace(/[\x80-\x9f]/g, c => cp1252[c.charCodeAt(0)] || c);
    }
    if (name === 'iso885915' || name === 'latin9') {
      const map = {164:'€',166:'Š',168:'š',180:'Ž',184:'ž',188:'Œ',189:'œ',190:'Ÿ'};
      return value.replace(/[\x80-\xff]/g, c => map[c.charCodeAt(0)] || c);
    }
    if (name === 'utf16' || name === 'utf16le' || name === 'utf16be') {
      let little = name === 'utf16le';
      if (value.charCodeAt(0) === 0xfe && value.charCodeAt(1) === 0xff) { little = false; value = value.slice(2); }
      else if (value.charCodeAt(0) === 0xff && value.charCodeAt(1) === 0xfe) { little = true; value = value.slice(2); }
      if (value.length % 2) return null;
      let result = '';
      for (let i = 0; i < value.length; i += 2) {
        const n = little ? value.charCodeAt(i) | (value.charCodeAt(i + 1) << 8) : (value.charCodeAt(i) << 8) | value.charCodeAt(i + 1);
        if (n >= 0xd800 && n <= 0xdbff) {
          if (i + 3 >= value.length) return null;
          const low = little ? value.charCodeAt(i + 2) | (value.charCodeAt(i + 3) << 8) : (value.charCodeAt(i + 2) << 8) | value.charCodeAt(i + 3);
          if (low < 0xdc00 || low > 0xdfff) return null;
          result += String.fromCodePoint(0x10000 + ((n - 0xd800) << 10) + low - 0xdc00); i += 2;
        } else if (n >= 0xdc00 && n <= 0xdfff) return null;
        else result += String.fromCharCode(n);
      }
      return result;
    }
    return null;
  }

  function decodeQP(value) {
    return value.replace(/=\r?\n/g, '').replace(/=([0-9A-Fa-f]{2})/g, (_, hex) => String.fromCharCode(parseInt(hex, 16)));
  }

  function encodeQP(value, newline) {
    let result = '', line = '';
    const flush = (soft) => { result += line.replace(/[ \t]+$/, match => Array.from(match, c => '=' + c.charCodeAt(0).toString(16).toUpperCase()).join('')) + (soft ? '=' + newline : ''); line = ''; };
    for (let i = 0; i < value.length; i++) {
      const c = value[i], n = c.charCodeAt(0);
      if (c === '\r' && value[i + 1] === '\n') { flush(false); result += newline; i++; continue; }
      if (c === '\n' || c === '\r') { flush(false); result += newline; continue; }
      const whitespace = c === ' ' || c === '\t';
      const lineEnd = i + 1 === value.length || value[i + 1] === '\r' || value[i + 1] === '\n';
      const token = (n >= 33 && n <= 126 && c !== '=') || (whitespace && !lineEnd && line.length < 72) ? c : '=' + n.toString(16).toUpperCase().padStart(2, '0');
      if (line.length + token.length > 75) flush(true);
      line += token;
    }
    if (line) result += line.replace(/[ \t]+$/, match => Array.from(match, c => '=' + c.charCodeAt(0).toString(16).toUpperCase()).join(''));
    return result;
  }

  function transferDecode(value, encoding) {
    if (encoding === 'base64') return fromBase64(value);
    if (encoding === 'quoted-printable') return decodeQP(value);
    if (encoding && !['7bit', '8bit', 'binary'].includes(encoding)) return null;
    return value;
  }

  function decodeEntity(value) {
    if (value[1] === '#') {
      const hex = value[2]?.toLowerCase() === 'x';
      const n = parseInt(value.slice(hex ? 3 : 2, -1), hex ? 16 : 10);
      if (!Number.isFinite(n) || n < 1 || n > 0x10ffff || (n >= 0xd800 && n <= 0xdfff)) return value;
      return String.fromCodePoint(n);
    }
    const name = value.slice(1, -1);
    return Object.prototype.hasOwnProperty.call(entities, name) ? entities[name] : value;
  }

  function decodeEntities(value) { return value.replace(/&(?:#[0-9]+|#x[0-9a-f]+|[A-Za-z][A-Za-z0-9]+);/gi, decodeEntity); }
  function escapeHTML(value) { return value.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;'); }
  function hasText(value) { return /\p{L}/u.test(value); }
  function onlyToken(value) {
    const trimmed = value.trim();
    return /^(?:(?:https?:\/\/|mailto:|www\.)\S+|[\w.!#$%&'*+\/=?^`{|}~-]+@[\w.-]+\.[A-Za-z]{2,}|\{\{[^{}]+\}\}|\$\{[^{}]+\}|%[A-Z_]+%)$/i.test(trimmed) || (/^[A-Z0-9_-]{3,}$/.test(trimmed) && /\d/.test(trimmed));
  }

  function whitespaceParts(value) {
    const token = '(?:[\\s\\u00a0\\u2002\\u2003\\u2009]|&(?:nbsp|ensp|emsp|thinsp|Tab|NewLine|#160|#x0*a0|#8194|#8195|#8201);)';
    const re = new RegExp('^(' + token + '*)([\\s\\S]*?)(' + token + '*)$', 'i');
    const m = value.match(re);
    return m ? [m[1], m[2], m[3]] : ['', value, ''];
  }

  function translatedText(original, translated) {
    if (typeof translated !== 'string' || !translated.trim()) return original;
    const old = whitespaceParts(original), fresh = whitespaceParts(translated);
    if (decodeEntities(old[1]) === fresh[1]) return original;
    return old[0] + escapeHTML(fresh[1]) + old[2];
  }

  function headerValue(headers, name) {
    const field = headers.find(h => h.name.toLowerCase() === name.toLowerCase());
    return field ? field.value : '';
  }

  function parseParams(value) {
    const params = {}, extended = {};
    const re = /;\s*([A-Za-z0-9!#$%&'*+.^_`|~-]+)\s*=\s*(?:"((?:\\.|[^"\\])*)"|([^;\s]+))/g;
    let match;
    while ((match = re.exec(value))) {
      const name = match[1].toLowerCase(), raw = (match[2] ?? match[3]).replace(/\\(.)/g, '$1');
      const part = /^([^*]+)\*(?:(\d+)(\*)?)?$/.exec(name);
      if (part) {
        const key = part[1], index = Number(part[2] || 0);
        if (!extended[key]) extended[key] = {};
        extended[key][index] = { raw, encoded:!part[2] || !!part[3] };
      } else params[name] = raw;
    }
    for (const key of Object.keys(extended)) {
      const pieces = extended[key], indexes = Object.keys(pieces).map(Number).sort((a, b) => a - b);
      if (!indexes.length || indexes.some((index, position) => index !== position)) continue;
      let charset = '', value = '';
      for (const index of indexes) {
        const piece = pieces[index];
        if (index === 0 && piece.encoded) {
          const marker = /^([^']*)'[^']*'(.*)$/.exec(piece.raw);
          if (marker) { charset = marker[1]; piece.raw = marker[2]; }
        }
        value += piece.encoded ? piece.raw.replace(/%([0-9a-f]{2})/gi, (_, hex) => String.fromCharCode(parseInt(hex, 16))) : piece.raw;
      }
      if (charset) value = charsetDecode(value, charset) ?? value;
      params[key] = value;
    }
    return params;
  }

  function splitHeaders(raw, start, end) {
    const slice = raw.slice(start, end);
    const match = /\r?\n\r?\n/.exec(slice) || (/^(?:\r\n|\n)/.exec(slice));
    if (!match) return null;
    const separator = match.index + match[0].length;
    const headerEnd = start + match.index;
    const headerText = raw.slice(start, headerEnd);
    const fields = [];
    const lines = headerText.split(/(\r?\n)/);
    let offset = start, current = null;
    for (let i = 0; i < lines.length; i += 2) {
      const line = lines[i], newline = lines[i + 1] || '';
      const next = offset + line.length + newline.length;
      if (/^[ \t]/.test(line) && current) {
        current.value += ' ' + line.trim(); current.end = next; current.raw += newline + line;
      } else {
        const colon = line.indexOf(':');
        if (colon > 0 && /^[!-9;-~]+$/.test(line.slice(0, colon))) {
          current = { name:line.slice(0, colon), value:line.slice(colon + 1).trim(), start:offset, end:next, raw:line + newline };
          fields.push(current);
        } else current = null;
      }
      offset = next;
    }
    for (const field of fields) field.raw = raw.slice(field.start, field.end);
    return { headers:fields, headerEnd, bodyStart:start + separator, newline:match[0].startsWith('\r\n') ? '\r\n' : '\n' };
  }

  function boundaries(raw, start, end, boundary) {
    const result = [];
    let pos = start;
    while (pos <= end) {
      const next = raw.indexOf('\n', pos);
      const lineEnd = next < 0 || next >= end ? end : next;
      const rawLine = raw.slice(pos, lineEnd);
      const line = rawLine.endsWith('\r') ? rawLine.slice(0, -1) : rawLine;
      const trimmed = line.replace(/[ \t]+$/, '');
      if (trimmed === '--' + boundary || trimmed === '--' + boundary + '--') {
        result.push({ start:pos, end:lineEnd < end ? lineEnd + 1 : lineEnd, close:trimmed === '--' + boundary + '--' });
      }
      if (lineEnd >= end || next < 0) break;
      pos = lineEnd + 1;
    }
    return result;
  }

  function parsePart(raw, start, end, depth) {
    if (depth > 20) return null;
    const split = splitHeaders(raw, start, end);
    if (!split) return null;
    for (const name of ['Content-Type', 'Content-Transfer-Encoding', 'Content-Disposition']) {
      if (split.headers.filter(h => h.name.toLowerCase() === name.toLowerCase()).length > 1) return null;
    }
    const content = headerValue(split.headers, 'Content-Type');
    const type = (content.split(';', 1)[0].trim() || 'text/plain').toLowerCase();
    const params = parseParams(content);
    const dispositionValue = headerValue(split.headers, 'Content-Disposition');
    const disposition = dispositionValue.split(';', 1)[0].trim().toLowerCase();
    const dispositionParams = parseParams(dispositionValue);
    const transfer = headerValue(split.headers, 'Content-Transfer-Encoding').toLowerCase().trim();
    const part = { start, end, ...split, type, params, disposition, dispositionParams, transfer, children:[] };
    if (type.startsWith('multipart/')) {
      if (!params.boundary || params.boundary.length > 70 || /[\r\n]/.test(params.boundary)) return null;
      const markers = boundaries(raw, split.bodyStart, end, params.boundary);
      if (!markers.length || markers[0].close) return null;
      const closing = markers.findIndex(m => m.close);
      if (closing < 0) return null;
      for (let i = 0; i < closing; i++) {
        const current = markers[i], next = markers[i + 1];
        if (current.close) break;
        let childEnd = next.start;
        if (raw.slice(childEnd - 2, childEnd) === '\r\n') childEnd -= 2;
        else if (raw[childEnd - 1] === '\n') childEnd--;
        const child = parsePart(raw, current.end, childEnd, depth + 1);
        if (!child) return null;
        part.children.push(child);
      }
    }
    return part;
  }

  function protectedPart(part) {
    const type = part.type;
    return ['multipart/signed', 'multipart/encrypted', 'application/pkcs7-mime', 'application/x-pkcs7-mime', 'application/pkcs7-signature', 'application/x-pkcs7-signature', 'application/pgp-encrypted', 'application/pgp-signature'].includes(type) || type.startsWith('application/pgp-') || part.params.protocol?.toLowerCase().includes('signature') || part.children.some(protectedPart);
  }

  function rawHeaderText(value) { return utf8Decode(value, true) ?? charsetDecode(value, 'windows-1252') ?? value; }

  function headerText(value) {
    const unfolded = value.replace(/\r?\n[ \t]+/g, ' ');
    const re = /=\?([^?\s]+)\?([bq])\?([^?]*)\?=/gi;
    let match, last = 0, result = '', previousEncoded = false;
    while ((match = re.exec(unfolded))) {
      let gap = unfolded.slice(last, match.index);
      if (!previousEncoded || !/^\s*$/.test(gap)) result += rawHeaderText(gap);
      let bytes;
      if (match[2].toLowerCase() === 'b') bytes = fromBase64(match[3]);
      else bytes = decodeQP(match[3].replace(/_/g, ' '));
      result += charsetDecode(bytes, match[1]) ?? match[0];
      last = re.lastIndex; previousEncoded = true;
    }
    if (last < unfolded.length) result += rawHeaderText(unfolded.slice(last));
    return result || rawHeaderText(unfolded);
  }

  function subjectField(root) { return root.headers.find(h => h.name.toLowerCase() === 'subject'); }

  function decodePart(raw, part) {
    if (part.disposition === 'attachment' || part.dispositionParams.filename || part.params.name) return null;
    const transfer = transferDecode(raw.slice(part.bodyStart, part.end), part.transfer);
    if (transfer === null) return null;
    const decoded = charsetDecode(transfer, part.params.charset);
    return decoded;
  }

  function tagAt(value, start) {
    let quote = '', i = start + 1;
    for (; i < value.length; i++) {
      const c = value[i];
      if (quote) { if (c === quote) quote = ''; }
      else if (c === '"' || c === "'") quote = c;
      else if (c === '>') return i + 1;
    }
    return value.length;
  }

  function attrs(raw) {
    const out = {}, re = /([^\s=/>]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+)))?/g;
    let m;
    while ((m = re.exec(raw))) out[m[1].toLowerCase()] = decodeEntities(m[2] ?? m[3] ?? m[4] ?? '');
    return out;
  }

  function htmlText(value, prefix) {
    const segments = [], stack = [];
    let pos = 0, hint = '', index = 0;
    const skipped = () => stack.some(s => s.skip);
    while (pos < value.length) {
      let open = value.indexOf('<', pos);
      if (open < 0) open = value.length;
      if (open > pos) {
        const raw = value.slice(pos, open);
        if (!skipped()) {
          const parts = whitespaceParts(raw), text = decodeEntities(parts[1]);
          if (hasText(text) && !onlyToken(text) && !/&[A-Za-z][A-Za-z0-9]+;/.test(parts[1].replace(/&(?:[A-Za-z][A-Za-z0-9]+);/g, token => Object.prototype.hasOwnProperty.call(entities, token.slice(1, -1)) ? '' : token))) {
            segments.push({ id:prefix + '-h' + index++, kind:'html', text, start:pos, end:open, raw });
          }
        }
      }
      if (open >= value.length) break;
      if (value.startsWith('<!--', open)) { const end = value.indexOf('-->', open + 4); pos = end < 0 ? value.length : end + 3; continue; }
      if (value.startsWith('<![CDATA[', open)) { const end = value.indexOf(']]>', open + 9); pos = end < 0 ? value.length : end + 3; continue; }
      if (value.startsWith('<!', open) || value.startsWith('<?', open)) { pos = tagAt(value, open); continue; }
      const end = tagAt(value, open), tag = value.slice(open, end);
      const match = /^<\s*(\/?)\s*([A-Za-z][A-Za-z0-9:-]*)/.exec(tag);
      if (!match) { pos = end; continue; }
      const closing = !!match[1], name = match[2].toLowerCase();
      if (closing) {
        for (let i = stack.length - 1; i >= 0; i--) if (stack[i].name === name) { stack.length = i; break; }
      } else {
        const attributes = attrs(tag.slice(match[0].length));
        if (!hint && attributes.lang && (name === 'html' || name === 'body')) hint = attributes.lang;
        const style = (attributes.style || '').toLowerCase().replace(/\s/g, '');
        const skip = skipTags.has(name) || attributes.translate?.toLowerCase() === 'no' || (attributes.class || '').split(/\s+/).includes('notranslate') || attributes.id === 'mailtrad-controls' || Object.prototype.hasOwnProperty.call(attributes, 'hidden') || attributes['aria-hidden']?.toLowerCase() === 'true' || style.includes('display:none') || style.includes('visibility:hidden');
        if (rawTags.has(name)) {
          const close = new RegExp('<\\s*/\\s*' + name.replace(/[-:]/g, '\\$&') + '\\s*>', 'i').exec(value.slice(end));
          if (close) { pos = end + close.index + close[0].length; continue; }
          pos = value.length; continue;
        }
        if (!voidTags.has(name) && !/\/\s*>$/.test(tag)) stack.push({ name, skip });
      }
      pos = end;
    }
    return { segments, hint };
  }

  function plainText(value, prefix) {
    const segments = [];
    const re = /[^\r\n]+/g;
    let match, index = 0;
    while ((match = re.exec(value))) {
      const raw = match[0];
      const prefixMatch = /^([ \t]*(?:(?:>[ \t]?)+)?(?:[-*•]\s+|\d+[.)]\s+)?)([\s\S]*?)([ \t]*)$/.exec(raw);
      if (!prefixMatch) continue;
      const text = prefixMatch[2];
      if (!hasText(text) || onlyToken(text)) continue;
      segments.push({ id:prefix + '-p' + index++, kind:'plain', text, start:match.index, end:re.lastIndex, raw, leading:prefixMatch[1], trailing:prefixMatch[3] });
    }
    return segments;
  }

  function bodyParts(part, result) {
    if (part.disposition === 'attachment' || part.dispositionParams.filename || part.params.name) return;
    if (part.type.startsWith('multipart/')) { for (const child of part.children) bodyParts(child, result); return; }
    if (part.type === 'text/html' || part.type === 'text/plain') result.push(part);
  }

  function collect(raw, options) {
    const root = parsePart(raw, 0, raw.length, 0);
    if (!root) return { version:VERSION, protected:false, reason:'mime', segments:[], sample:'', subject:'', hasHTML:false };
    if (protectedPart(root)) return { version:VERSION, protected:true, reason:'protected', segments:[], sample:'', subject:'', hasHTML:false };
    const parts = [];
    bodyParts(root, parts);
    const segments = [], subjects = [];
    const subject = subjectField(root);
    const subjectText = subject ? headerText(subject.value) : '';
    if (options.subject !== false && subjectText && hasText(subjectText)) {
      const segment = { id:'subject', kind:'subject', text:subjectText };
      subjects.push(segment);
    }
    let hint = headerValue(root.headers, 'Content-Language').split(',')[0].trim();
    let pgp = false, invalidEncoding = false;
    parts.forEach((part, index) => {
      const text = decodePart(raw, part);
      if (text === null) { invalidEncoding = true; return; }
      if (/-----BEGIN PGP (?:MESSAGE|SIGNED MESSAGE|SIGNATURE)-----/i.test(text)) {
        pgp = true; return;
      }
      if (part.type === 'text/html') {
        const parsed = htmlText(text, 'b' + index);
        if (!hint && parsed.hint) hint = parsed.hint;
        for (const segment of parsed.segments) segments.push({ ...segment, partIndex:index, decoded:text });
      } else {
        for (const segment of plainText(text, 'b' + index)) segments.push({ ...segment, partIndex:index, decoded:text });
      }
    });
    if (pgp) return { version:VERSION, protected:true, reason:'protected', segments:[], sample:'', subject:'', hasHTML:false };
    if (invalidEncoding) return { version:VERSION, protected:false, reason:'encoding', segments:[], sample:'', subject:'', hasHTML:false };
    const body = segments.map(s => s.text).join('\n').slice(0, 4000);
    return { version:VERSION, protected:false, reason:'', segments:segments.concat(subjects), sample:body || subjectText, hint, subject:subjectText, hasHTML:parts.some(part => part.type === 'text/html'), root, parts };
  }

  function publicSegments(data) {
    return data.segments.slice(0, LIMIT.segments).map(({ id, kind, text }) => ({ id, kind, text }));
  }

  function analyze(raw64, options) {
    try {
      if (typeof options === 'string') options = JSON.parse(options);
      const raw = fromBase64(raw64);
      if (raw.length > LIMIT.bytes) return { version:VERSION, protected:false, reason:'size', segments:[], sample:'', subject:'', hasHTML:false };
      const data = collect(raw, options || {});
      const publicResult = { version:VERSION, protected:data.protected, reason:data.reason, segments:publicSegments(data), sample:data.sample, hint:data.hint || '', subject:data.subject, hasHTML:data.hasHTML || false };
      if (data.segments.length > LIMIT.segments) return { ...publicResult, reason:'segments', segments:[] };
      if (publicResult.segments.reduce((sum, segment) => sum + segment.text.length, 0) > LIMIT.characters) return { ...publicResult, reason:'characters', segments:[] };
      return publicResult;
    } catch (_) { return { version:VERSION, protected:false, reason:'mime', segments:[], sample:'', subject:'', hasHTML:false }; }
  }

  function patch(raw, edits) {
    let result = raw;
    for (const edit of edits.sort((a, b) => b.start - a.start || b.end - a.end)) result = result.slice(0, edit.start) + edit.value + result.slice(edit.end);
    return result;
  }

  function replaceField(raw, part, fieldName, value) {
    const field = part.headers.find(h => h.name.toLowerCase() === fieldName.toLowerCase());
    const newline = part.newline;
    if (field) {
      const end = raw.slice(field.start, field.end).match(/(?:\r\n|\n)$/)?.[0] || '';
      return { start:field.start, end:field.end, value:field.name + ': ' + value + end };
    }
    return { start:part.start, end:part.start, value:fieldName + ': ' + value + newline };
  }

  function removeField(part, name) {
    const field = part.headers.find(h => h.name.toLowerCase() === name.toLowerCase());
    if (!field) return null;
    const end = field.end === part.headerEnd ? field.end + part.newline.length : field.end;
    return { start:field.start, end, value:'' };
  }

  function removeStaleFields(edits, part) {
    for (const name of ['Content-Length', 'Content-MD5']) {
      const field = removeField(part, name);
      if (field && !edits.some(edit => edit.start === field.start && edit.end === field.end)) edits.push(field);
    }
  }

  function charsetField(raw, part) {
    const field = part.headers.find(h => h.name.toLowerCase() === 'content-type');
    if (!field) {
      const value = 'Content-Type: ' + part.type + '; charset=UTF-8';
      return { start:part.start, end:part.start, value:value + part.newline };
    }
    let value = field.raw;
    if (/;\s*charset\s*=/i.test(value)) value = value.replace(/(;\s*charset\s*=\s*)(?:"[^"\r\n]*"|[^;\s]+)/i, '$1UTF-8');
    else value = value.replace(/(\r?\n)?$/, '; charset=UTF-8$1');
    return { start:field.start, end:field.end, value };
  }

  function encodedSubject(value, newline) {
    const groups = [];
    let group = '';
    for (const char of value) {
      const bytes = utf8Encode(char);
      if (group.length + bytes.length > 45) { groups.push(group); group = ''; }
      group += bytes;
    }
    if (group) groups.push(group);
    return groups.map(bytes => '=?UTF-8?B?' + toBase64(bytes) + '?=').join(newline + ' ');
  }

  function encodedBody(value, part, raw) {
    const original = raw.slice(part.bodyStart, part.end);
    const newline = original.includes('\r\n') ? '\r\n' : (original.includes('\n') ? '\n' : part.newline);
    const trailing = original.match(/(?:\r\n|\n)$/)?.[0] || '';
    const utf8 = utf8Encode(value);
    if (part.transfer === 'quoted-printable') return { value:encodeQP(utf8, newline), transfer:'quoted-printable', trailing:'' };
    if (part.transfer === 'base64' || part.transfer === '7bit' || !part.transfer || part.transfer === '8bit' || part.transfer === 'binary') {
      const encoded = toBase64(utf8, 76).replace(/\r\n/g, newline);
      return { value:encoded, transfer:'base64', trailing };
    }
    return null;
  }

  function render(raw64, translations) {
    try {
      if (typeof translations === 'string') translations = JSON.parse(translations);
      const raw = fromBase64(raw64);
      if (raw.length > LIMIT.bytes) return raw64;
      const data = collect(raw, { subject:true });
      if (data.protected || !data.root) return raw64;
      const edits = [];
      for (const part of data.parts) {
        const partIndex = data.parts.indexOf(part);
        const decoded = decodePart(raw, part);
        if (decoded === null) continue;
        const segments = data.segments.filter(s => s.partIndex === partIndex && Object.prototype.hasOwnProperty.call(translations, s.id));
        if (!segments.length) continue;
        let changed = false;
        const textEdits = [];
        for (const segment of segments) {
          const translation = translations[segment.id];
          if (typeof translation !== 'string' || !translation.trim() || translation.trim() === segment.text.trim()) continue;
          let replacement;
          if (segment.kind === 'html') replacement = translatedText(segment.raw, translation);
          else replacement = segment.leading + translation.trim() + segment.trailing;
          if (replacement !== segment.raw) { changed = true; textEdits.push({ start:segment.start, end:segment.end, value:replacement }); }
        }
        if (!changed) continue;
        const newText = patch(decoded, textEdits);
        const encoded = encodedBody(newText, part, raw);
        if (!encoded) continue;
        edits.push({ start:part.bodyStart, end:part.end, value:encoded.value + encoded.trailing });
        if (part.transfer !== encoded.transfer) edits.push(replaceField(raw, part, 'Content-Transfer-Encoding', encoded.transfer));
        if (!part.params.charset || !/^utf-?8$/i.test(part.params.charset)) edits.push(charsetField(raw, part));
        removeStaleFields(edits, part);
      }
      const subject = subjectField(data.root);
      if (subject && translations.subject && translations.subject.trim() && translations.subject.trim() !== data.subject.trim()) {
        edits.push(replaceField(raw, data.root, subject.name, encodedSubject(translations.subject.trim(), data.root.newline)));
      }
      if (edits.length) removeStaleFields(edits, data.root);
      return edits.length ? toBase64(patch(raw, edits)) : raw64;
    } catch (_) { return raw64; }
  }

  function controls(raw64, options) {
    try {
      if (typeof options === 'string') options = JSON.parse(options);
      if (!options || !/^[0-9a-f]{64}$/.test(options.key || '') || !/^[a-zA-Z0-9-]{1,40}$/.test(options.variant || '')) return raw64;
      const raw = fromBase64(raw64), data = collect(raw, { subject:false });
      if (data.protected || !data.root) return raw64;
      const edits = [];
      for (const part of data.parts.filter(p => p.type === 'text/html')) {
        const decoded = decodePart(raw, part);
        if (decoded === null) continue;
        const cleaned = decoded.replace(/<!--mailtrad:start-->[\s\S]*?<!--mailtrad:end-->/gi, '');
        const label = String(options.targetLabel || 'français').replace(/[<>"&]/g, '');
        const action = options.original ? 'Afficher la traduction' : 'Afficher l’original';
        const title = options.original ? 'Original affiché' : (options.partial ? 'Traduction partielle en ' + label : 'Traduit en ' + label);
        const url = 'mailtrad://toggle?key=' + options.key + '&amp;variant=' + options.variant;
        const strip = '<!--mailtrad:start--><div id="mailtrad-controls" translate="no" class="notranslate" dir="ltr" style="display:block!important;margin:0 0 12px 0;padding:10px 14px;background:#f1f6ff;color:#17365d;border:1px solid #d6e4ff;border-radius:8px;font:13px -apple-system,BlinkMacSystemFont,Segoe UI,Arial,sans-serif;line-height:1.5;box-sizing:border-box"><span style="font-weight:600">' + escapeHTML(title) + '</span><span aria-hidden="true" style="padding:0 8px;color:#718096">·</span><a href="' + url + '" style="color:#0969da;text-decoration:underline;font-weight:600">' + action + '</a></div><!--mailtrad:end-->';
        const body = /<body\b[^>]*>/i.exec(cleaned);
        const html = /<html\b[^>]*>/i.exec(cleaned);
        let at = 0;
        if (body) at = body.index + body[0].length;
        else if (html) { const head = /<\/head\s*>/i.exec(cleaned); at = head ? head.index + head[0].length : html.index + html[0].length; }
        const newText = cleaned.slice(0, at) + strip + cleaned.slice(at);
        if (newText === decoded) continue;
        const encoded = encodedBody(newText, part, raw);
        if (!encoded) continue;
        edits.push({ start:part.bodyStart, end:part.end, value:encoded.value + encoded.trailing });
        if (part.transfer !== encoded.transfer) edits.push(replaceField(raw, part, 'Content-Transfer-Encoding', encoded.transfer));
        if (!part.params.charset || !/^utf-?8$/i.test(part.params.charset)) edits.push(charsetField(raw, part));
        removeStaleFields(edits, part);
      }
      if (edits.length) removeStaleFields(edits, data.root);
      return edits.length ? toBase64(patch(raw, edits)) : raw64;
    } catch (_) { return raw64; }
  }

  const api = { version:VERSION, limits:LIMIT, analyze, render, controls, analyzeJSON:(raw, options) => JSON.stringify(analyze(raw, options)), _internal:{ fromBase64, toBase64, utf8Encode, utf8Decode, charsetDecode, parsePart, headerText, htmlText, plainText } };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.MailTradCore = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
