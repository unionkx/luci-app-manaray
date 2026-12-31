#!/usr/bin/env ucode
'use strict';

import * as fs from 'fs';
import * as uci from 'uci';

const NAME = 'manaray';
const RUNTIME_DIR = '/var/etc/manaray';
const DEFAULT_ASSET_DIR = '/usr/share/xray';
const MIN_VALID_BYTES = 1024;
const STATUS_FILE = '/tmp/manaray-geo-update.json';

const URLS = {
	'xray-rules-dat': {
		geoip: 'https://github.com/XTLS/Xray-rules-dat/releases/latest/download/geoip.dat',
		geosite: 'https://github.com/XTLS/Xray-rules-dat/releases/latest/download/geosite.dat'
	},
	'v2raya-dist-rules-dat': {
		geoip: 'https://raw.githubusercontent.com/v2rayA/dist-v2ray-rules-dat/master/geoip.dat',
		geosite: 'https://raw.githubusercontent.com/v2rayA/dist-v2ray-rules-dat/master/geosite.dat'
	},
	'domain-list-community': {
		geosite: 'https://github.com/v2fly/domain-list-community/releases/latest/download/dlc.dat'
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
	let src = lower(trim(str((cursor.get(NAME, 'rules', 'geo_source')) ?? 'xray-rules-dat')));
	if (src === 'xray-rules-dat' || src === 'domain-list-community' || src === 'v2raya-dist-rules-dat')
		return src;
	return 'xray-rules-dat';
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
	let obj = json(raw);
	if (type(obj) !== 'object')
		return { running: false, ok: null, message: '' };
	return obj;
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

function download(url, out_path) {
	let has_curl = fs.stat('/usr/bin/curl')?.type === 'file' || fs.stat('/bin/curl')?.type === 'file';
	let has_wget = fs.stat('/usr/bin/wget')?.type === 'file' || fs.stat('/bin/wget')?.type === 'file';
	let res;
	if (has_curl) {
		res = run_cmd(['/usr/bin/curl', '-fL', '--connect-timeout', '15', '--retry', '1', '--max-time', '120', '-A', 'ManaRay/uci', '-o', out_path, url]);
		if (res.code === 0 && file_size(out_path) >= MIN_VALID_BYTES)
			return { ok: true, tool: 'curl', code: 0, output: res.output };
		try { fs.unlink(out_path); } catch (e) { }
		if (!has_wget)
			return { ok: false, tool: 'curl', code: res.code, output: res.output };
	}
	if (has_wget) {
		res = run_cmd(['/usr/bin/wget', '-q', '--no-check-certificate', '-T', '20', '-t', '2', '-O', out_path, url]);
		if (res.code === 0 && file_size(out_path) >= MIN_VALID_BYTES)
			return { ok: true, tool: 'wget', code: 0, output: res.output };
		try { fs.unlink(out_path); } catch (e) { }
		return { ok: false, tool: 'wget', code: res.code, output: res.output };
	}
	return { ok: false, tool: 'none', code: 127, output: 'curl/wget not found' };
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

	if (kind === 'geoip' && source === 'domain-list-community') {
		return { ok: false, code: 1, message: 'domain-list-community 仅提供 GeoSite，不支持 GeoIP' };
	}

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

	if (file_exists(dest)) {
		try { fs.unlink(dest + '.bak'); } catch (e) { }
		fs.rename(dest, dest + '.bak');
	}
	if (!fs.rename(tmp, dest)) {
		try { fs.rename(dest + '.bak', dest); } catch (e) { }
		try { fs.unlink(tmp); } catch (e) { }
		let msg = `${kind} 写入失败: ${dest}`;
		log_err(msg);
		return { ok: false, code: 6, message: msg };
	}

	let msg = `${kind} 更新成功（${source}，${sz} bytes）`;
	log_info(msg);
	return { ok: true, code: 0, message: msg, source: source, path: dest, bytes: sz };
}

function run_update(kind) {
	let filename = (kind === 'geoip') ? 'geoip.dat' : 'geosite.dat';
	write_status({ running: true, kind: kind, source: '', ok: null, message: (kind === 'geoip' ? 'GeoIP' : 'GeoSite') + ' 更新中...', started_at: now(), finished_at: '' });
	let res = update_file(kind, filename);
	write_status({
		running: false,
		kind: kind,
		source: res.source ?? '',
		ok: !!res.ok,
		code: res.code ?? 0,
		message: res.message ?? '',
		path: res.path ?? '',
		bytes: res.bytes ?? 0,
		started_at: read_status().started_at ?? now(),
		finished_at: now()
	});
	return res;
}

function main(argv) {
	let action = (length(argv) > 1) ? argv[1] : '';
	if (action === 'status') {
		print(sprintf('%J', read_status()));
		return 0;
	}
	if (action !== 'geoip' && action !== 'geosite') {
		print('用法: geo_update.uc <geoip|geosite|status>\n');
		return 2;
	}

	// prevent concurrent runs
	let st = read_status();
	if (st && st.running) {
		// stale guard: if started too long ago (>10 min), allow
		// (no reliable pid check here; keep simple)
		print((action === 'geoip' ? 'GeoIP' : 'GeoSite') + ' 更新正在进行中，请稍候');
		return 3;
	}

	let res = run_update(action);
	print(res.message + '\n');
	return res.ok ? 0 : 1;
}

exit(main(argv));
