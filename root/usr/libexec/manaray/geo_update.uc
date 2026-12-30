#!/usr/bin/env ucode
'use strict';

import { popen, stat } from 'fs';

function shell_quote(s) {
	return "'" + replace('' + s, /'/g, "'\\''") + "'";
}

function run_cmd(cmd) {
	let fp = popen(cmd, 'r');
	if (!fp) return '';
	let out = fp.read('all') || '';
	fp.close();
	return out;
}

function run_rc(cmd) {
	let out = '' + run_cmd(cmd + '; echo __RC__$?__');
	let idx = rindex(out, '__RC__');
	if (idx >= 0) {
		let body = substr(out, 0, idx);
		let rc = int(trim(substr(out, idx + 6)));
		return { out: trim(body), rc: rc };
	}
	return { out: trim(out), rc: 1 };
}

let kind = ARGV[0] || '';
let source = ARGV[1] || '';
let asset_dir = ARGV[2] || '/usr/share/xray';

if (kind != 'geoip' && kind != 'geosite') {
	print(sprintf('%J\n', { ok: false, error: 'Invalid Geo data type' }));
	exit(1);
}

if (source != 'xray-rules-dat' && source != 'domain-list-community') {
	print(sprintf('%J\n', { ok: false, error: 'Invalid Geo update source' }));
	exit(1);
}

if (length(trim(asset_dir)) == 0 || substr(asset_dir, 0, 1) != '/') {
	print(sprintf('%J\n', { ok: false, error: 'Invalid asset directory' }));
	exit(1);
}

let filename = kind == 'geoip' ? 'geoip.dat' : 'geosite.dat';
let url = '';
if (source == 'xray-rules-dat') {
	url = 'https://github.com/XTLS/Xray-rules-dat/releases/latest/download/' + filename;
} else if (source == 'domain-list-community') {
	if (kind == 'geosite') {
		url = 'https://github.com/v2fly/domain-list-community/releases/latest/download/dlc.dat';
	} else {
		print(sprintf('%J\n', { ok: false, error: 'domain-list-community only provides GeoSite; use Xray-rules-dat for GeoIP' }));
		exit(1);
	}
}

let target = asset_dir + '/' + filename;
let tmp = '/tmp/manaray_' + filename + '.tmp';
let backup = target + '.bak';
let lock = '/tmp/manaray_geo_update.lock';
let status_file = '/tmp/manaray_geo_update.status.json';

function write_status(obj) {
	let fp = popen('cat > ' + shell_quote(status_file), 'w');
	if (fp) { fp.write(sprintf('%J', obj)); fp.close(); }
}

write_status({ ok: false, running: true, kind: kind, source: source });

let mkdir_res = run_rc('mkdir -p ' + shell_quote(asset_dir));
if (mkdir_res.rc != 0) {
	write_status({ ok: false, running: false, error: 'Failed to create asset directory' });
	print(sprintf('%J\n', { ok: false, error: 'Failed to create asset directory' }));
	exit(1);
}

// Download to /tmp to avoid overlay RAM pressure; single tool with timeout.
let dl_cmd = 'rm -f ' + shell_quote(tmp) + '; ';
dl_cmd += 'if command -v curl >/dev/null 2>&1; then ';
dl_cmd += 'curl -fL --retry 1 --connect-timeout 10 --max-time 120 -o ' + shell_quote(tmp) + ' ' + shell_quote(url) + ' >/dev/null 2>&1; ';
dl_cmd += 'else ';
dl_cmd += 'uclient-fetch -q -O ' + shell_quote(tmp) + ' -T 120 ' + shell_quote(url) + ' >/dev/null 2>&1; ';
dl_cmd += 'fi';
let dl_res = run_rc(dl_cmd);
let st = stat(tmp);
if (dl_res.rc != 0 || !st || st.size < 1024) {
	run_cmd('rm -f ' + shell_quote(tmp));
	write_status({ ok: false, running: false, kind: kind, error: 'Downloaded Geo data is missing or too small' });
	print(sprintf('%J\n', { ok: false, error: 'Downloaded Geo data is missing or too small' }));
	exit(1);
}

if (stat(target)) run_cmd('cp -f ' + shell_quote(target) + ' ' + shell_quote(backup));
let mv_res = run_rc('mv -f ' + shell_quote(tmp) + ' ' + shell_quote(target));
if (mv_res.rc != 0) {
	// /tmp and asset_dir may be different fs; fallback to cp
	run_cmd('cp -f ' + shell_quote(tmp) + ' ' + shell_quote(target) + ' && rm -f ' + shell_quote(tmp));
}

st = stat(target);
if (!st || st.size < 1024) {
	if (stat(backup)) run_cmd('cp -f ' + shell_quote(backup) + ' ' + shell_quote(target));
	run_cmd('rm -f ' + shell_quote(tmp));
	write_status({ ok: false, running: false, kind: kind, error: 'Geo data install failed; previous file restored' });
	print(sprintf('%J\n', { ok: false, error: 'Geo data install failed; previous file restored' }));
	exit(1);
}

run_cmd('chmod 0644 ' + shell_quote(target));
let res = { ok: true, running: false, kind: kind, source: source, file: target, size: st.size };
write_status(res);
print(sprintf('%J\n', res));
