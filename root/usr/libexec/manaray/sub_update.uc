#!/usr/bin/env ucode
'use strict';

import * as fs from 'fs';
import * as uci from 'uci';

const NAME = 'manaray';
const RUNTIME_DIR = '/var/etc/manaray';
const MAX_SUB_BYTES = 2 * 1024 * 1024;
const STATUS_FILE = '/tmp/manaray-sub-update.json';
const BACKOFF_FILE = `${RUNTIME_DIR}/sub_backoff.json`;
const BACKOFF_BASE_SEC = 60;
const BACKOFF_MAX_SEC = 3600;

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
	if (length(s) > 2048)
		return false;
	// 注意：ucode 正则字符类内 \s 会按字面 s 匹配，必须用 POSIX [:space:] 类
	if (match(s, /^https?:\/\/[^[:space:]'"]+$/) == null)
		return false;
	// 仅拒绝 authority 中的 userinfo（@），路径/查询里的 @ 是合法字符
	let rest = substr(s, index(s, '://') + 3);
	let slash = index(rest, '/');
	let authority = (slash >= 0) ? substr(rest, 0, slash) : rest;
	if (index(authority, '@') >= 0)
		return false;
	let host = lc(authority);
	let colon = index(host, ':');
	if (substr(host, 0, 1) === '[') {
		let close = index(host, ']');
		host = (close >= 0) ? substr(host, 0, close + 1) : host;
	} else if (colon >= 0) {
		host = substr(host, 0, colon);
	}
	if (host === 'localhost' || host === '::1' || host === '[::1]')
		return false;
	if (match(host, /^(127\.|0\.0\.0\.0$|10\.|192\.168\.|169\.254\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|\[fc|\[fd|\[fe80:)/) != null)
		return false;
	return true;
}

function normalize_net(net) {
	let n = lc(trim(str(net ?? 'tcp')));
	if (n === '' || n === 'raw')
		return 'tcp';
	if (n === 'ws' || n === 'grpc' || n === 'httpupgrade' || n === 'tcp')
		return n;
	// 未支持的传输（如 xhttp/splithttp/kcp）返回 null，由调用方丢弃并计数，禁止静默降为 tcp
	return null;
}

let dropped_nodes = 0;

const MAX_FIELD_LENS = {
	remark: 256,
	address: 253,
	port: 16,
	uuid: 128,
	password: 1024,
	security_method: 64,
	encryption: 128,
	flow: 128,
	ss_method: 128,
	network: 32,
	security: 32,
	ws_path: 1024,
	ws_host: 253,
	grpc_service_name: 256,
	tls_sni: 253,
	tls_fp: 64,
	tls_alpn: 256,
	reality_pbk: 256,
	reality_sid: 256,
	reality_spx: 1024,
	alter_id: 16
};

function clip_field(v, maxlen) {
	let s = str(v ?? '');
	if (maxlen > 0 && length(s) > maxlen)
		return substr(s, 0, maxlen);
	return s;
}

function sanitize_node_fields(node) {
	for (let k, maxlen in MAX_FIELD_LENS) {
		if (node[k] != null)
			node[k] = clip_field(node[k], maxlen);
	}
	return node;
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
	let s = replace(trim(str(input ?? '')), /[[:space:]]+/g, '');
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
	if (net == null)
		return null;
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
	if (net == null)
		return null;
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

	let has_scheme = (match(text, /(vmess|vless|trojan|ss):\/\//i) != null);
	let expanded = has_scheme ? text : base64_decode(text);
	if (expanded === '')
		expanded = text;

	let nodes = [];
	dropped_nodes = 0;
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
			push(nodes, sanitize_node_fields(node));
		else if (match(line, /^[A-Za-z][A-Za-z0-9+.\-]*:\/\//) != null)
			dropped_nodes++;
	}
	return nodes;
}

function parse_http_headers(raw) {
	let headers = {};
	for (let line in split(str(raw ?? ''), /\r?\n/)) {
		let idx = index(line, ':');
		if (idx <= 0)
			continue;
		let name = lc(trim(substr(line, 0, idx)));
		let value = trim(substr(line, idx + 1));
		if (name !== '')
			headers[name] = value;
	}
	return headers;
}

function resolve_redirect_url(current_url, location) {
	let loc = trim(str(location ?? ''));
	if (loc === '')
		return '';
	if (match(loc, /^https?:\/\//i) != null)
		return loc;
	// 仅支持绝对 http(s) 重定向目标；不跟随相对/协议相对/其他 scheme，避免绕过校验。
	return '';
}

function fetch_subscription(url, sub_id) {
	fs.mkdir(RUNTIME_DIR, 0o755);
	let safe_id = replace(str(sub_id), /[^A-Za-z0-9_-]/g, '_');
	if (safe_id === '')
		safe_id = 'default';
	let tmp_file = `${RUNTIME_DIR}/sub_${safe_id}.tmp`;
	let hdr_file = `${RUNTIME_DIR}/sub_${safe_id}.hdr`;
	let code_file = `${RUNTIME_DIR}/sub_${safe_id}.code`;
	let has_curl = fs.stat('/usr/bin/curl') || fs.stat('/bin/curl');
	let has_wget = fs.stat('/usr/bin/wget') || fs.stat('/bin/wget');
	let has_uclient = fs.stat('/bin/uclient-fetch') || fs.stat('/usr/bin/uclient-fetch');

	if (!has_curl && !has_wget && !has_uclient)
		return { ok: false, err: '未检测到 curl/wget/uclient-fetch' };

	let current_url = trim(str(url ?? ''));
	for (let hop = 0; hop <= 5; hop++) {
		if (!is_http_url(current_url)) {
			for (let f in [tmp_file, hdr_file, code_file]) { if (fs.stat(f)) fs.unlink(f); }
			return { ok: false, err: '订阅地址无效或重定向目标不允许（仅支持 http/https，且禁止 localhost/内网地址）' };
		}

		for (let f in [tmp_file, hdr_file, code_file]) { if (fs.stat(f)) fs.unlink(f); }

		let http_code = 0;
		let rc = 1;
		if (has_curl) {
			let cmd = sprintf(
				'curl -sS --proto "=http,https" --connect-timeout 15 --max-time 60 --max-filesize %d -o %s -D %s -w "%%{http_code}" --max-redirs 0 %s >%s 2>/dev/null',
				MAX_SUB_BYTES,
				shell_quote(tmp_file),
				shell_quote(hdr_file),
				shell_quote(current_url),
				shell_quote(code_file)
			);
			rc = system(cmd);
			let code_raw = trim(fs.readfile(code_file) ?? '');
			http_code = int(code_raw);
			if (http_code != http_code)
				http_code = 0;
		} else if (has_wget) {
			// wget: 通过 -S 把响应头写入 stderr（重定向到 hdr_file），--max-redirect=0 禁止自动跟随。
			let cmd = sprintf(
				'wget -S --max-redirect=0 -T 60 -O %s %s >%s 2>%s',
				shell_quote(tmp_file),
				shell_quote(current_url),
				shell_quote(code_file),
				shell_quote(hdr_file)
			);
			rc = system(cmd);
			let hdr = str(fs.readfile(hdr_file) ?? '');
			let m = match(hdr, /HTTP\/[0-9.]+[[:space:]]+([0-9]{3})/);
			if (m && m[1] != null)
				http_code = int(m[1]);
			if (http_code != http_code)
				http_code = 0;
			// wget 返回非 0 也可能是 3xx（因为 max-redirect=0），有 Location 时按重定向处理。
			if (http_code == 0 && rc === 0)
				http_code = 200;
		} else {
			// uclient-fetch：无可靠头部/状态码控制；禁用自动重定向，避免 SSRF 绕过。
			// 若服务端返回 3xx，uclient-fetch 可能失败；此时无法安全跟随，返回明确错误。
			let cmd = sprintf(
				'uclient-fetch -q -T 60 --max-redirect=0 -O %s %s >/dev/null 2>%s',
				shell_quote(tmp_file),
				shell_quote(current_url),
				shell_quote(hdr_file)
			);
			rc = system(cmd);
			http_code = (rc === 0) ? 200 : 0;
		}

		if (http_code >= 301 && http_code <= 308 && http_code !== 304) {
			if (hop >= 5) {
				for (let f in [tmp_file, hdr_file, code_file]) { if (fs.stat(f)) fs.unlink(f); }
				return { ok: false, err: '订阅重定向次数过多' };
			}
			let headers = parse_http_headers(fs.readfile(hdr_file) ?? '');
			let loc = resolve_redirect_url(current_url, headers.location ?? '');
			if (loc === '' || !is_http_url(loc)) {
				for (let f in [tmp_file, hdr_file, code_file]) { if (fs.stat(f)) fs.unlink(f); }
				return { ok: false, err: '订阅重定向目标无效或不允许（仅支持 http/https，且禁止 localhost/内网地址）' };
			}
			current_url = loc;
			continue;
		}

		// 无 curl/wget 时若被 3xx 拒绝，给出明确提示
		if (!has_curl && !has_wget && rc !== 0) {
			for (let f in [tmp_file, hdr_file, code_file]) { if (fs.stat(f)) fs.unlink(f); }
			return { ok: false, err: '拉取订阅失败（可能遇到重定向；当前系统缺少 curl/wget，无法安全跟随重定向）' };
		}

		let stf = fs.stat(tmp_file);
		if (rc !== 0 || http_code < 200 || http_code >= 300 || !stf || stf.type !== 'file' || (stf.size ?? 0) === 0 || (stf.size ?? 0) > MAX_SUB_BYTES) {
			for (let f in [tmp_file, hdr_file, code_file]) { if (fs.stat(f)) fs.unlink(f); }
			return { ok: false, err: '拉取订阅失败或内容为空/超限' };
		}

		try { fs.chmod(tmp_file, 0o600); } catch (e) { }
		let content = fs.readfile(tmp_file) ?? '';
		for (let f in [tmp_file, hdr_file, code_file]) { if (fs.stat(f)) fs.unlink(f); }
		return { ok: true, content: content };
	}

	for (let f in [tmp_file, hdr_file, code_file]) { if (fs.stat(f)) fs.unlink(f); }
	return { ok: false, err: '订阅重定向次数过多' };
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

function now_datetime() {
	let tmp = `${RUNTIME_DIR}/ts_full.tmp`;
	fs.mkdir(RUNTIME_DIR, 0o755);
	let rc = system(`date "+%Y-%m-%d %H:%M:%S" >${shell_quote(tmp)} 2>/dev/null`);
	let ts = '';
	if (rc === 0 && fs.stat(tmp))
		ts = trim(fs.readfile(tmp) ?? '');
	if (fs.stat(tmp))
		fs.unlink(tmp);
	return ts !== '' ? ts : now_timestamp();
}

function read_sub_status() {
	let raw = trim(fs.readfile(STATUS_FILE) ?? '');
	if (raw === '')
		return { running: false, ok: null, message: '' };
	try {
		let obj = json(raw);
		if (type(obj) !== 'object')
			return { running: false, ok: null, message: '' };
		return obj;
	} catch (e) {
		return { running: false, ok: null, message: '' };
	}
}

function write_sub_status(obj) {
	let tmp = STATUS_FILE + '.tmp';
	try { fs.mkdir('/tmp'); } catch (e) { }
	fs.writefile(tmp, sprintf('%J', obj));
	fs.rename(tmp, STATUS_FILE);
}

function read_backoff_state() {
	let raw = trim(fs.readfile(BACKOFF_FILE) ?? '');
	if (raw === '')
		return {};
	try {
		let obj = json(raw);
		return (type(obj) === 'object' && obj != null) ? obj : {};
	} catch (e) {
		return {};
	}
}

function write_backoff_state(obj) {
	fs.mkdir(RUNTIME_DIR, 0o755);
	let tmp = BACKOFF_FILE + '.tmp';
	fs.writefile(tmp, sprintf('%J', obj ?? {}));
	fs.rename(tmp, BACKOFF_FILE);
}

function backoff_key(sub_id) {
	return (sub_id && sub_id !== '') ? ('sub:' + sub_id) : 'all';
}

function backoff_remaining(key) {
	let st = read_backoff_state();
	let ent = st[key];
	if (type(ent) !== 'object' || ent == null)
		return 0;
	let until = int(ent.next_allowed_at ?? 0);
	let nowts = time();
	let rem = until - nowts;
	return rem > 0 ? rem : 0;
}

function backoff_mark_failure(key, reason) {
	let st = read_backoff_state();
	let ent = (type(st[key]) === 'object' && st[key] != null) ? st[key] : {};
	let fails = int(ent.fail_count ?? 0) + 1;
	let delay = BACKOFF_BASE_SEC;
	for (let i = 1; i < fails && delay < BACKOFF_MAX_SEC; i++)
		delay = delay * 2;
	if (delay > BACKOFF_MAX_SEC)
		delay = BACKOFF_MAX_SEC;
	let nowts = time();
	st[key] = {
		fail_count: fails,
		last_error: str(reason ?? ''),
		last_fail_at: nowts,
		next_allowed_at: nowts + delay
	};
	write_backoff_state(st);
	return delay;
}

function backoff_clear(key) {
	let st = read_backoff_state();
	if (st[key] != null) {
		delete st[key];
		write_backoff_state(st);
	}
}

function trigger_reload_best_effort() {
	let cursor = uci.cursor();
	let enabled = trim(str(cursor.get(NAME, 'global', 'enabled') ?? '0'));
	if (enabled === '1')
		system("/etc/init.d/manaray reload >/dev/null 2>&1");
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
	let current_id = trim(str(cursor.get(NAME, 'global', 'current_node') ?? ''));
	let current_old = null;
	cursor.foreach(NAME, 'node', function(s) {
		if (s.sub_id === sub_id && s['.name']) {
			push(old_nodes, s['.name']);
			if (s['.name'] === current_id)
				current_old = cursor.get_all(NAME, current_id);
		}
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

	// 当前节点若来自本订阅：优先按备注精确匹配、其次按协议/地址/端口迁移到新 section，
	// 找不到则清空引用，避免悬空 current_node 导致生成失败、服务起不来
	if (current_old != null) {
		let found_any = null;
		let found_exact = null;
		cursor.foreach(NAME, 'node', function(s) {
			if (s.sub_id !== sub_id)
				return;
			if (str(s.protocol ?? '') === str(current_old.protocol ?? '') &&
				str(s.address ?? '') === str(current_old.address ?? '') &&
				str(s.port ?? '') === str(current_old.port ?? '')) {
				if (found_any == null)
					found_any = s['.name'];
				if (str(s.remark ?? '') === str(current_old.remark ?? ''))
					found_exact = s['.name'];
			}
		});
		cursor.set(NAME, 'global', 'current_node', found_exact ?? found_any ?? '');
	}
	if (dropped_nodes > 0)
		system(sprintf('logger -t manaray-sub %s', shell_quote(`订阅 ${sub_id} 更新有 ${dropped_nodes} 个不支持/无效节点被丢弃`)));

	let ts = now_timestamp();
	cursor.set(NAME, sub_id, 'node_count', str(imported));
	cursor.set(NAME, sub_id, 'last_update', ts);
	let committed = cursor.commit(NAME);
	if (!committed) {
		fs.rmdir(lock_dir);
		return { ok: false, err: `订阅 ${sub_id} 节点已解析但 UCI 提交失败` };
	}

	// 匿名 section 的 cfg 名在提交后按文件顺序重新编号：用新 cursor 按
	// url/name 找回订阅 section 的新名，回写节点 sub_id，并把 current_node
	// 修正为新名（找不到则清空），避免悬空到已不存在的旧名上
	{
		let fresh = uci.cursor();
		let fresh_sub = null;
		fresh.foreach(NAME, 'subscribe', function(s) {
			if (fresh_sub == null && str(s.url ?? '') === str(sub_cfg.url ?? '') && str(s.name ?? '') === str(sub_cfg.name ?? ''))
				fresh_sub = s['.name'];
		});
		let changed = false;
		if (fresh_sub != null && fresh_sub !== sub_id) {
			fresh.foreach(NAME, 'node', function(s) {
				if (s.sub_id === sub_id) {
					fresh.set(NAME, s['.name'], 'sub_id', fresh_sub);
					changed = true;
				}
			});
			sub_id = fresh_sub;
		}
		if (current_old != null) {
			let found_any = null;
			let found_exact = null;
			fresh.foreach(NAME, 'node', function(s) {
				if (s.sub_id !== sub_id)
					return;
				if (str(s.protocol ?? '') === str(current_old.protocol ?? '') &&
					str(s.address ?? '') === str(current_old.address ?? '') &&
					str(s.port ?? '') === str(current_old.port ?? '')) {
					if (found_any == null)
						found_any = s['.name'];
					if (str(s.remark ?? '') === str(current_old.remark ?? ''))
						found_exact = s['.name'];
				}
			});
			let target = found_exact ?? found_any ?? '';
			if (trim(str(fresh.get(NAME, 'global', 'current_node') ?? '')) !== target) {
				fresh.set(NAME, 'global', 'current_node', target);
				changed = true;
			}
		}
		if (changed)
			fresh.commit(NAME);
	}

	system(sprintf('logger -t manaray-sub %s', shell_quote(`订阅 ${sub_id} 更新成功，导入 ${imported} 个节点`)));
	fs.rmdir(lock_dir);
	return { ok: true, count: imported, updated: ts, dropped: dropped_nodes };
}

function main() {
	let mode = lc(trim(str(ARGV[0] ?? '')));
	let target_id = trim(str(ARGV[1] ?? ''));
	let force = false;
	for (let i = 0; i < length(ARGV ?? []); i++) {
		if (str(ARGV[i]) === '--force')
			force = true;
	}
	if (target_id === '--force')
		target_id = '';

	if (mode === 'status') {
		print(sprintf('%J', read_sub_status()));
		return 0;
	}

	let cursor = uci.cursor();
	let started_at = now_datetime();

	if (mode === 'update') {
		if (!is_valid_id(target_id)) {
			warn('无效的订阅 ID\n');
			write_sub_status({ running: false, ok: false, code: 2, sub_id: '', count: 0, updated: '', message: '无效的订阅 ID', started_at: started_at, finished_at: now_datetime() });
			return 2;
		}
		let sub_cfg = cursor.get_all(NAME, target_id);
		if (!sub_cfg || sub_cfg['.type'] !== 'subscribe') {
			warn('订阅不存在\n');
			write_sub_status({ running: false, ok: false, code: 2, sub_id: target_id, count: 0, updated: '', message: '订阅不存在', started_at: started_at, finished_at: now_datetime() });
			return 2;
		}
		let bkey = backoff_key(target_id);
		let rem = backoff_remaining(bkey);
		if (rem > 0 && !force) {
			let msg = `订阅更新冷却中，请 ${rem} 秒后重试（可手动强制重试）`;
			warn(msg + '\n');
			write_sub_status({ running: false, ok: false, code: 29, sub_id: target_id, count: 0, updated: '', message: msg, cooldown_sec: rem, started_at: started_at, finished_at: now_datetime() });
			return 1;
		}
		write_sub_status({ running: true, ok: null, code: 0, sub_id: target_id, count: 0, updated: '', message: '订阅更新中...', started_at: started_at, finished_at: '' });
		let res = update_one_sub(cursor, target_id, sub_cfg);
		if (!res.ok) {
			let delay = backoff_mark_failure(bkey, res.err);
			let msg = res.err + `（已进入冷却 ${delay}s）`;
			warn(msg + '\n');
			write_sub_status({ running: false, ok: false, code: 1, sub_id: target_id, count: 0, updated: '', message: msg, cooldown_sec: delay, started_at: started_at, finished_at: now_datetime() });
			return 1;
		}
		backoff_clear(bkey);
		let msg = `订阅更新完成（导入 ${res.count} 个节点）`;
		print(`imported=${res.count} updated=${res.updated} dropped=${res.dropped ?? 0}\n`);
		trigger_reload_best_effort();
		write_sub_status({ running: false, ok: true, code: 0, sub_id: target_id, count: res.count ?? 0, updated: res.updated ?? '', message: msg, started_at: started_at, finished_at: now_datetime() });
		return 0;
	}

	if (mode === 'update-all') {
		write_sub_status({ running: true, ok: null, code: 0, sub_id: '', count: 0, updated: '', message: '全部订阅更新中...', started_at: started_at, finished_at: '' });
		let subs = [];
		cursor.foreach(NAME, 'subscribe', function(s) {
			if (s['.name'] && str(s.enabled ?? '1') !== '0')
				push(subs, { id: s['.name'], cfg: s });
		});

		if (length(subs) === 0) {
			print('no enabled subscriptions\n');
			write_sub_status({ running: false, ok: true, code: 0, sub_id: '', count: 0, updated: '', message: '没有启用的订阅', started_at: started_at, finished_at: now_datetime() });
			return 0;
		}

		let ok_cnt = 0;
		let fail_cnt = 0;
		let skip_cnt = 0;
		for (let item in subs) {
			let bkey = backoff_key(item.id);
			let rem = backoff_remaining(bkey);
			if (rem > 0 && !force) {
				skip_cnt++;
				warn(`订阅 ${item.id} 冷却中，跳过（剩余 ${rem}s）\n`);
				continue;
			}
			let res = update_one_sub(cursor, item.id, item.cfg);
			if (res.ok) {
				backoff_clear(bkey);
				ok_cnt++;
			} else {
				backoff_mark_failure(bkey, res.err);
				fail_cnt++;
			}
		}
		let msg = `全部订阅更新完成：成功 ${ok_cnt}，失败 ${fail_cnt}，冷却跳过 ${skip_cnt}`;
		print(`ok=${ok_cnt} fail=${fail_cnt} skip=${skip_cnt}\n`);
		if (ok_cnt > 0)
			trigger_reload_best_effort();
		let ok = (fail_cnt === 0);
		write_sub_status({ running: false, ok: ok, code: (ok ? 0 : 1), sub_id: '', count: ok_cnt, updated: now_datetime(), message: msg, started_at: started_at, finished_at: now_datetime() });
		return (ok_cnt > 0 || (fail_cnt === 0 && skip_cnt === 0)) ? 0 : 1;
	}

	warn('用法: sub_update.uc <update <sub_id>|update-all|status>\n');
	return 2;
}

exit(main());



