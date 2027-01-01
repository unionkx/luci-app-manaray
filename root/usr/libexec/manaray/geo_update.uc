#!/usr/bin/env ucode
'use strict';

import * as fs from 'fs';
import * as uci from 'uci';

const NAME = 'manaray';
const RUNTIME_DIR = '/var/etc/manaray';
const DEFAULT_ASSET_DIR = '/usr/share/xray';
const MIN_VALID_BYTES = 1024;
const STATUS_FILE = '/tmp/manaray-geo-update.json';
const BACKOFF_FILE = `${RUNTIME_DIR}/geo_backoff.json`;
const BACKOFF_BASE_SEC = 60;
const BACKOFF_MAX_SEC = 3600;

const URLS = {
	'v2raya-dist-rules-dat': {
		geoip: 'https://raw.githubusercontent.com/v2rayA/dist-v2ray-rules-dat/master/geoip.dat',
		geosite: 'https://raw.githubusercontent.com/v2rayA/dist-v2ray-rules-dat/master/geosite.dat'
	}
};

function str(v) {
	if (v == null)
		return '';
	return '' + v;
}
function trim(s) {
	return replace(str(s), /^[ \t\r\n]+|[ \t\r\n]+$/g, '');
}
function lower(s) {
	s = str(s);
	let out = '';
	for (let i = 0; i < length(s); i++) {
		let ch = substr(s, i, 1);
		let code = ord(ch);
		if (code >= 65 && code <= 90)
			out += chr(code + 32);
		else
			out += ch;
	}
	return out;
}
function shell_quote(s) {
	return "'" + replace(str(s), /'/g, "'\\''") + "'";
}

function resolve_asset_dir(cursor) {
	let dir = trim(str((cursor.get(NAME, 'global', 'asset_dir')) ?? DEFAULT_ASSET_DIR));
	return dir !== '' ? dir : DEFAULT_ASSET_DIR;
}

function resolve_source(cursor) {
	let s = trim(str(cursor.get(NAME, 'rules', 'geo_source') ?? ''));
	return URLS[s] ? s : 'v2raya-dist-rules-dat';
}

function file_exists(path) {
	let st = fs.stat(path);
	return !!(st && st.type === 'file');
}
function file_size(path) {
	let st = fs.stat(path);
	return (st && st.type === 'file') ? int(st.size) : 0;
}
function ensure_dir(path) {
	let r = fs.stat(path);
	if (r && r.type === 'directory')
		return true;
	return system(`/bin/mkdir -p ${shell_quote(path)}`) === 0;
}
function now() {
	return trim(fs.popen("date '+%Y-%m-%d %H:%M:%S' 2>/dev/null")?.read?.('all') ?? '');
}

function write_status(obj) {
	try {
		fs.mkdir('/tmp');
	} catch (e) { }
	let tmp = STATUS_FILE + '.tmp';
	fs.writefile(tmp, sprintf('%J', obj));
	fs.rename(tmp, STATUS_FILE);
}

function read_status() {
	let raw = trim(fs.readfile(STATUS_FILE) ?? '');
	if (raw === '')
		return { running: false, ok: null, message: '' };
	try {
		let obj = json(raw);
		if (type(obj) !== 'object' || obj == null)
			return { running: false, ok: null, message: '' };
		return obj;
	} catch (e) {
		return { running: false, ok: null, message: '' };
	}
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

function backoff_key(kind) {
	return 'geo:' + str(kind ?? 'all');
}

function backoff_remaining(kind) {
	let st = read_backoff_state();
	let key = backoff_key(kind);
	let ent = st[key];
	if (type(ent) !== 'object' || ent == null)
		return 0;
	let rem = int(ent.next_allowed_at ?? 0) - time();
	return rem > 0 ? rem : 0;
}

function backoff_mark_failure(kind, reason) {
	let st = read_backoff_state();
	let key = backoff_key(kind);
	let ent = (type(st[key]) === 'object' && st[key] != null) ? st[key] : {};
	let fails = int(ent.fail_count ?? 0) + 1;
	let delay = BACKOFF_BASE_SEC;
	for (let i = 1; i < fails && delay < BACKOFF_MAX_SEC; i++)
		delay = delay * 2;
	if (delay > BACKOFF_MAX_SEC)
		delay = BACKOFF_MAX_SEC;
	let nowts = time();
	st[key] = { fail_count: fails, last_error: str(reason ?? ''), last_fail_at: nowts, next_allowed_at: nowts + delay };
	write_backoff_state(st);
	return delay;
}

function backoff_clear(kind) {
	let st = read_backoff_state();
	let key = backoff_key(kind);
	if (st[key] != null) {
		delete st[key];
		write_backoff_state(st);
	}
}

function run_cmd(argv) {
	let cmd = '';
	for (let i = 0; i < length(argv); i++) {
		if (i > 0) cmd += ' ';
		cmd += shell_quote(argv[i]);
	}
	let out = fs.popen(cmd + ' 2>&1');
	let text = out ? (out.read('all') ?? '') : '';
	let rc = out ? out.close() : 1;
	let code = 1;
	if (type(rc) === 'int')
		code = rc;
	else if (type(rc) === 'object' && rc != null) {
		if (rc.exitcode != null)
			code = int(rc.exitcode);
		else if (rc.code != null)
			code = int(rc.code);
		else if (rc.status != null)
			code = int(rc.status);
	}
	if (code !== 0 && type(rc) === 'object' && rc != null && rc.error) {
		text = (text ? (text + '\n') : '') + 'popen error: ' + str(rc.error);
	}
	return { code: code, output: trim(text) };
}

function find_bin(candidates) {
	for (let p in candidates) {
		let st = fs.stat(p);
		if (st && st.type === 'file')
			return p;
	}
	return null;
}

function download(url, out_path, min_bytes) {
	let min = (min_bytes != null) ? min_bytes : MIN_VALID_BYTES;
	let curl_bin = find_bin(['/usr/bin/curl', '/bin/curl']);
	let wget_bin = find_bin(['/usr/bin/wget', '/bin/wget']);
	let uclient_bin = find_bin(['/usr/bin/uclient-fetch', '/bin/uclient-fetch']);
	let res;
	if (curl_bin) {
		res = run_cmd([curl_bin, '-fL', '--connect-timeout', '15', '--retry', '1', '--max-time', '120', '-A', 'ManaRay/uci', '-o', out_path, url]);
		if (res.code === 0 && file_size(out_path) >= min)
			return { ok: true, tool: 'curl', code: 0, output: res.output };
		try { fs.unlink(out_path); } catch (e) { }
		if (!wget_bin && !uclient_bin)
			return { ok: false, tool: 'curl', code: res.code, output: res.output };
	}
	if (wget_bin) {
		res = run_cmd([wget_bin, '-q', '-T', '20', '-t', '2', '-O', out_path, url]);
		if (res.code === 0 && file_size(out_path) >= min)
			return { ok: true, tool: 'wget', code: 0, output: res.output };
		try { fs.unlink(out_path); } catch (e) { }
		if (!uclient_bin)
			return { ok: false, tool: 'wget', code: res.code, output: res.output };
	}
	if (uclient_bin) {
		res = run_cmd([uclient_bin, '-q', '-T', '60', '-O', out_path, url]);
		if (res.code === 0 && file_size(out_path) >= min)
			return { ok: true, tool: 'uclient-fetch', code: 0, output: res.output };
		try { fs.unlink(out_path); } catch (e) { }
		return { ok: false, tool: 'uclient-fetch', code: res.code, output: res.output };
	}
	return { ok: false, tool: 'none', code: 127, output: 'curl/wget/uclient-fetch not found' };
}

function compute_sha256(path) {
	for (let cand in [ '/usr/bin/sha256sum', '/bin/sha256sum', 'sha256sum' ]) {
		let res = run_cmd([cand, path]);
		if (res.code === 0) {
			let tok = split(res.output, /[[:space:]]+/)[0] ?? '';
			if (match(tok, /^[0-9a-fA-F]{64}$/) != null)
				return lower(tok);
		}
	}
	return null;
}

function verify_sha256(url, local_path) {
	let sum_path = local_path + '.sha256sum';
	let dl = download(url + '.sha256sum', sum_path, 64);
	if (!dl.ok)
		return false;
	let raw = trim(fs.readfile(sum_path) ?? '');
	try { fs.unlink(sum_path); } catch (e) { }
	let expect = lower(split(raw, /[[:space:]]+/)[0] ?? '');
	if (match(expect, /^[0-9a-f]{64}$/) == null)
		return false;
	let actual = compute_sha256(local_path);
	return actual != null && actual === expect;
}

function validate_with_xray(kind, candidate_tmp, asset_dir, cursor) {
	let xray_bin = trim(str(cursor.get(NAME, 'global', 'xray_bin') ?? '/usr/bin/xray'));
	if (xray_bin === '' || !fs.stat(xray_bin))
		return { ok: true, skip: true };
	let staging = RUNTIME_DIR + '/geo-test';
	if (!ensure_dir(staging))
		return { ok: true, skip: true };
	let filename = (kind === 'geoip') ? 'geoip.dat' : 'geosite.dat';
	let other = (kind === 'geoip') ? 'geosite.dat' : 'geoip.dat';
	system(sprintf('rm -f %s %s %s %s', shell_quote(staging + '/' + filename), shell_quote(staging + '/' + other), shell_quote(staging + '/test.json'), shell_quote(staging + '/test.out')));
	system(sprintf('ln -s %s %s', shell_quote(candidate_tmp), shell_quote(staging + '/' + filename)));
	let has_other = file_exists(asset_dir + '/' + other);
	if (has_other)
		system(sprintf('ln -s %s %s', shell_quote(asset_dir + '/' + other), shell_quote(staging + '/' + other)));
	let rules = [];
	if (has_other)
		push(rules, { type: 'field', domain: [ 'geosite:cn' ], outboundTag: 'direct' });
	if (kind === 'geoip' || has_other)
		push(rules, { type: 'field', ip: [ 'geoip:cn' ], outboundTag: 'direct' });
	if (kind === 'geosite' && !has_other)
		push(rules, { type: 'field', domain: [ 'geosite:cn' ], outboundTag: 'direct' });
	let test_cfg = {
		inbounds: [],
		outbounds: [ { tag: 'direct', protocol: 'freedom' } ],
		routing: { domainStrategy: 'IPIfNonMatch', rules: rules }
	};
	let cfg_path = staging + '/test.json';
	let ok = false;
	if (fs.writefile(cfg_path, sprintf('%.2J\n', test_cfg))) {
		let cmd = sprintf('XRAY_LOCATION_ASSET=%s %s run -test -c %s >%s 2>&1', shell_quote(staging), shell_quote(xray_bin), shell_quote(cfg_path), shell_quote(staging + '/test.out'));
		ok = (system(cmd) === 0);
	}
	system(sprintf('rm -f %s %s %s %s', shell_quote(staging + '/' + filename), shell_quote(staging + '/' + other), shell_quote(cfg_path), shell_quote(staging + '/test.out')));
	return { ok: ok };
}

function log_info(msg) {
	system(`/usr/bin/logger -t manaray-geo -p daemon.info ${shell_quote(str(msg))}`);
}
function log_err(msg) {
	system(`/usr/bin/logger -t manaray-geo -p daemon.err ${shell_quote(str(msg))}`);
}

function update_file(kind, filename) {
	let cursor = uci.cursor();
	let source = resolve_source(cursor);
	let asset_dir = resolve_asset_dir(cursor);


	let urls = URLS[source];
	let url = urls ? urls[kind] : null;
	if (!url)
		return { ok: false, code: 2, message: '未知更新源或该源不支持此类型: ' + source + '/' + kind };

	if (!ensure_dir(asset_dir))
		return { ok: false, code: 3, message: '无法创建资产目录: ' + asset_dir };

	let dest = asset_dir + '/' + filename;
	let tmp = dest + '.tmp';
	try { fs.unlink(tmp); } catch (e) { }

	log_info(`downloading ${kind} from ${source}: ${url}`);
	let dl = download(url, tmp);
	if (!dl.ok) {
		try { fs.unlink(tmp); } catch (e) { }
		let msg = `${kind} 下载失败（${source}, ${dl.tool}）: ${dl.output || ('exit=' + dl.code)}`;
		log_err(msg);
		return { ok: false, code: dl.code || 4, message: msg };
	}

	let sz = file_size(tmp);
	if (sz < MIN_VALID_BYTES) {
		try { fs.unlink(tmp); } catch (e) { }
		let msg = `${kind} 文件过小，已拒绝应用: ${sz} bytes`;
		log_err(msg);
		return { ok: false, code: 5, message: msg };
	}

	if (!verify_sha256(url, tmp)) {
		try { fs.unlink(tmp); } catch (e) { }
		let msg = `${kind} sha256 校验失败，已拒绝应用`;
		log_err(msg);
		return { ok: false, code: 7, message: msg };
	}

	let val = validate_with_xray(kind, tmp, asset_dir, cursor);
	if (!val.ok) {
		try { fs.unlink(tmp); } catch (e) { }
		let msg = `${kind} 未通过 xray run -test 校验，已拒绝应用`;
		log_err(msg);
		return { ok: false, code: 8, message: msg };
	}

	// 同一文件系统上的 rename 覆盖目标是原子的，失败时旧文件保持不变
	if (!fs.rename(tmp, dest)) {
		try { fs.unlink(tmp); } catch (e) { }
		let msg = `${kind} 写入失败: ${dest}`;
		log_err(msg);
		return { ok: false, code: 6, message: msg };
	}

	let msg = `${kind} 更新成功（${source}，${sz} bytes）`;
	log_info(msg);
	return { ok: true, code: 0, message: msg, source: source, path: dest, bytes: sz };
}

function run_update(kind, force) {
	let rem = backoff_remaining(kind);
	if (rem > 0 && !force) {
		let msg = ((kind === 'geoip') ? 'GeoIP' : 'GeoSite') + ` 更新冷却中，请 ${rem} 秒后重试（可手动强制重试）`;
		write_status({ running: false, kind: kind, source: '', ok: false, code: 29, message: msg, cooldown_sec: rem, started_at: now(), finished_at: now() });
		return { ok: false, code: 29, message: msg, cooldown_sec: rem };
	}
	let filename = (kind === 'geoip') ? 'geoip.dat' : 'geosite.dat';
	write_status({ running: true, kind: kind, source: '', ok: null, message: (kind === 'geoip' ? 'GeoIP' : 'GeoSite') + ' 更新中...', started_at: now(), finished_at: '' });
	let res = update_file(kind, filename);
	if (res.ok)
		backoff_clear(kind);
	else
		res.cooldown_sec = backoff_mark_failure(kind, res.message ?? '');
	let msg = res.message ?? '';
	if (!res.ok && res.cooldown_sec)
		msg = msg + `（已进入冷却 ${res.cooldown_sec}s）`;
	res.message = msg;
	write_status({
		running: false,
		kind: kind,
		source: res.source ?? '',
		ok: !!res.ok,
		code: res.code ?? 0,
		message: msg,
		path: res.path ?? '',
		bytes: res.bytes ?? 0,
		cooldown_sec: res.cooldown_sec ?? 0,
		started_at: read_status().started_at ?? now(),
		finished_at: now()
	});
	return res;
}

function main(argv) {
	let action = (length(argv) > 0) ? argv[0] : '';
	let force = false;
	for (let i = 0; i < length(argv ?? []); i++) {
		if (str(argv[i]) === '--force')
			force = true;
	}
	if (action === 'status') {
		print(sprintf('%J', read_status()));
		return 0;
	}
	if (action !== 'geoip' && action !== 'geosite' && action !== 'all') {
		print('用法: geo_update.uc <geoip|geosite|all|status> [--force]\n');
		return 2;
	}

	// prevent concurrent runs（状态超过 10 分钟未更新视为僵死，允许接管）
	let st = read_status();
	if (st && st.running) {
		let fst = fs.stat(STATUS_FILE);
		let stale = !!(fst && fst.mtime && (time() - fst.mtime) > 600);
		if (!stale) {
			print('Geo 更新正在进行中，请稍候');
			return 3;
		}
	}

	if (action === 'all') {
		let started_at = now();
		write_status({ running: true, kind: 'all', source: '', ok: null, message: 'GeoIP/GeoSite 更新中...', started_at: started_at, finished_at: '' });
		let r1;
		let r2;
		let rem1 = backoff_remaining('geoip');
		let rem2 = backoff_remaining('geosite');
		if (rem1 > 0 && !force)
			r1 = { ok: false, code: 29, message: `geoip 更新冷却中，跳过（剩余 ${rem1}s）`, bytes: 0 };
		else {
			r1 = update_file('geoip', 'geoip.dat');
			if (r1.ok) backoff_clear('geoip'); else r1.cooldown_sec = backoff_mark_failure('geoip', r1.message ?? '');
			if (!r1.ok && r1.cooldown_sec) r1.message = (r1.message ?? '') + `（已进入冷却 ${r1.cooldown_sec}s）`;
		}
		if (rem2 > 0 && !force)
			r2 = { ok: false, code: 29, message: `geosite 更新冷却中，跳过（剩余 ${rem2}s）`, bytes: 0 };
		else {
			r2 = update_file('geosite', 'geosite.dat');
			if (r2.ok) backoff_clear('geosite'); else r2.cooldown_sec = backoff_mark_failure('geosite', r2.message ?? '');
			if (!r2.ok && r2.cooldown_sec) r2.message = (r2.message ?? '') + `（已进入冷却 ${r2.cooldown_sec}s）`;
		}
		let ok = !!(r1.ok && r2.ok);
		write_status({
			running: false, kind: 'all',
			source: r2.source ?? r1.source ?? '',
			ok: ok, code: ok ? 0 : ((r1.code && r1.code !== 0) ? r1.code : (r2.code ?? 1)),
			message: (r1.message ?? '') + '；' + (r2.message ?? ''),
			path: '', bytes: (r1.bytes ?? 0) + (r2.bytes ?? 0),
			started_at: started_at, finished_at: now()
		});
		print((r1.message ?? '') + '\n' + (r2.message ?? '') + '\n');
		return ok ? 0 : 1;
	}

	let res = run_update(action, force);
	print(res.message + '\n');
	return res.ok ? 0 : 1;
}

exit(main(ARGV ?? []));
