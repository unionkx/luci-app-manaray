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

function validate_node_limits(node) {
	let checks = [
		['remark', 256],
		['address', 253],
		['uuid', 128],
		['password', 1024],
		['security_method', 64],
		['encryption', 128],
		['flow', 128],
		['ss_method', 128],
		['ws_path', 1024],
		['ws_host', 253],
		['grpc_service_name', 256],
		['tls_sni', 253],
		['tls_fp', 64],
		['tls_alpn', 256],
		['reality_pbk', 256],
		['reality_sid', 256],
		['reality_spx', 1024]
	];
	for (let c in checks) {
		let k = c[0];
		let maxlen = c[1];
		if (too_long(node[k], maxlen))
			return `节点字段过长: ${k}（最大 ${maxlen}）`;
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

function build_stream_settings(node, outbound_mark) {
	let net = lc(node.network ?? 'tcp');
	if (net === 'raw' || net === '')
		net = 'tcp';

	let sec = lc(node.security ?? 'none');
	if (sec === '')
		sec = 'none';
	if (sec !== 'none' && sec !== 'tls' && sec !== 'reality')
		return { err: `不支持的安全方式: ${sec}（仅支持 none/tls/reality）` };

	if (net !== 'tcp' && net !== 'ws' && net !== 'grpc' && net !== 'httpupgrade')
		return { err: `不支持的传输类型: ${net}（仅支持 tcp/ws/grpc/httpupgrade）` };
	if (sec === 'reality' && net !== 'tcp' && net !== 'grpc')
		return { err: 'REALITY 仅支持 tcp/grpc 传输，当前传输组合无效' };

	let stream = {
		network: net,
		security: sec,
		sockopt: {
			mark: outbound_mark
		}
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
	}

	if (sec === 'tls') {
		let tls_obj = {
			allowInsecure: to_bool(node.tls_insecure)
		};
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
		if (node.tls_fp != null && node.tls_fp !== '')
			tls_obj.fingerprint = node.tls_fp;
		let alpn = to_list(node.tls_alpn);
		if (length(alpn) > 0)
			tls_obj.alpn = alpn;
		stream.tlsSettings = tls_obj;
	} else if (sec === 'reality') {
		let pbk = trim(str(node.reality_pbk ?? ''));
		if (pbk === '')
			return { err: 'REALITY 节点缺少必填字段 publicKey (reality_pbk)' };

		let reality_obj = {
			show: false,
			publicKey: pbk,
			fingerprint: (node.tls_fp != null && node.tls_fp !== '') ? node.tls_fp : 'chrome'
		};
		let sni = node.tls_sni ?? '';
		if (sni !== '')
			reality_obj.serverName = sni;
		if (node.reality_sid != null && node.reality_sid !== '')
			reality_obj.shortId = node.reality_sid;
		if (node.reality_spx != null && node.reality_spx !== '')
			reality_obj.spiderX = node.reality_spx;
		stream.realitySettings = reality_obj;
	}

	return { data: stream };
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

		outbound.settings = {
			vnext: [
				{
					address: addr,
					port: port,
					users: [
						{
							id: uuid,
							alterId: to_int(node.alter_id, 0),
							security: (node.security_method != null && node.security_method !== '') ? node.security_method : 'auto'
						}
					]
				}
			]
		};
	} else if (proto === 'vless') {
		let uuid = trim(str(node.uuid ?? ''));
		if (uuid === '')
			return { err: 'VLESS 节点缺少必填字段 UUID' };

		let user = {
			id: uuid,
			encryption: (node.encryption != null && node.encryption !== '') ? node.encryption : 'none'
		};
		if (node.flow != null && node.flow !== '')
			user.flow = node.flow;

		outbound.settings = {
			vnext: [
				{
					address: addr,
					port: port,
					users: [ user ]
				}
			]
		};
	} else if (proto === 'trojan') {
		let pwd = str(node.password ?? '');
		if (pwd === '')
			return { err: 'Trojan 节点缺少必填字段 password' };

		outbound.settings = {
			servers: [
				{
					address: addr,
					port: port,
					password: pwd
				}
			]
		};
	} else if (proto === 'shadowsocks') {
		let pwd = str(node.password ?? '');
		let method = trim(str(node.ss_method ?? ''));
		if (pwd === '' || method === '')
			return { err: 'Shadowsocks 节点缺少必填字段 method 或 password' };

		outbound.settings = {
			servers: [
				{
					address: addr,
					port: port,
					method: method,
					password: pwd
				}
			]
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


