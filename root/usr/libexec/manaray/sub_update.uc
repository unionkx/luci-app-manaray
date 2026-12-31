#!/usr/bin/env ucode
'use strict';

import * as fs from 'fs';
import * as uci from 'uci';

const NAME = 'manaray';
const RUNTIME_DIR = '/var/etc/manaray';
const MAX_SUB_BYTES = 2 * 1024 * 1024;

const B64_MAP = {
	A:0,B:1,C:2,D:3,E:4,F:5,G:6,H:7,I:8,J:9,K:10,L:11,M:12,N:13,O:14,P:15,
	Q:16,R:17,S:18,T:19,U:20,V:21,W:22,X:23,Y:24,Z:25,
	a:26,b:27,c:28,d:29,e:30,f:31,g:32,h:33,i:34,j:35,k:36,l:37,m:38,n:39,o:40,p:41,
	q:42,r:43,s:44,t:45,u:46,v:47,w:48,x:49,y:50,z:51,
	'0':52,'1':53,'2':54,'3':55,'4':56,'5':57,'6':58,'7':59,'8':60,'9':61,
	'+':62,'/':63
};

function str(v) {
	if (v == null)
		return '';
	return '' + v;
}
function shell_quote(s) {
	return "'" + replace(str(s), /'/g, "'\\''") + "'";
}

function is_valid_id(id) {
	if (type(id) !== 'string')
		return false;
	let s = trim(id);
	return length(s) > 0 && length(s) <= 64 && match(s, /^[A-Za-z0-9_-]+$/) != null;
}

function is_http_url(url) {
	if (type(url) !== 'string')
		return false;
	let s = trim(url);
	if (match(s, /^https?:\/\/[^\s'"]+$/) == null)
		return false;
	if (index(s, '@') >= 0)
		return false;
	let lower = lc(s);
	if (match(lower, /^https?:\/\/(localhost|127\.|0\.0\.0\.0|10\.|192\.168\.|169\.254\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|\[::1\]|\[fc|\[fd|\[fe80:)/) != null)
		return false;
	return true;
}

function normalize_net(net) {
	let n = lc(trim(str(net ?? 'tcp')));
	if (n === '' || n === 'raw')
		return 'tcp';
	if (n === 'ws' || n === 'grpc' || n === 'httpupgrade' || n === 'tcp')
		return n;
	return 'tcp';
}

function normalize_sec(sec) {
	let s = lc(trim(str(sec ?? 'none')));
	if (s === '' || s === 'none')
		return 'none';
	if (s === 'tls' || s === 'xtls')
		return 'tls';
	if (s === 'reality')
		return 'reality';
	return 'none';
}

function base64_decode(input) {
	let s = replace(trim(str(input ?? '')), /[\r\n\s]+/g, '');
	if (s === '')
		return '';
	s = replace(replace(s, /-/g, '+'), /_/g, '/');
	let mod = length(s) % 4;
	if (mod === 2)
		s += '==';
	else if (mod === 3)
		s += '=';
	else if (mod === 1)
		return '';

	let out = '';
	let acc = 0;
	let bits = 0;
	for (let i = 0; i < length(s); i++) {
		let ch = substr(s, i, 1);
		if (ch === '=')
			break;
		let v = B64_MAP[ch];
		if (v == null)
			return '';
		acc = (acc << 6) | v;
		bits += 6;
		if (bits >= 8) {
			bits -= 8;
			out += chr((acc >> bits) & 0xff);
		}
	}
	return out;
}

function url_decode(s) {
	let raw = replace(str(s ?? ''), /\+/g, ' ');
	let out = '';
	let i = 0;
	let n = length(raw);
	while (i < n) {
		let ch = substr(raw, i, 1);
		if (ch === '%' && i + 2 < n) {
			let hex = substr(raw, i + 1, 2);
			if (match(hex, /^[0-9A-Fa-f]{2}$/) != null) {
				out += chr(int('0x' + hex));
				i += 3;
				continue;
			}
		}
		out += ch;
		i++;
	}
	return out;
}

function parse_query(qs) {
	let map = {};
	if (!qs || qs === '')
		return map;
	for (let pair in split(qs, '&')) {
		let eq = index(pair, '=');
		if (eq > 0) {
			let k = lc(url_decode(substr(pair, 0, eq)));
			let v = url_decode(substr(pair, eq + 1));
			map[k] = v;
		}
	}
	return map;
}

function split_uri(uri) {
	let hash_idx = index(uri, '#');
	let frag = '';
	let body = uri;
	if (hash_idx >= 0) {
		frag = url_decode(substr(uri, hash_idx + 1));
		body = substr(uri, 0, hash_idx);
	}
	let q_idx = index(body, '?');
	let query = {};
	if (q_idx >= 0) {
		query = parse_query(substr(body, q_idx + 1));
		body = substr(body, 0, q_idx);
	}
	return { body: body, query: query, frag: frag };
}

function parse_host_port(hostport) {
	let s = trim(str(hostport ?? ''));
	if (s === '')
		return null;
	let host = '';
	let port_str = '';
	if (substr(s, 0, 1) === '[') {
		let close = index(s, ']');
		if (close < 0)
			return null;
		host = substr(s, 1, close - 1);
		if (substr(s, close + 1, 1) === ':')
			port_str = substr(s, close + 2);
	} else {
		let colon = rindex(s, ':');
		if (colon <= 0)
			return null;
		host = substr(s, 0, colon);
		port_str = substr(s, colon + 1);
	}
	let port = int(port_str);
	if (host === '' || port < 1 || port > 65535)
		return null;
	return { address: host, port: str(port) };
}

function parse_vmess(line) {
	let raw_b64 = substr(line, 8);
	let decoded = base64_decode(raw_b64);
	if (decoded === '')
		return null;
	let obj = null;
	try {
		obj = json(decoded);
	} catch (e) {
		return null;
	}
	if (type(obj) !== 'object')
		return null;

	let addr = trim(str(obj.add ?? ''));
	let port = int(obj.port ?? 0);
	let uuid = trim(str(obj.id ?? ''));
	if (addr === '' || port < 1 || port > 65535 || uuid === '')
		return null;

	let net = normalize_net(obj.net);
	let sec = (lc(str(obj.tls ?? '')) === 'tls') ? 'tls' : 'none';
	let host = trim(str(obj.host ?? ''));
	let path = trim(str(obj.path ?? '/'));
	if (path === '')
		path = '/';

	return {
		remark: trim(str(obj.ps ?? '')) || `${addr}:${port}`,
		protocol: 'vmess',
		address: addr,
		port: str(port),
		uuid: uuid,
		alter_id: str(int(obj.aid ?? 0)),
		security_method: trim(str(obj.scy ?? 'auto')) || 'auto',
		network: net,
		security: sec,
		ws_path: (net === 'ws' || net === 'httpupgrade') ? path : '/',
		ws_host: (net === 'ws' || net === 'httpupgrade') ? host : '',
		grpc_service_name: (net === 'grpc') ? path : '',
		tls_sni: trim(str(obj.sni ?? host ?? addr)),
		tls_fp: '',
		tls_alpn: '',
		tls_insecure: '0'
	};
}

function parse_vless_or_trojan(line, proto) {
	let prefix = proto + '://';
	let rest = substr(line, length(prefix));
	let p = split_uri(rest);
	let at = index(p.body, '@');
	if (at <= 0)
		return null;

	let auth = url_decode(substr(p.body, 0, at));
	let hp = parse_host_port(substr(p.body, at + 1));
	if (!hp || auth === '')
		return null;

	let q = p.query;
	let net = normalize_net(q.type);
	let sec = normalize_sec(q.security);
	let path = q.path || '/';
	let host = q.host || '';
	let service_name = q.servicename || q['service-name'] || '';

	let node = {
		remark: p.frag || `${hp.address}:${hp.port}`,
		protocol: proto,
		address: hp.address,
		port: hp.port,
		network: net,
		security: sec,
		ws_path: path,
		ws_host: host,
		grpc_service_name: service_name,
		tls_sni: q.sni || q.peer || '',
		tls_fp: q.fp || '',
		tls_alpn: q.alpn || '',
		tls_insecure: (q.allowinsecure === '1' || lc(q.allowinsecure) === 'true') ? '1' : '0',
		reality_pbk: q.pbk || '',
		reality_sid: q.sid || '',
		reality_spx: q.spx || ''
	};

	if (proto === 'vless') {
		node.uuid = auth;
		node.encryption = q.encryption || 'none';
		node.flow = q.flow || '';
	} else {
		node.password = auth;
	}

	return node;
}

function parse_ss(line) {
	let rest = substr(line, 5);
	let p = split_uri(rest);
	let method = '';
	let password = '';
	let hp = null;

	let at = rindex(p.body, '@');
	if (at > 0) {
		let userinfo = substr(p.body, 0, at);
		hp = parse_host_port(substr(p.body, at + 1));
		if (index(userinfo, ':') < 0)
			userinfo = base64_decode(userinfo);
		let colon = index(userinfo, ':');
		if (colon > 0) {
			method = trim(substr(userinfo, 0, colon));
			password = substr(userinfo, colon + 1);
		}
	} else {
		let decoded = base64_decode(p.body);
		let at2 = rindex(decoded, '@');
		if (at2 > 0) {
			let userinfo = substr(decoded, 0, at2);
			hp = parse_host_port(substr(decoded, at2 + 1));
			let colon = index(userinfo, ':');
			if (colon > 0) {
				method = trim(substr(userinfo, 0, colon));
				password = substr(userinfo, colon + 1);
			}
		}
	}

	if (!hp || method === '' || password === '')
		return null;

	return {
		remark: p.frag || `${hp.address}:${hp.port}`,
		protocol: 'shadowsocks',
		address: hp.address,
		port: hp.port,
		ss_method: method,
		password: password,
		network: 'tcp',
		security: 'none'
	};
}

function parse_nodes(raw_text) {
	let text = trim(str(raw_text ?? ''));
	if (text === '')
		return [];

	let has_scheme = (match(text, /(?:vmess|vless|trojan|ss):\/\//i) != null);
	let expanded = has_scheme ? text : base64_decode(text);
	if (expanded === '')
		expanded = text;

	let nodes = [];
	for (let raw_line in split(expanded, /\r?\n/)) {
		let line = trim(raw_line);
		if (line === '')
			continue;
		let lower = lc(line);
		let node = null;
		if (index(lower, 'vmess://') === 0)
			node = parse_vmess(line);
		else if (index(lower, 'vless://') === 0)
			node = parse_vless_or_trojan(line, 'vless');
		else if (index(lower, 'trojan://') === 0)
			node = parse_vless_or_trojan(line, 'trojan');
		else if (index(lower, 'ss://') === 0)
			node = parse_ss(line);

		if (node)
			push(nodes, node);
	}
	return nodes;
}

function fetch_subscription(url, sub_id) {
	fs.mkdir(RUNTIME_DIR, 0o755);
	let tmp_file = `${RUNTIME_DIR}/sub_${sub_id}.tmp`;
	let cmd = '';

	if (fs.stat('/usr/bin/curl')) {
		cmd = sprintf(
			'curl -fsSL --connect-timeout 15 --max-time 60 --max-filesize %d -o %s %s',
			MAX_SUB_BYTES,
			shell_quote(tmp_file),
			shell_quote(url)
		);
	} else if (fs.stat('/bin/uclient-fetch') || fs.stat('/usr/bin/uclient-fetch')) {
		cmd = sprintf(
			'uclient-fetch -q -T 60 -O %s %s',
			shell_quote(tmp_file),
			shell_quote(url)
		);
	} else {
		return { ok: false, err: '未检测到 curl 或 uclient-fetch' };
	}

	let rc = system(cmd + ' >/dev/null 2>&1');
	let st = fs.stat(tmp_file);
	if (rc !== 0 || !st || st.type !== 'file' || (st.size ?? 0) === 0 || (st.size ?? 0) > MAX_SUB_BYTES) {
		if (st)
			fs.unlink(tmp_file);
		return { ok: false, err: '拉取订阅失败或内容为空/超限' };
	}

	let content = fs.readfile(tmp_file) ?? '';
	fs.unlink(tmp_file);
	return { ok: true, content: content };
}

function now_timestamp() {
	let tmp = `${RUNTIME_DIR}/ts.tmp`;
	fs.mkdir(RUNTIME_DIR, 0o755);
	let rc = system(`date "+%Y-%m-%d %H:%M" >${shell_quote(tmp)} 2>/dev/null`);
	let ts = '';
	if (rc === 0 && fs.stat(tmp))
		ts = trim(fs.readfile(tmp) ?? '');
	if (fs.stat(tmp))
		fs.unlink(tmp);
	return ts !== '' ? ts : 'updated';
}

function update_one_sub(cursor, sub_id, sub_cfg) {
	fs.mkdir(RUNTIME_DIR, 0o755);
	let safe_id = replace(str(sub_id), /[^A-Za-z0-9_-]/g, '_');
	if (safe_id === '') safe_id = 'default';
	let lock_dir = `${RUNTIME_DIR}/sub_lock_${safe_id}`;
	let locked = false;
	for (let i = 0; i < 30; i++) {
		if (fs.mkdir(lock_dir, 0o700)) {
			locked = true;
			break;
		}
		let st = fs.stat(lock_dir);
		if (st && st.mtime && (time() - st.mtime) > 300) {
			fs.rmdir(lock_dir);
			if (fs.mkdir(lock_dir, 0o700)) {
				locked = true;
				break;
			}
		}
		system('sleep 1');
	}
	if (!locked)
		return { ok: false, err: `订阅 ${sub_id} 正在更新中，请稍后重试` };

	let enabled = str(sub_cfg.enabled ?? '1');
	let url = trim(str(sub_cfg.url ?? ''));
	if (enabled === '0') {
		fs.rmdir(lock_dir);
		return { ok: false, err: `订阅 ${sub_id} 已禁用` };
	}
	if (!is_http_url(url)) {
		fs.rmdir(lock_dir);
		return { ok: false, err: `订阅 ${sub_id} 地址无效或不允许（仅支持 http/https，且禁止 localhost/内网地址）` };
	}

	let fetched = fetch_subscription(url, sub_id);
	if (!fetched.ok) {
		fs.rmdir(lock_dir);
		return { ok: false, err: fetched.err };
	}

	let parsed = parse_nodes(fetched.content);
	if (length(parsed) === 0) {
		fs.rmdir(lock_dir);
		return { ok: false, err: '未解析出有效节点，已保留原有节点' };
	}

	let old_nodes = [];
	cursor.foreach(NAME, 'node', function(s) {
		if (s.sub_id === sub_id && s['.name'])
			push(old_nodes, s['.name']);
	});
	for (let name in old_nodes)
		cursor.delete(NAME, name);

	let imported = 0;
	for (let node in parsed) {
		let sec_name = cursor.add(NAME, 'node');
		if (!sec_name)
			continue;
		cursor.set(NAME, sec_name, 'sub_id', sub_id);
		cursor.set(NAME, sec_name, 'source', 'subscribe');
		for (let k, v in node) {
			if (v != null && str(v) !== '')
				cursor.set(NAME, sec_name, k, str(v));
		}
		imported++;
	}

	let ts = now_timestamp();
	cursor.set(NAME, sub_id, 'node_count', str(imported));
	cursor.set(NAME, sub_id, 'last_update', ts);
	let committed = cursor.commit(NAME);
	if (!committed) {
		fs.rmdir(lock_dir);
		return { ok: false, err: `订阅 ${sub_id} 节点已解析但 UCI 提交失败` };
	}

	system(sprintf('logger -t manaray-sub %s', shell_quote(`订阅 ${sub_id} 更新成功，导入 ${imported} 个节点`)));
	fs.rmdir(lock_dir);
	return { ok: true, count: imported, updated: ts };
}

function main() {
	let mode = lc(trim(str(ARGV[0] ?? '')));
	let target_id = trim(str(ARGV[1] ?? ''));
	let cursor = uci.cursor();

	if (mode === 'update') {
		if (!is_valid_id(target_id)) {
			warn('无效的订阅 ID\n');
			return 2;
		}
		let sub_cfg = cursor.get_all(NAME, target_id);
		if (!sub_cfg || sub_cfg['.type'] !== 'subscribe') {
			warn('订阅不存在\n');
			return 2;
		}
		let res = update_one_sub(cursor, target_id, sub_cfg);
		if (!res.ok) {
			warn(res.err + '\n');
			return 1;
		}
		print(`imported=${res.count} updated=${res.updated}\n`);
		return 0;
	}

	if (mode === 'update-all') {
		let subs = [];
		cursor.foreach(NAME, 'subscribe', function(s) {
			if (s['.name'] && str(s.enabled ?? '1') !== '0')
				push(subs, { id: s['.name'], cfg: s });
		});

		if (length(subs) === 0) {
			print('no enabled subscriptions\n');
			return 0;
		}

		let ok_cnt = 0;
		let fail_cnt = 0;
		for (let item in subs) {
			let res = update_one_sub(cursor, item.id, item.cfg);
			if (res.ok)
				ok_cnt++;
			else
				fail_cnt++;
		}
		print(`ok=${ok_cnt} fail=${fail_cnt}\n`);
		return (ok_cnt > 0 || fail_cnt === 0) ? 0 : 1;
	}

	warn('用法: sub_update.uc <update <sub_id>|update-all>\n');
	return 2;
}

exit(main());



