#!/usr/bin/env ucode
'use strict';

import * as fs from 'fs';
import * as uci from 'uci';

const RUNTIME_DIR = '/var/etc/manaray';
const CONFIG_PATH = `${RUNTIME_DIR}/config.json`;
const TMP_CONFIG_PATH = `${RUNTIME_DIR}/config.tmp.json`;
const GEN_ERR_PATH = `${RUNTIME_DIR}/gen.err`;

function str(v) {
	if (v == null)
		return '';
	return '' + v;
}
function shell_quote(s) {
	return "'" + replace(str(s), /'/g, "'\\''") + "'";
}

function write_err(msg) {
	fs.mkdir(RUNTIME_DIR, 0o755);
	fs.writefile(GEN_ERR_PATH, `${msg}\n`);
	warn(`manaray-gen: ${msg}\n`);
}

function clear_err() {
	if (fs.stat(GEN_ERR_PATH))
		fs.unlink(GEN_ERR_PATH);
}

function to_int(val, fallback) {
	let n = int(val);
	return (n == null || n != n) ? fallback : n;
}

function to_bool(val) {
	return (val === '1' || val === 1 || val === true || val === 'true' || val === 'yes');
}

function to_list(val) {
	if (type(val) === 'array') {
		let res = [];
		for (let item in val) {
			let s = trim(str(item ?? ''));
			if (s !== '') push(res, s);
		}
		return res;
	}
	if (type(val) === 'string') {
		let res = [];
		for (let item in split(val, /[\r\n,]+/)) {
			let s = trim(item);
			if (s !== '') push(res, s);
		}
		return res;
	}
	return [];
}

function is_valid_port(p) {
	return (p >= 1 && p <= 65535);
}

function too_long(v, maxlen) {
	return length(str(v ?? '')) > maxlen;
}

function parse_json_obj(raw, field_name) {
	let s = trim(str(raw ?? ''));
	if (s === '')
		return { data: null };
	try {
		let v = json(s);
		if (type(v) !== 'object')
			return { err: `${field_name} 必须是 JSON 对象` };
		return { data: v };
	} catch (e) {
		return { err: `${field_name} JSON 解析失败: ${e}` };
	}
}

function parse_json_array(raw, field_name) {
	let s = trim(str(raw ?? ''));
	if (s === '')
		return { data: null };
	try {
		let v = json(s);
		if (type(v) !== 'array')
			return { err: `${field_name} 必须是 JSON 数组` };
		return { data: v };
	} catch (e) {
		return { err: `${field_name} JSON 解析失败: ${e}` };
	}
}

function parse_uint32_list(raw, field_name) {
	let s = trim(str(raw ?? ''));
	if (s === '')
		return { data: null };
	if (index(s, '[') == 0) {
		let r = parse_json_array(s, field_name);
		if (r.err) return r;
		let out = [];
		for (let x in r.data) {
			let n = int(x);
			if (n == null || n < 0) return { err: `${field_name} 必须是无符号整数数组` };
			push(out, n);
		}
		return { data: length(out) ? out : null };
	}
	let out = [];
	for (let item in split(s, /[\s,]+/)) {
		let t = trim(item);
		if (t === '') continue;
		let n = int(t);
		if (n == null || n < 0) return { err: `${field_name} 必须是无符号整数数组` };
		push(out, n);
	}
	return { data: length(out) ? out : null };
}

function validate_node_limits(node) {
	let checks = [
		['remark', 256], ['address', 253], ['uuid', 128], ['password', 1024],
		['security_method', 64], ['encryption', 256], ['flow', 128], ['ss_method', 128],
		['ws_path', 1024], ['ws_host', 253], ['grpc_service_name', 256],
		['tls_sni', 253], ['tls_fp', 64], ['tls_alpn', 256], ['tls_ech_config_list', 8192],
		['reality_pbk', 256], ['reality_sid', 256], ['reality_spx', 1024], ['reality_mldsa65_verify', 2048],
		['xhttp_host', 253], ['xhttp_path', 2048], ['xhttp_mode', 32],
		['xdrive_service', 64], ['xdrive_endpoint', 1024], ['xdrive_remote_folder', 1024],
		['vless_email', 256], ['vless_reverse_tag', 256]
	];
	for (let c in checks) {
		if (too_long(node[c[0]], c[1]))
			return `节点字段过长: ${c[0]}（最大 ${c[1]}）`;
	}
	return null;
}

function resolve_asset_dir(dir) {
	let d = trim(str(dir ?? ''));
	if (d === '')
		d = '/usr/share/xray';
	if ((fs.stat(`${d}/geoip.dat`) && fs.stat(`${d}/geosite.dat`)))
		return d;
	if ((fs.stat('/usr/share/v2ray/geoip.dat') && fs.stat('/usr/share/v2ray/geosite.dat')))
		return '/usr/share/v2ray';
	return d;
}

function is_private_host(addr) {
	let a = lc(trim(str(addr ?? '')));
	if (a === '')
		return false;
	if (index(a, ':') >= 0)
		return (a === '::1' || match(a, /^(fc|fd|fe8|fe9|fea|feb)/) != null);
	let m = match(a, /^([0-9]+)\.([0-9]+)\./);
	if (m != null) {
		let o1 = int(m[1]);
		let o2 = int(m[2]);
		return (o1 === 10 || o1 === 127 || o1 === 0 ||
			(o1 === 172 && o2 >= 16 && o2 <= 31) ||
			(o1 === 192 && o2 === 168) ||
			(o1 === 100 && o2 >= 64 && o2 <= 127) ||
			(o1 === 169 && o2 === 254) ||
			o1 >= 224);
	}
	if (index(a, '.') < 0)
		return true;
	return (match(a, /\.(local|lan|home|internal|intranet)$/) != null);
}

function chmod600(path) {
	try { fs.chmod(path, 0o600); } catch (e) { }
}

function build_xhttp_settings(node) {
	let obj = {};
	let mode = trim(str(node.xhttp_mode ?? ''));
	if (mode !== '') obj.mode = mode;
	let host = trim(str(node.xhttp_host ?? ''));
	if (host !== '') obj.host = host;
	let path = str(node.xhttp_path ?? '');
	if (trim(path) !== '') obj.path = path;
	let uh = trim(str(node.xhttp_uplink_http_method ?? ''));
	if (uh !== '') obj.uplinkHTTPMethod = uh;
	let no_grpc = str(node.xhttp_no_grpc_header ?? '');
	if (no_grpc !== '') obj.noGRPCHeader = to_bool(no_grpc);
	let no_sse = str(node.xhttp_no_sse_header ?? '');
	if (no_sse !== '') obj.noSSEHeader = to_bool(no_sse);
	if (trim(str(node.xhttp_x_padding_bytes ?? '')) !== '') obj.xPaddingBytes = trim(str(node.xhttp_x_padding_bytes));
	if (trim(str(node.xhttp_sc_max_each_post_bytes ?? '')) !== '') obj.scMaxEachPostBytes = trim(str(node.xhttp_sc_max_each_post_bytes));
	if (trim(str(node.xhttp_sc_min_posts_interval_ms ?? '')) !== '') obj.scMinPostsIntervalMs = trim(str(node.xhttp_sc_min_posts_interval_ms));
	if (trim(str(node.xhttp_sc_max_buffered_posts ?? '')) !== '') obj.scMaxBufferedPosts = to_int(node.xhttp_sc_max_buffered_posts, 0);
	if (trim(str(node.xhttp_sc_stream_up_server_secs ?? '')) !== '') obj.scStreamUpServerSecs = trim(str(node.xhttp_sc_stream_up_server_secs));

	let headers_r = parse_json_obj(node.xhttp_headers_json, 'XHTTP headers');
	if (headers_r.err) return { err: headers_r.err };
	if (headers_r.data) obj.headers = headers_r.data;
	let xmux_r = parse_json_obj(node.xhttp_xmux_json, 'XHTTP xmux');
	if (xmux_r.err) return { err: xmux_r.err };
	if (xmux_r.data) obj.xmux = xmux_r.data;
	let dl_r = parse_json_obj(node.xhttp_download_settings_json, 'XHTTP downloadSettings');
	if (dl_r.err) return { err: dl_r.err };
	if (dl_r.data) obj.downloadSettings = dl_r.data;
	let extra_r = parse_json_obj(node.xhttp_extra_json, 'XHTTP extra');
	if (extra_r.err) return { err: extra_r.err };
	if (extra_r.data) obj.extra = extra_r.data;

	return { data: obj };
}

function build_xdrive_settings(node) {
	let obj = {};
	let service = trim(str(node.xdrive_service ?? ''));
	if (service === '') return { err: 'XDRIVE 传输缺少 service' };
	obj.service = service;
	let endpoint = trim(str(node.xdrive_endpoint ?? ''));
	let remote = trim(str(node.xdrive_remote_folder ?? ''));
	if (endpoint !== '') obj.endpoint = endpoint;
	if (remote !== '') obj.remoteFolder = remote;
	if (endpoint === '' && remote === '' && service !== 'db' && service !== 'template')
		return { err: 'XDRIVE 传输缺少 endpoint/remoteFolder' };

	let secrets = to_list(node.xdrive_secrets);
	if (length(secrets) == 0) {
		// allow single-line comma/space already handled; also try JSON array
		let sr = parse_json_array(node.xdrive_secrets_json, 'XDRIVE secrets');
		if (sr.err) return { err: sr.err };
		if (sr.data) secrets = sr.data;
	}
	if (length(secrets) > 0) obj.secrets = secrets;

	if (trim(str(node.xdrive_segment_bytes ?? '')) !== '') obj.segmentBytes = to_int(node.xdrive_segment_bytes, 0);
	if (trim(str(node.xdrive_flush_interval_ms ?? '')) !== '') obj.flushIntervalMs = to_int(node.xdrive_flush_interval_ms, 0);
	if (trim(str(node.xdrive_poll_interval_ms ?? '')) !== '') obj.pollIntervalMs = to_int(node.xdrive_poll_interval_ms, 0);
	if (trim(str(node.xdrive_max_poll_interval_ms ?? '')) !== '') obj.maxPollIntervalMs = to_int(node.xdrive_max_poll_interval_ms, 0);
	if (trim(str(node.xdrive_session_ttl_seconds ?? '')) !== '') obj.sessionTtlSeconds = to_int(node.xdrive_session_ttl_seconds, 0);
	if (trim(str(node.xdrive_concurrency ?? '')) !== '') obj.concurrency = to_int(node.xdrive_concurrency, 0);
	if (trim(str(node.xdrive_eager_window_ms ?? '')) !== '') obj.eagerWindowMs = to_int(node.xdrive_eager_window_ms, 0);
	if (trim(str(node.xdrive_hole_timeout_ms ?? '')) !== '') obj.holeTimeoutMs = to_int(node.xdrive_hole_timeout_ms, 0);

	let tpl_r = parse_json_obj(node.xdrive_template_json, 'XDRIVE template');
	if (tpl_r.err) return { err: tpl_r.err };
	if (tpl_r.data) obj.template = tpl_r.data;
	let s3_r = parse_json_obj(node.xdrive_s3_json, 'XDRIVE s3');
	if (s3_r.err) return { err: s3_r.err };
	if (s3_r.data) obj.s3 = s3_r.data;
	let db_r = parse_json_obj(node.xdrive_db_json, 'XDRIVE db');
	if (db_r.err) return { err: db_r.err };
	if (db_r.data) obj.db = db_r.data;
	let xmux_r = parse_json_obj(node.xdrive_xmux_json, 'XDRIVE xmux');
	if (xmux_r.err) return { err: xmux_r.err };
	if (xmux_r.data) obj.xmux = xmux_r.data;

	return { data: obj };
}

function build_stream_settings(node, outbound_mark) {
	let net = lc(node.network ?? 'tcp');
	if (net === 'raw' || net === '' || net === 'splithttp')
		net = (net === 'splithttp') ? 'xhttp' : 'tcp';

	let sec = lc(node.security ?? 'none');
	if (sec === '')
		sec = 'none';
	if (sec !== 'none' && sec !== 'tls' && sec !== 'reality')
		return { err: `不支持的安全方式: ${sec}（仅支持 none/tls/reality）` };

	if (net !== 'tcp' && net !== 'ws' && net !== 'grpc' && net !== 'httpupgrade' && net !== 'xhttp' && net !== 'xdrive')
		return { err: `不支持的传输类型: ${net}（仅支持 tcp/ws/grpc/httpupgrade/xhttp/xdrive）` };
	if (sec === 'reality' && net !== 'tcp' && net !== 'grpc' && net !== 'xhttp')
		return { err: 'REALITY 仅支持 tcp/grpc/xhttp 传输，当前传输组合无效' };
	if (net === 'xdrive') {
		let proto = lc(node.protocol ?? '');
		if (proto !== 'vless')
			return { err: 'XDRIVE 传输仅支持 VLESS 协议' };
		let enc = trim(str(node.encryption ?? 'none'));
		if (enc === '' || lc(enc) === 'none')
			return { err: 'XDRIVE 传输需要配合 VLESS Encryption（encryption 不能为 none）' };
	}

	let sockopt = { mark: outbound_mark };
	let sockopt_r = parse_json_obj(node.sockopt_json, 'sockopt');
	if (sockopt_r.err) return { err: sockopt_r.err };
	if (sockopt_r.data) {
		for (let k, v in sockopt_r.data)
			sockopt[k] = v;
		sockopt.mark = outbound_mark;
	}
	let stream = {
		network: net,
		security: sec,
		sockopt: sockopt
	};

	if (net === 'ws') {
		let ws_path = (node.ws_path != null && node.ws_path !== '') ? node.ws_path : '/';
		let ws_obj = { path: ws_path };
		if (node.ws_host != null && node.ws_host !== '')
			ws_obj.headers = { Host: node.ws_host };
		stream.wsSettings = ws_obj;
	} else if (net === 'httpupgrade') {
		let hu_path = (node.ws_path != null && node.ws_path !== '') ? node.ws_path : '/';
		let hu_obj = { path: hu_path };
		if (node.ws_host != null && node.ws_host !== '')
			hu_obj.host = node.ws_host;
		stream.httpupgradeSettings = hu_obj;
	} else if (net === 'grpc') {
		stream.grpcSettings = {
			serviceName: node.grpc_service_name ?? ''
		};
	} else if (net === 'xhttp') {
		let xr = build_xhttp_settings(node);
		if (xr.err) return xr;
		stream.xhttpSettings = xr.data;
	} else if (net === 'xdrive') {
		let dr = build_xdrive_settings(node);
		if (dr.err) return dr;
		stream.xdriveSettings = dr.data;
	}

	if (sec === 'tls') {
		let tls_obj = {};
		let sni = trim(str(node.tls_sni ?? ''));
		if (sni === '') {
			let addr = trim(str(node.address ?? ''));
			let is_ipv4 = match(addr, /^[0-9]+(\.[0-9]+){3}$/) != null;
			let is_ipv6 = index(addr, ':') >= 0;
			if (addr !== '' && !is_ipv4 && !is_ipv6)
				sni = addr;
		}
		if (sni !== '')
			tls_obj.serverName = sni;
		if (node.tls_fp != null && trim(str(node.tls_fp)) !== '')
			tls_obj.fingerprint = trim(str(node.tls_fp));
		let alpn = to_list(node.tls_alpn);
		if (length(alpn) > 0)
			tls_obj.alpn = alpn;
		if (trim(str(node.tls_ech_config_list ?? '')) !== '')
			tls_obj.echConfigList = trim(str(node.tls_ech_config_list));
		let ech_sockopt_r = parse_json_obj(node.tls_ech_sockopt_json, 'TLS echSockopt');
		if (ech_sockopt_r.err) return { err: ech_sockopt_r.err };
		if (ech_sockopt_r.data) tls_obj.echSockopt = ech_sockopt_r.data;
		if (trim(str(node.tls_pinned_peer_sha256 ?? '')) !== '')
			tls_obj.pinnedPeerCertSha256 = trim(str(node.tls_pinned_peer_sha256));
		if (trim(str(node.tls_verify_peer_name ?? '')) !== '')
			tls_obj.verifyPeerCertByName = trim(str(node.tls_verify_peer_name));
		if (trim(str(node.tls_min_version ?? '')) !== '')
			tls_obj.minVersion = trim(str(node.tls_min_version));
		if (trim(str(node.tls_max_version ?? '')) !== '')
			tls_obj.maxVersion = trim(str(node.tls_max_version));
		if (trim(str(node.tls_cipher_suites ?? '')) !== '')
			tls_obj.cipherSuites = trim(str(node.tls_cipher_suites));
		let curves = to_list(node.tls_curve_preferences);
		if (length(curves) > 0)
			tls_obj.curvePreferences = curves;
		if (to_bool(node.tls_enable_session_resumption))
			tls_obj.enableSessionResumption = true;
		if (to_bool(node.tls_disable_system_root))
			tls_obj.disableSystemRoot = true;
		if (to_bool(node.tls_use_system_ca))
			tls_obj.useSystemCA = true;
		if (trim(str(node.tls_master_key_log ?? '')) !== '')
			tls_obj.masterKeyLog = trim(str(node.tls_master_key_log));
		// NOTE: Xray v26.12.31 rejects allowInsecure=true ("removed"); keep it off.
		stream.tlsSettings = tls_obj;
	} else if (sec === 'reality') {
		let pbk = trim(str(node.reality_pbk ?? ''));
		if (pbk === '')
			return { err: 'REALITY 节点缺少必填字段 publicKey (reality_pbk)' };

		let reality_obj = {
			show: false,
			publicKey: pbk,
			fingerprint: (node.tls_fp != null && trim(str(node.tls_fp)) !== '') ? trim(str(node.tls_fp)) : 'chrome'
		};
		let sni = trim(str(node.tls_sni ?? ''));
		if (sni !== '')
			reality_obj.serverName = sni;
		if (trim(str(node.reality_sid ?? '')) !== '')
			reality_obj.shortId = trim(str(node.reality_sid));
		if (trim(str(node.reality_spx ?? '')) !== '')
			reality_obj.spiderX = trim(str(node.reality_spx));
		if (trim(str(node.reality_mldsa65_verify ?? '')) !== '')
			reality_obj.mldsa65Verify = trim(str(node.reality_mldsa65_verify));
		stream.realitySettings = reality_obj;
	}

	let fm_r = parse_json_obj(node.finalmask_json, 'finalmask');
	if (fm_r.err) return { err: fm_r.err };
	if (fm_r.data)
		stream.finalmask = fm_r.data;

	return { data: stream };
}


function build_mux(node) {
	if (!to_bool(node.mux_enabled))
		return { data: null };
	let m = {};
	if (trim(str(node.mux_max_inner_conns ?? '')) !== '') m.maxInnerConns = to_int(node.mux_max_inner_conns, 0);
	if (trim(str(node.mux_xudp_max_inner_conns ?? '')) !== '') m.xudpMaxInnerConns = to_int(node.mux_xudp_max_inner_conns, 0);
	if (trim(str(node.mux_xudp_proxy_udp443 ?? '')) !== '') m.xudpProxyUDP443 = trim(str(node.mux_xudp_proxy_udp443));
	if (trim(str(node.mux_max_reuse_times ?? '')) !== '') m.maxReuseTimes = to_int(node.mux_max_reuse_times, 0);
	if (trim(str(node.mux_xudp_max_reuse_times ?? '')) !== '') m.xudpMaxReuseTimes = to_int(node.mux_xudp_max_reuse_times, 0);
	return { data: m };
}

function build_proxy_outbound(node, outbound_mark) {
	let proto = lc(node.protocol ?? '');
	let addr = trim(str(node.address ?? ''));
	let port = to_int(node.port, 0);
	let limit_err = validate_node_limits(node);
	if (limit_err)
		return { err: limit_err };

	if (addr === '')
		return { err: '当前节点缺少服务器地址 (address)' };
	if (!is_valid_port(port))
		return { err: '当前节点端口无效 (需为 1-65535)' };

	{
		let sec0 = lc(node.security ?? 'none');
		if ((proto === 'vless' || proto === 'trojan') && (sec0 === '' || sec0 === 'none') && !is_private_host(addr)) {
			if (proto === 'trojan')
				return { err: 'Trojan 无 TLS/REALITY 且地址为公网，Xray 将拒绝明文出站，请启用 TLS/REALITY' };
			let enc0 = lc(trim(str(node.encryption ?? 'none')));
			if (enc0 === '' || enc0 === 'none')
				return { err: 'VLESS 无 TLS/REALITY 且未启用 VLESS Encryption、地址为公网，Xray 将拒绝明文出站，请启用 TLS/REALITY' };
		}
	}

	let stream_res = build_stream_settings(node, outbound_mark);
	if (stream_res.err)
		return { err: stream_res.err };

	let outbound = {
		tag: 'proxy',
		protocol: proto,
		streamSettings: stream_res.data
	};

	if (proto === 'vmess') {
		let uuid = trim(str(node.uuid ?? ''));
		if (uuid === '')
			return { err: 'VMess 节点缺少必填字段 UUID' };

		// Xray v26.12.31 flat outbound settings (no vnext)
		let settings = {
			address: addr,
			port: port,
			id: uuid,
			security: (node.security_method != null && trim(str(node.security_method)) !== '') ? trim(str(node.security_method)) : 'auto'
		};
		if (trim(str(node.vmess_experiments ?? '')) !== '')
			settings.experiments = trim(str(node.vmess_experiments));
		if (trim(str(node.vless_level ?? '')) !== '') settings.level = to_int(node.vless_level, 0); // shared level field
		if (trim(str(node.vless_email ?? '')) !== '') settings.email = trim(str(node.vless_email));
		let mux_r = build_mux(node);
		if (mux_r.err) return mux_r;
		if (mux_r.data) settings.multiplex = mux_r.data;
		outbound.settings = settings;
	} else if (proto === 'vless') {
		let uuid = trim(str(node.uuid ?? ''));
		if (uuid === '')
			return { err: 'VLESS 节点缺少必填字段 UUID' };

		// Xray v26.12.31 flat outbound settings (no vnext)
		let settings = {
			address: addr,
			port: port,
			id: uuid,
			encryption: (node.encryption != null && trim(str(node.encryption)) !== '') ? trim(str(node.encryption)) : 'none'
		};
		if (trim(str(node.flow ?? '')) !== '')
			settings.flow = trim(str(node.flow));
		if (trim(str(node.vless_level ?? '')) !== '')
			settings.level = to_int(node.vless_level, 0);
		if (trim(str(node.vless_email ?? '')) !== '')
			settings.email = trim(str(node.vless_email));
		if (trim(str(node.vless_testpre ?? '')) !== '')
			settings.testpre = to_int(node.vless_testpre, 0);
		let ts_r = parse_uint32_list(node.vless_testseed, 'VLESS testseed');
		if (ts_r.err) return { err: ts_r.err };
		if (ts_r.data) settings.testseed = ts_r.data;

		let mux_r = build_mux(node);
		if (mux_r.err) return mux_r;
		if (mux_r.data) settings.multiplex = mux_r.data;

		let rtag = trim(str(node.vless_reverse_tag ?? ''));
		if (rtag !== '') {
			let rev = { tag: rtag };
			if (to_bool(node.vless_reverse_sniffing_enabled)) {
				let sn = { enabled: true };
				let over = to_list(node.vless_reverse_sniffing_dest_override);
				if (length(over) > 0) sn.destOverride = over;
				let dex = to_list(node.vless_reverse_sniffing_domains_excluded);
				if (length(dex) > 0) sn.domainsExcluded = dex;
				if (to_bool(node.vless_reverse_sniffing_metadata_only)) sn.metadataOnly = true;
				if (to_bool(node.vless_reverse_sniffing_route_only)) sn.routeOnly = true;
				rev.sniffing = sn;
			}
			settings.reverse = rev;
		}

		outbound.settings = settings;
	} else if (proto === 'trojan') {
		let pwd = str(node.password ?? '');
		if (pwd === '')
			return { err: 'Trojan 节点缺少必填字段 password' };

		// Xray v26.12.31 flat outbound settings (no servers)
		let settings = {
			address: addr,
			port: port,
			password: pwd
		};
		if (trim(str(node.vless_level ?? '')) !== '') settings.level = to_int(node.vless_level, 0);
		if (trim(str(node.vless_email ?? '')) !== '') settings.email = trim(str(node.vless_email));
		outbound.settings = settings;
	} else if (proto === 'shadowsocks') {
		let pwd = str(node.password ?? '');
		let method = trim(str(node.ss_method ?? ''));
		if (pwd === '' || method === '')
			return { err: 'Shadowsocks 节点缺少必填字段 method 或 password' };

		// Xray v26.12.31 flat outbound settings (no servers)
		let settings = {
			address: addr,
			port: port,
			method: method,
			password: pwd
		};
		if (trim(str(node.vless_level ?? '')) !== '') settings.level = to_int(node.vless_level, 0);
		if (trim(str(node.vless_email ?? '')) !== '') settings.email = trim(str(node.vless_email));
		outbound.settings = settings;
	} else {
		return { err: `不支持的节点协议: ${proto}` };
	}

	return { data: outbound };
}

function build_routing(rules_cfg) {
	let mode = lc(rules_cfg.mode ?? 'bypass_cn');
	let direct_domain = to_list(rules_cfg.direct_domain);
	let direct_ip = to_list(rules_cfg.direct_ip);
	let proxy_domain = to_list(rules_cfg.proxy_domain);
	let proxy_ip = to_list(rules_cfg.proxy_ip);
	let block_domain = to_list(rules_cfg.block_domain);
	let block_ip = to_list(rules_cfg.block_ip);

	let r = [
		{ type: 'field', ip: [ 'geoip:private' ], outboundTag: 'direct' },
		{ type: 'field', domain: [ 'geosite:private' ], outboundTag: 'direct' }
	];

	if (length(block_domain) > 0)
		push(r, { type: 'field', domain: block_domain, outboundTag: 'block' });
	if (length(block_ip) > 0)
		push(r, { type: 'field', ip: block_ip, outboundTag: 'block' });
	if (length(direct_domain) > 0)
		push(r, { type: 'field', domain: direct_domain, outboundTag: 'direct' });
	if (length(direct_ip) > 0)
		push(r, { type: 'field', ip: direct_ip, outboundTag: 'direct' });
	if (length(proxy_domain) > 0)
		push(r, { type: 'field', domain: proxy_domain, outboundTag: 'proxy' });
	if (length(proxy_ip) > 0)
		push(r, { type: 'field', ip: proxy_ip, outboundTag: 'proxy' });

	if (mode === 'gfw') {
		// GFW 模式：geosite:gfw（当前唯一 Geo 源 v2raya-dist-rules-dat 内置该分类）及
		// 用户代理列表走代理，其余默认直连。
		push(r, { type: 'field', domain: [ 'geosite:gfw' ], outboundTag: 'proxy' });
		push(r, { type: 'field', network: 'tcp,udp', outboundTag: 'direct' });
	} else if (mode === 'bypass_cn') {
		push(r, { type: 'field', domain: [ 'geosite:cn' ], outboundTag: 'direct' });
		push(r, { type: 'field', ip: [ 'geoip:cn' ], outboundTag: 'direct' });
		push(r, { type: 'field', network: 'tcp,udp', outboundTag: 'proxy' });
	} else {
		push(r, { type: 'field', network: 'tcp,udp', outboundTag: 'proxy' });
	}

	return {
		domainStrategy: 'IPIfNonMatch',
		rules: r
	};
}

function build_dns(global_cfg, rules_cfg) {
	let mode = lc(rules_cfg.mode ?? 'bypass_cn');
	let dns_foreign = trim(str(global_cfg.dns_foreign ?? '1.1.1.1'));
	let dns_domestic = trim(str(global_cfg.dns_domestic ?? '223.5.5.5'));

	if (mode === 'global') {
		return { servers: [ dns_foreign ] };
	}

	return {
		servers: [
			{
				address: dns_domestic,
				port: 53,
				domains: [ 'geosite:cn', 'geosite:private' ]
			},
			dns_foreign
		]
	};
}

function main() {
	let cursor = uci.cursor();
	let g = cursor.get_all('manaray', 'global') ?? {};
	let rules_cfg = cursor.get_all('manaray', 'rules') ?? {};

	let current_node_id = trim(str(g.current_node ?? ''));
	if (current_node_id === '') {
		write_err('未选择当前节点 (current_node 为空)');
		return 1;
	}

	let node = cursor.get_all('manaray', current_node_id);
	if (!node || node['.type'] !== 'node') {
		write_err(`找不到指定的节点配置: ${current_node_id}`);
		return 1;
	}

	let xray_bin = trim(str(g.xray_bin ?? '/usr/bin/xray'));
	let asset_dir = resolve_asset_dir(g.asset_dir ?? '/usr/share/xray');
	let socks_port = to_int(g.socks_port, 10808);
	let tproxy_port = to_int(g.tproxy_port, 10809);
	let outbound_mark = to_int(g.outbound_mark, 255);
	let proxy_mode = lc(g.proxy_mode ?? 'tproxy');
	let loglevel = lc(g.loglevel ?? 'error');
	if (loglevel !== 'debug' && loglevel !== 'info' && loglevel !== 'warning' && loglevel !== 'error' && loglevel !== 'none')
		loglevel = 'error';
	if (proxy_mode !== 'none' && proxy_mode !== 'tproxy' && proxy_mode !== 'redirect')
		proxy_mode = 'tproxy';

	if (!is_valid_port(socks_port)) {
		write_err('SOCKS5 端口配置无效');
		return 1;
	}
	if (proxy_mode !== 'none') {
		if (!is_valid_port(tproxy_port)) {
			write_err('透明代理端口配置无效');
			return 1;
		}
		if (socks_port == tproxy_port) {
			write_err('SOCKS5 端口与透明代理端口不能相同');
			return 1;
		}
	}

	let proxy_res = build_proxy_outbound(node, outbound_mark);
	if (proxy_res.err) {
		write_err(proxy_res.err);
		return 1;
	}

	let inbounds = [
		{
			tag: 'socks-in',
			port: socks_port,
			listen: '127.0.0.1',
			protocol: 'socks',
			settings: { udp: true },
			sniffing: {
				enabled: true,
				destOverride: [ 'http', 'tls' ]
			}
		}
	];

	if (proxy_mode === 'tproxy' || proxy_mode === 'redirect') {
		let ipv6_proxy = str(g.ipv6_proxy ?? '0') == '1';
		push(inbounds, {
			tag: 'transparent-in',
			port: tproxy_port,
			listen: (proxy_mode === 'tproxy' && ipv6_proxy) ? '::' : '0.0.0.0',
			protocol: 'dokodemo-door',
			settings: {
				network: (proxy_mode === 'tproxy') ? 'tcp,udp' : 'tcp',
				followRedirect: true
			},
			sniffing: {
				enabled: true,
				destOverride: [ 'http', 'tls' ]
			},
			streamSettings: {
				sockopt: {
					tproxy: proxy_mode
				}
			}
		});
	}

	let logobj = { loglevel: loglevel };
	// access 日志默认关闭：逐连接记录会大量写入 syslog（OpenWrt logd 环形缓冲很快被冲爆），
	// 且对路由器性能有影响；需要排障时可将日志级别调为 debug/info。
	if (loglevel !== 'debug' && loglevel !== 'info')
		logobj.access = 'none';

	let config = {
		log: logobj,
		dns: build_dns(g, rules_cfg),
		inbounds: inbounds,
		outbounds: [
			proxy_res.data,
			{
				tag: 'direct',
				protocol: 'freedom',
				streamSettings: { sockopt: { mark: outbound_mark } }
			},
			{
				tag: 'block',
				protocol: 'blackhole'
			}
		],
		routing: build_routing(rules_cfg)
	};

	fs.mkdir(RUNTIME_DIR, 0o755);
	if (!fs.writefile(TMP_CONFIG_PATH, sprintf('%.2J\n', config))) {
		write_err(`无法写入临时配置文件: ${TMP_CONFIG_PATH}`);
		return 1;
	}
	chmod600(TMP_CONFIG_PATH);

	let test_cmd = sprintf(
		'XRAY_LOCATION_ASSET=%s %s run -test -c %s >%s 2>&1',
		shell_quote(asset_dir),
		shell_quote(xray_bin),
		shell_quote(TMP_CONFIG_PATH),
		shell_quote(GEN_ERR_PATH)
	);

	let rc = system(test_cmd);
	if (rc !== 0) {
		if (fs.stat(TMP_CONFIG_PATH))
			fs.unlink(TMP_CONFIG_PATH);
		warn('manaray-gen: xray run -test 校验失败，已保留原运行配置\n');
		return 1;
	}

	if (!fs.rename(TMP_CONFIG_PATH, CONFIG_PATH)) {
		if (fs.stat(TMP_CONFIG_PATH))
			fs.unlink(TMP_CONFIG_PATH);
		write_err(`无法原子替换正式配置文件: ${CONFIG_PATH}`);
		return 1;
	}

	clear_err();
	return 0;
}

exit(main());
