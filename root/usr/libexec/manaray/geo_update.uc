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

let kind = ARGV[0] || '';
let source = ARGV[1] || '';
let asset_dir = ARGV[2] || '/usr/share/xray';

if (kind != 'geoip' && kind != 'geosite') {
	print(sprintf('%J\n', { ok: false, error: 'Invalid Geo data type' }));
	exit(1);
}

let filename = kind == 'geoip' ? 'geoip.dat' : 'geosite.dat';
let url = '';
if (source == 'xray-rules-dat') {
	url = 'https://github.com/XTLS/Xray-rules-dat/releases/latest/download/' + filename;
} else if (source == 'domain-list-community') {
	if (kind == 'geosite') {
		url = 'https://github.com/v2fly/domain-list-community/releases/latest/download/geosite.dat';
	} else {
		print(sprintf('%J\n', { ok: false, error: 'domain-list-community only provides GeoSite; use Xray-rules-dat for GeoIP' }));
		exit(1);
	}
} else {
	print(sprintf('%J\n', { ok: false, error: 'Invalid Geo update source' }));
	exit(1);
}

let target = asset_dir + '/' + filename;
let tmp = target + '.tmp';
let backup = target + '.bak';
let dir_ok = run_cmd('mkdir -p ' + shell_quote(asset_dir));
let dl = run_cmd('curl -fL --retry 2 --connect-timeout 10 --max-time 120 -o ' + shell_quote(tmp) + ' ' + shell_quote(url) + ' 2>/dev/null || uclient-fetch -q -O ' + shell_quote(tmp) + ' -T 120 ' + shell_quote(url) + ' 2>/dev/null; echo __RC__$?__');
let st = stat(tmp);
if (!st || st.size < 1024) {
	run_cmd('rm -f ' + shell_quote(tmp));
	print(sprintf('%J\n', { ok: false, error: 'Downloaded Geo data is missing or too small' }));
	exit(1);
}

if (stat(target)) run_cmd('cp -p ' + shell_quote(target) + ' ' + shell_quote(backup));
run_cmd('mv -f ' + shell_quote(tmp) + ' ' + shell_quote(target));

st = stat(target);
if (!st || st.size < 1024) {
	if (stat(backup)) run_cmd('mv -f ' + shell_quote(backup) + ' ' + shell_quote(target));
	print(sprintf('%J\n', { ok: false, error: 'Geo data install failed; previous file restored' }));
	exit(1);
}

run_cmd('chmod 0644 ' + shell_quote(target));
print(sprintf('%J\n', { ok: true, kind: kind, source: source, file: target, size: st.size }));
