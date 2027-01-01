#!/usr/bin/env ucode
'use strict';

function str(v) { return (v == null) ? '' : '' + v; }

import * as fs from 'fs';
import * as uci from 'uci';

const NAME = 'manaray';
const RUNTIME_DIR = '/var/etc/manaray';
const STATUS_FILE = `${RUNTIME_DIR}/geo_update.status.json`;
const STATUS_TMP = `${RUNTIME_DIR}/geo_update.status.tmp.json`;
const DEFAULT_ASSET_DIR = '/usr/share/xray';
const MIN_VALID_BYTES = 1024;

const URLS = {
	'v2raya-dist': {
		geoip: 'https://raw.githubusercontent.com/v2rayA/dist-v2ray-rules-dat/master/geoip.dat',
		geosite: 'https://raw.githubusercontent.com/v2rayA/dist-v2ray-rules-dat/master/geosite.dat'
	}
};

function shell_quote(s) {
	return "'" + replace(str(s), /'/g, "'\\''") + "'";
}

function is_valid_abs_path(s) {
	return (type(s) === 'string' && match(s, /^\/[A-Za-z0-9_\/.\-]+$/) != null);
}

function resolve_asset_dir(cursor) {
	let dir = trim(str((cursor.get(NAME, 'global', 'asset_dir')) ?? DEFAULT_ASSET_DIR));
	if (dir === '' || !is_valid_abs_path(dir))
		dir = DEFAULT_ASSET_DIR;
	return dir;
}

function resolve_source(cursor) {
	let src = lc(trim(str((cursor.get(NAME, 'rules', 'geo_source')) ?? 'v2raya-dist')));
	if (!URLS[src])
		return 'v2raya-dist';
	return src;
}

function write_status(obj) {
	fs.mkdir(RUNTIME_DIR, 0o755);
	fs.writefile(STATUS_TMP, sprintf('%.J\n', obj));
	fs.rename(STATUS_TMP, STATUS_FILE);
}

function download_file(url, tmp_path) {
	let cmds = [];
	if (fs.stat('/usr/bin/curl')) {
		push(cmds, sprintf(
			'curl -fsSL --connect-timeout 10 --max-time 60 --retry 1 -o %s %s',
			shell_quote(tmp_path),
			shell_quote(url)
		));
	}
	if (fs.stat('/bin/uclient-fetch') || fs.stat('/usr/bin/uclient-fetch')) {
		push(cmds, sprintf(
			'uclient-fetch -q -T 60 -O %s %s',
			shell_quote(tmp_path),
			shell_quote(url)
		));
	}

	if (length(cmds) === 0)
		return { ok: false, err: '未检测到 curl 或 uclient-fetch' };

	for (let cmd in cmds) {
		let rc = system(cmd + ' >/dev/null 2>&1');
		if (rc === 0) {
			let st = fs.stat(tmp_path);
			if (st && st.type === 'file' && (st.size ?? 0) > MIN_VALID_BYTES)
				return { ok: true };
		}
		if (fs.stat(tmp_path))
			fs.unlink(tmp_path);
	}

	return { ok: false, err: '下载失败或文件大小校验未通过' };
}

function update_one(kind, source, asset_dir) {
	let src_map = URLS[source];
	if (!src_map || !src_map[kind]) {
		return {
			ok: false,
			msg: `${source} 不支持更新 ${kind}`
		};
	}

	fs.mkdir(RUNTIME_DIR, 0o755);
	fs.mkdir(asset_dir, 0o755);

	let url = src_map[kind];
	let filename = (kind === 'geoip') ? 'geoip.dat' : 'geosite.dat';
	let target_path = `${asset_dir}/${filename}`;
	let tmp_path = `${RUNTIME_DIR}/${filename}.tmp`;
	let bak_path = `${asset_dir}/${filename}.bak`;

	let dl = download_file(url, tmp_path);
	if (!dl.ok) {
		warn(`manaray-geo: ${kind} (${source}) 更新失败: ${dl.err}\n`);
		return { ok: false, msg: `${filename} 更新失败: ${dl.err}` };
	}

	let had_old = !!(fs.stat(target_path) && fs.stat(target_path).type === 'file');
	if (had_old) {
		let copy_rc = system(sprintf('cp -f %s %s >/dev/null 2>&1', shell_quote(target_path), shell_quote(bak_path)));
		if (copy_rc !== 0) {
			if (fs.stat(tmp_path))
				fs.unlink(tmp_path);
			return { ok: false, msg: `${filename} 备份失败，已中止替换` };
		}
	}

	let moved = fs.rename(tmp_path, target_path);
	if (!moved) {
		let stage_path = `${target_path}.new`;
		let cp_rc = system(sprintf('cp -f %s %s >/dev/null 2>&1 && mv -f %s %s >/dev/null 2>&1',
			shell_quote(tmp_path), shell_quote(stage_path),
			shell_quote(stage_path), shell_quote(target_path)));
		if (fs.stat(tmp_path))
			fs.unlink(tmp_path);
		if (cp_rc !== 0) {
			if (had_old && fs.stat(bak_path))
				system(sprintf('cp -f %s %s >/dev/null 2>&1', shell_quote(bak_path), shell_quote(target_path)));
			return { ok: false, msg: `${filename} 替换失败，已保留原文件` };
		}
	}

	let st = fs.stat(target_path);
	let size = (st && st.size) ? st.size : 0;
	let msg = `${filename} 已更新 (${source}, ${size} bytes)`;
	system(sprintf('logger -t manaray-geo %s', shell_quote(msg)));
	return { ok: true, msg: msg };
}

function main() {
	let arg = lc(trim(str(ARGV[0] ?? 'all')));
	if (arg !== 'geoip' && arg !== 'geosite' && arg !== 'all') {
		warn('用法: geo_update.uc <geoip|geosite|all>\n');
		return 2;
	}

	let cursor = uci.cursor();
	let source = resolve_source(cursor);
	let asset_dir = resolve_asset_dir(cursor);
	let started_at = time();

	write_status({
		running: true,
		ok: false,
		kind: arg,
		source: source,
		message: `${arg} 更新中...`,
		code: 0,
		started_at: started_at,
		finished_at: 0
	});

	let finish = function(ok, msg) {
		print(msg + '\n');
		write_status({
			running: false,
			ok: ok,
			kind: arg,
			source: source,
			message: msg,
			code: ok ? 0 : 1,
			started_at: started_at,
			finished_at: time()
		});
		return ok ? 0 : 1;
	};

	if (arg === 'geoip') {
		let res = update_one('geoip', source, asset_dir);
		return finish(res.ok, res.msg);
	}

	if (arg === 'geosite') {
		let res = update_one('geosite', source, asset_dir);
		return finish(res.ok, res.msg);
	}

	let msgs = [];
	let ok = true;

	let site_res = update_one('geosite', source, asset_dir);
	push(msgs, site_res.msg);
	if (!site_res.ok)
		ok = false;

	let src_map = URLS[source] || {};
	if (src_map.geoip) {
		let ip_res = update_one('geoip', source, asset_dir);
		push(msgs, ip_res.msg);
		if (!ip_res.ok)
			ok = false;
	} else {
		push(msgs, `跳过 geoip（${source} 仅提供 geosite）`);
	}

	return finish(ok, join(' ; ', msgs));
}

exit(main());
