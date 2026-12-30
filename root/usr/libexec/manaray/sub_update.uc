#!/usr/bin/env ucode
'use strict';

import { cursor } from 'uci';
import { popen } from 'fs';

function shell_quote(s) {
	return "'" + replace('' + s, /'/g, "'\\''") + "'";
}

function url_decode(s) {
	s = replace('' + (s ?? ''), /\+/g, ' ');
	return replace(s, /%([0-9A-Fa-f]{2})/g, (m, hex) => chr(hex('0x' + hex)));
}

function b64_normalize(s) {
	let cleaned = replace('' + (s ?? ''), /[\s\r\n]+/g, '');
	cleaned = replace(cleaned, /-/g, '+');
	cleaned = replace(cleaned, /_/g, '/');
	let rem = length(cleaned) % 4;
	if (rem == 2) cleaned += '==';
	else if (rem == 3) cleaned += '=';
	return cleaned;
}

function safe_b64dec(s) {
	try {
		return b64dec(b64_normalize(s));
	} catch (e) {
		return null;
	}
}

function parse_query(qs) {
	let res = {};
	if (!qs || length(qs) == 0) return res;
	for (let pair in split(qs, '&')) {
		let idx = index(pair, '=');
		if (idx > 0) {
			let k = lc(url_decode(substr(pair, 0, idx)));
			let v = url_decode(substr(pair, idx + 1));
			res[k] = v;
		}
	}
	return res;
}

function parse_url_parts(rest) {
	let remark = '';
	let hash_idx = index(rest, '#');
	if (hash_idx >= 0) {
		remark = url_decode(substr(rest, hash_idx + 1));
		rest = substr(rest, 0, hash_idx);
	}
	let query = {};
	let q_idx = index(rest, '?');
	if (q_idx >= 0) {
		query = parse_query(substr(rest, q_idx + 1));
		rest = substr(rest, 0, q_idx);
	}
	let at_idx = rindex(rest, '@');
	if (at_idx < 0) return null;
	let userinfo = url_decode(substr(rest, 0, at_idx));
	let hostport = substr(rest, at_idx + 1);
	let host = '';
	let port = 443;
	if (substr(hostport, 0, 1) == '[') {
		let rb = index(hostport, ']');
		if (rb < 0) return null;
		host = substr(hostport, 1, rb - 1);
		let pstr = substr(hostport, rb + 1);
		if (substr(pstr, 0, 1) == ':') port = int(substr(pstr, 1));
	} else {
		let c_idx = rindex(hostport, ':');
		if (c_idx >= 0) {
			host = substr(hostport, 0, c_idx);
			port = int(substr(hostport, c_idx + 1));
		} else {
			host = hostport;
		}
	}
	if (length(host) == 0 || port <= 0) return null;
	return { userinfo, host, port, query, remark };
}

function parse_vmess(line) {
	let raw = safe_b64dec(substr(line, 8));
	if (!raw) return null;
	let j = null;
	try {
		j = json(raw);
	} catch (e) {
		return null;
	}
	if (type(j) != 'object' || !j.add || !j.id) return null;
	let net = lc(j.net || 'tcp');
	if (net == 'raw') net = 'tcp';
	if (net != 'tcp' && net != 'ws' && net != 'grpc' && net != 'httpupgrade') net = 'tcp';
	let sec = (lc(j.tls || '') == 'tls') ? 'tls' : 'none';
	return {
		name: trim(j.ps || `${j.add}:${j.port || 443}`),
		protocol: 'vmess',
		address: trim('' + j.add),
		port: '' + (int(j.port) || 443),
		uuid: trim('' + j.id),
		alter_id: '' + (int(j.aid) || 0),
		security_method: trim(j.scy || 'auto'),
		network: net,
		security: sec,
		ws_path: trim(j.path || '/'),
		ws_host: trim(j.host || ''),
		grpc_service_name: (net == 'grpc') ? trim(j.path || '') : '',
		tls_sni: trim(j.sni || j.host || ''),
		tls_fp: trim(j.fp || ''),
		tls_alpn: trim(j.alpn || '')
	};
}

function parse_vless(line) {
	let p = parse_url_parts(substr(line, 8));
	if (!p) return null;
	let q = p.query;
	let net = lc(q.type || q.net || 'tcp');
	if (net == 'raw') net = 'tcp';
	if (net != 'tcp' && net != 'ws' && net != 'grpc' && net != 'httpupgrade') net = 'tcp';
	let sec = lc(q.security || 'none');
	if (sec != 'tls' && sec != 'reality') sec = 'none';
	return {
		name: trim(p.remark || `${p.host}:${p.port}`),
		protocol: 'vless',
		address: p.host,
		port: '' + p.port,
		uuid: trim(p.userinfo),
		flow: trim(q.flow || ''),
		encryption: trim(q.encryption || 'none') || 'none',
		network: net,
		security: sec,
		ws_path: trim(q.path || '/'),
		ws_host: trim(q.host || ''),
		grpc_service_name: trim(q.servicename || ''),
		tls_sni: trim(q.sni || q.host || ''),
		tls_fp: trim(q.fp || ''),
		tls_alpn: trim(q.alpn || ''),
		tls_insecure: (q.allowinsecure == '1' || q.insecure == '1') ? '1' : '0',
		reality_pbk: trim(q.pbk || ''),
		reality_sid: trim(q.sid || ''),
		reality_spx: trim(q.spx || '')
	};
}

function parse_trojan(line) {
	let p = parse_url_parts(substr(line, 9));
	if (!p) return null;
	let q = p.query;
	let net = lc(q.type || q.net || 'tcp');
	if (net == 'raw') net = 'tcp';
	if (net != 'tcp' && net != 'ws' && net != 'grpc' && net != 'httpupgrade') net = 'tcp';
	let sec = lc(q.security || 'tls');
	if (sec != 'none' && sec != 'reality') sec = 'tls';
	return {
		name: trim(p.remark || `${p.host}:${p.port}`),
		protocol: 'trojan',
		address: p.host,
		port: '' + p.port,
		password: trim(p.userinfo),
		network: net,
		security: sec,
		ws_path: trim(q.path || '/'),
		ws_host: trim(q.host || ''),
		grpc_service_name: trim(q.servicename || ''),
		tls_sni: trim(q.sni || q.peer || q.host || ''),
		tls_fp: trim(q.fp || ''),
		tls_alpn: trim(q.alpn || ''),
		tls_insecure: (q.allowinsecure == '1' || q.insecure == '1') ? '1' : '0',
		reality_pbk: trim(q.pbk || ''),
		reality_sid: trim(q.sid || ''),
		reality_spx: trim(q.spx || '')
	};
}

function parse_ss(line) {
	let body = substr(line, 5);
	let remark = '';
	let hash_idx = index(body, '#');
	if (hash_idx >= 0) {
		remark = url_decode(substr(body, hash_idx + 1));
		body = substr(body, 0, hash_idx);
	}
	let method = '';
	let password = '';
	let host = '';
	let port = 0;

	let at_idx = rindex(body, '@');
	if (at_idx >= 0) {
		// SIP002: base64(method:password)@host:port
		let enc_part = substr(body, 0, at_idx);
		let dec = safe_b64dec(enc_part) || url_decode(enc_part);
		let c = index(dec, ':');
		if (c <= 0) return null;
		method = substr(dec, 0, c);
		password = substr(dec, c + 1);
		let hp = substr(body, at_idx + 1);
		let q_idx = index(hp, '?');
		if (q_idx >= 0) hp = substr(hp, 0, q_idx);
		let colon = rindex(hp, ':');
		if (colon <= 0) return null;
		host = replace(substr(hp, 0, colon), /^\[|\]$/g, '');
		port = int(substr(hp, colon + 1));
	} else {
		// Legacy: base64(method:password@host:port)
		let dec = safe_b64dec(body);
		if (!dec) return null;
		let at2 = rindex(dec, '@');
		if (at2 < 0) return null;
		let mp = substr(dec, 0, at2);
		let c = index(mp, ':');
		if (c <= 0) return null;
		method = substr(mp, 0, c);
		password = substr(mp, c + 1);
		let hp = substr(dec, at2 + 1);
		let colon = rindex(hp, ':');
		if (colon <= 0) return null;
		host = replace(substr(hp, 0, colon), /^\[|\]$/g, '');
		port = int(substr(hp, colon + 1));
	}
	if (length(host) == 0 || port <= 0 || length(method) == 0) return null;
	return {
		name: trim(remark || `${host}:${port}`),
		protocol: 'shadowsocks',
		address: host,
		port: '' + port,
		ss_method: method,
		password: password,
		network: 'tcp',
		security: 'none'
	};
}

function parse_link(line) {
	line = trim(line);
	if (length(line) == 0) return null;
	if (substr(line, 0, 8) == 'vmess://') return parse_vmess(line);
	if (substr(line, 0, 8) == 'vless://') return parse_vless(line);
	if (substr(line, 0, 9) == 'trojan://') return parse_trojan(line);
	if (substr(line, 0, 5) == 'ss://') return parse_ss(line);
	return null;
}

function is_http_url(url) {
	return match('' + url, /^https?:\/\/[A-Za-z0-9._~:\/?#\[\]@!$&'()*+,;=\-%]+$/);
}

function fetch_url(url) {
	if (!is_http_url(url))
		return null;
	let q = shell_quote(url);
	let fp = popen(`curl -fsSL --max-time 25 --connect-timeout 10 ${q} 2>/dev/null || uclient-fetch -qO- -T 25 ${q} 2>/dev/null`, 'r');
	if (!fp) return null;
	let data = fp.read('all');
	fp.close();
	return data;
}

function valid_node(n) {
	if (!n || type(n) != 'object') return false;
	let proto = lc(n.protocol || '');
	let addr = trim(n.address || '');
	let port = int(n.port);
	if (length(addr) == 0 || port <= 0 || port > 65535) return false;
	if (proto == 'vmess' || proto == 'vless')
		return length(trim(n.uuid || '')) > 0;
	if (proto == 'trojan')
		return length(trim(n.password || '')) > 0;
	if (proto == 'shadowsocks')
		return length(trim(n.password || '')) > 0 && length(trim(n.ss_method || '')) > 0;
	return false;
}

function update_one_sub(uci, sub_id) {
	let s = uci.get_all('manaray', sub_id);
	if (!s || !s.url || length(trim(s.url)) == 0) {
		return { ok: false, id: sub_id, error: 'Empty subscription URL' };
	}
	let raw = fetch_url(trim(s.url));
	if (!raw || length(trim(raw)) == 0) {
		return { ok: false, id: sub_id, error: 'Failed to download subscription (or invalid URL scheme; only http/https allowed)' };
	}
	let decoded = replace('' + raw, /^\uFEFF/, '');
	if (index(decoded, '://') < 0) {
		let b = safe_b64dec(decoded);
		if (b && index(b, '://') >= 0) decoded = b;
	}

	let nodes = [];
	let skipped = 0;
	for (let line in split(decoded, /[\r\n]+/)) {
		let n = parse_link(line);
		if (!n) continue;
		if (valid_node(n)) push(nodes, n);
		else skipped++;
	}
	if (length(nodes) == 0) {
		return { ok: false, id: sub_id, error: 'No supported nodes found (vmess/vless/trojan/ss)', skipped: skipped };
	}

	// Remove old nodes imported from this subscription only
	let old_ids = [];
	uci.foreach('manaray', 'node', (sec) => {
		if (sec.sub_id == sub_id) push(old_ids, sec['.name']);
	});
	for (let oid in old_ids) {
		uci.delete('manaray', oid);
	}

	let sub_prefix = trim(s.name || '');
	for (let n in nodes) {
		let sid = uci.add('manaray', 'node');
		let display_name = length(sub_prefix) > 0 ? `[${sub_prefix}] ${n.name}` : n.name;
		uci.set('manaray', sid, 'name', display_name);
		uci.set('manaray', sid, 'sub_id', sub_id);
		for (let k, v in n) {
			if (k != 'name' && v != null && v != '') {
				uci.set('manaray', sid, k, v);
			}
		}
	}

	let now_fp = popen('date "+%Y-%m-%d %H:%M:%S"', 'r');
	let now = now_fp ? trim(now_fp.read('all')) : '';
	if (now_fp) now_fp.close();

	uci.set('manaray', sub_id, 'node_count', '' + length(nodes));
	uci.set('manaray', sub_id, 'last_update', now);

	return { ok: true, id: sub_id, count: length(nodes), last_update: now };
}

let target = ARGV[0] || '';
let uci = cursor();
let results = [];

if (length(target) > 0) {
	push(results, update_one_sub(uci, target));
} else {
	uci.foreach('manaray', 'subscribe', (s) => {
		if (s.enabled == '0') return;
		push(results, update_one_sub(uci, s['.name']));
	});
}

uci.commit('manaray');
print(sprintf('%J\n', { results: results }));
