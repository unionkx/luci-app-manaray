#!/usr/bin/env ucode
'use strict';

function str(v) { return (v == null) ? '' : '' + v; }

import * as fs from 'fs';
import * as uci from 'uci';

const RUNTIME_DIR = '/var/etc/manaray';
const CONFIG_PATH = `${RUNTIME_DIR}/config.json`;
const TMP_CONFIG_PATH = `${RUNTIME_DIR}/config.json.tmp.json`;
const GEN_ERR_PATH = `${RUNTIME_DIR}/gen.err`;

function write_err(msg) {
	fs.mkdir(RUNTIME_DIR, 0o700);
	fs.writefile(GEN_ERR_PATH, `${msg}\n`);
	warn(`manaray-gen: ${msg}\n`);
}

function is_valid_abs_path(s) {
	return (type(s) === 'string' && match(s, /^\/[A-Za-z0-9_\/.\-]+$/) != null);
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

function clamp_str(v, maxlen) {
	let s = trim(str(v ?? ''));
	if (maxlen > 0 && length(s) > maxlen)
		return substr(s, 0, maxlen);
	return s;
}

function to_list(val, max_items, max_item_len) {
	let limit_items = (max_items > 0) ? max_items : 256;
	let limit_len = (max_item_len > 0) ? max_item_len : 1024;
	let res = [];
	let push_item = function(item) {
		if (length(res) >= limit_items)
			return;
		let s = clamp_str(item, limit_len);
		if (s !== '') push(res, s);
	};

	if (type(val) === 'array') {
		for (let item in val)
			push_item(item);
		return res;
	}
	if (type(val) === 'string') {
		for (let item in split(val, /[\r\n,]+/))
			push_item(item);
	}
	return res;
}

function is_valid_port(p) {
	return (p >= 1 && p <= 65535);
}

function shell_quote(s) {
	return "'" + replace(str(s), /'/g, "'\\''") + "'";
}

function build_stream_settings(node, outbound_mark) {
	let net = lc(clamp_str(node.network, 32));
	/* Canonical transport name since Xray 25.x is "raw"; "tcp" remains
	 * accepted as an alias on 26.11.9, but emit the canonical name. */
	if (net === '' || net === 'tcp' || net === 'raw')
		net = 'raw';

	let sec = lc(clamp_str(node.security, 32));
	if (sec === '')
		sec = 'none';

	let stream = {
		network: net,
		security: sec,
		sockopt: {
			mark: outbound_mark
		}
	};

	if (net === 'ws') {
		let ws_path = clamp_str(node.ws_path, 2048) || '/';
		let ws_obj = { path: ws_path };
		let ws_host = clamp_str(node.ws_host, 253);
		if (ws_host !== '')
			ws_obj.headers = { Host: ws_host };
		stream.wsSettings = ws_obj;
	} else if (net === 'httpupgrade') {
		let hu_path = clamp_str(node.ws_path, 2048) || '/';
		let hu_obj = { path: hu_path };
		let hu_host = clamp_str(node.ws_host, 253);
		if (hu_host !== '')
			hu_obj.host = hu_host;
		stream.httpupgradeSettings = hu_obj;
	} else if (net === 'grpc') {
		stream.grpcSettings = {
			serviceName: clamp_str(node.grpc_service_name, 256)
		};
	}

	if (sec === 'tls') {
		let tls_obj = {
			allowInsecure: to_bool(node.tls_insecure)
		};
		let sni = clamp_str(node.tls_sni, 253);
		if (sni === '') {
			let addr = clamp_str(node.address, 253);
			let is_ipv4 = match(addr, /^[0-9]+(\.[0-9]+){3}$/) != null;
			let is_ipv6 = index(addr, ':') >= 0;
			if (addr !== '' && !is_ipv4 && !is_ipv6)
				sni = addr;
		}
		if (sni !== '')
			tls_obj.serverName = sni;
		let fp = clamp_str(node.tls_fp, 64);
		if (fp !== '')
			tls_obj.fingerprint = fp;
		let alpn = to_list(node.tls_alpn, 16, 64);
		if (length(alpn) > 0)
			tls_obj.alpn = alpn;
		stream.tlsSettings = tls_obj;
	} else if (sec === 'reality') {
		let pbk = clamp_str(node.reality_pbk, 128);
		if (pbk === '')
			return { err: 'REALITY 节点缺少必填字段 publicKey (reality_pbk)' };

		let reality_obj = {
			show: false,
			publicKey: pbk,
			fingerprint: clamp_str(node.tls_fp, 64) || 'chrome'
		};
		let sni = clamp_str(node.tls_sni, 253);
		if (sni !== '')
			reality_obj.serverName = sni;
		let sid = clamp_str(node.reality_sid, 128);
		if (sid !== '')
			reality_obj.shortId = sid;
		let spx = clamp_str(node.reality_spx, 256);
		if (spx !== '')
			reality_obj.spiderX = spx;
		stream.realitySettings = reality_obj;
	}

	return { data: stream };
}

function build_proxy_outbound(node, outbound_mark) {
	let proto = lc(clamp_str(node.protocol, 32));
	let addr = clamp_str(node.address, 253);
	let port = to_int(node.port, 0);

	if (addr === '')
		return { err: '当前节点缺少服务器地址 (address)' };
	if (length(addr) > 253 || match(addr, /^[A-Za-z0-9._:\[\]-]+$/) == null)
		return { err: '当前节点服务器地址格式无效' };
	if (!is_valid_port(port))
		return { err: '当前节点端口无效 (需为 1-65535)' };

	let stream_res = build_stream_settings(node, outbound_mark);
	if (stream_res.err)
		return { err: stream_res.err };

	let outbound = {
		tag: 'proxy',
		protocol: proto,
		streamSettings: stream_res.data
	};

	if (proto === 'vmess') {
		let uuid = clamp_str(node.uuid, 128);
		if (uuid === '')
			return { err: 'VMess 节点缺少必填字段 UUID' };

		/* Flat settings format: accepted by Xray 26.11.9 (verified) and
		 * required by >= 26.12.22, where nested vnext was removed. */
		outbound.settings = {
			address: addr,
			port: port,
			id: uuid,
			alterId: to_int(node.alter_id, 0),
			security: clamp_str(node.security_method, 32) || 'auto'
		};
	} else if (proto === 'vless') {
		let uuid = clamp_str(node.uuid, 128);
		if (uuid === '')
			return { err: 'VLESS 节点缺少必填字段 UUID' };

		let user = {
			id: uuid,
			encryption: clamp_str(node.encryption, 64) || 'none'
		};
		let flow = clamp_str(node.flow, 64);
		if (flow !== '')
			user.flow = flow;

		outbound.settings = {
			address: addr,
			port: port,
			id: user.id,
			encryption: user.encryption
		};
		if (user.flow != null && user.flow !== '')
			outbound.settings.flow = user.flow;
	} else if (proto === 'trojan') {
		let pwd = clamp_str(node.password, 256);
		if (pwd === '')
			return { err: 'Trojan 节点缺少必填字段 password' };

		outbound.settings = {
			address: addr,
			port: port,
			password: pwd
		};
	} else if (proto === 'shadowsocks') {
		let pwd = clamp_str(node.password, 256);
		let method = clamp_str(node.ss_method, 64);
		if (pwd === '' || method === '')
			return { err: 'Shadowsocks 节点缺少必填字段 method 或 password' };

		outbound.settings = {
			address: addr,
			port: port,
			method: method,
			password: pwd
		};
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

	let r = [
		{ type: 'field', ip: [ 'geoip:private' ], outboundTag: 'direct' },
		{ type: 'field', domain: [ 'geosite:private' ], outboundTag: 'direct' }
	];

	if (length(block_domain) > 0)
		push(r, { type: 'field', domain: block_domain, outboundTag: 'block' });
	if (length(direct_domain) > 0)
		push(r, { type: 'field', domain: direct_domain, outboundTag: 'direct' });
	if (length(direct_ip) > 0)
		push(r, { type: 'field', ip: direct_ip, outboundTag: 'direct' });
	if (length(proxy_domain) > 0)
		push(r, { type: 'field', domain: proxy_domain, outboundTag: 'proxy' });
	if (length(proxy_ip) > 0)
		push(r, { type: 'field', ip: proxy_ip, outboundTag: 'proxy' });

	if (mode === 'gfw') {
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

	if (mode === 'gfw') {
		return {
			servers: [
				{
					address: dns_domestic,
					port: 53,
					domains: [ 'geosite:cn', 'geosite:private' ]
				},
				{
					address: dns_foreign,
					port: 53,
					domains: [ 'geosite:gfw' ]
				},
				dns_foreign
			]
		};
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
	let asset_dir = trim(str(g.asset_dir ?? '/usr/share/xray'));
	if (!is_valid_abs_path(xray_bin)) {
		write_err('xray_bin 路径配置无效（仅允许绝对路径）');
		return 1;
	}
	if (!is_valid_abs_path(asset_dir)) {
		write_err('asset_dir 路径配置无效（仅允许绝对路径）');
		return 1;
	}
	let socks_port = to_int(g.socks_port, 10808);
	let tproxy_port = to_int(g.tproxy_port, 10809);
	let outbound_mark = to_int(g.outbound_mark, 255);
	let proxy_mode = lc(g.proxy_mode ?? 'tproxy');
	let loglevel = lc(g.loglevel ?? 'warning');
	if (loglevel !== 'debug' && loglevel !== 'info' && loglevel !== 'warning' && loglevel !== 'error' && loglevel !== 'none')
		loglevel = 'warning';

	if (!is_valid_port(socks_port) || !is_valid_port(tproxy_port)) {
		write_err('SOCKS5 或透明代理端口配置无效');
		return 1;
	}
	if (socks_port === tproxy_port) {
		write_err('SOCKS5 端口与透明代理端口不能相同');
		return 1;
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
		push(inbounds, {
			tag: 'transparent-in',
			listen: '127.0.0.1',
			port: tproxy_port,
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

		if (proxy_mode === 'tproxy' && to_bool(g.ipv6_proxy)) {
			push(inbounds, {
				tag: 'transparent-in6',
				listen: '::1',
				port: tproxy_port,
				protocol: 'dokodemo-door',
				settings: {
					network: 'tcp,udp',
					followRedirect: true
				},
				sniffing: {
					enabled: true,
					destOverride: [ 'http', 'tls' ]
				},
				streamSettings: {
					sockopt: {
						tproxy: 'tproxy'
					}
				}
			});
		}
	}

	let config = {
		log: { loglevel: loglevel },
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

	fs.mkdir(RUNTIME_DIR, 0o700);
	if (!fs.writefile(TMP_CONFIG_PATH, sprintf('%.2J\n', config))) {
		write_err(`无法写入临时配置文件: ${TMP_CONFIG_PATH}`);
		return 1;
	}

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

	try { fs.chmod(CONFIG_PATH, 0o600); } catch (e) {}
	clear_err();
	return 0;
}

exit(main());
