#!/usr/bin/env ucode
'use strict';

import { cursor } from 'uci';

function as_list(val) {
	if (type(val) == 'array') {
		let out = [];
		for (let v in val) {
			let s = trim('' + (v ?? ''));
			if (length(s) > 0) push(out, s);
		}
		return out;
	}
	if (type(val) == 'string') {
		let out = [];
		for (let part in split(val, /[\r\n,]+/)) {
			let s = trim(part);
			if (length(s) > 0) push(out, s);
		}
		return out;
	}
	return [];
}

function as_int(val, def) {
	let n = int(val);
	return (val == null || val == '' || n != n) ? def : n;
}

function as_bool(val, def) {
	if (val == null || val == '') return def;
	return (val == '1' || val == 'true' || val == true);
}

function build_stream_settings(node, outbound_mark) {
	let network = node.network || 'tcp';
	let security = node.security || 'none';
	let ss = {
		network: network,
		sockopt: {
			mark: outbound_mark
		}
	};

	if (network == 'ws') {
		let ws = {
			path: node.ws_path || '/'
		};
		if (node.ws_host && length(trim(node.ws_host)) > 0) {
			ws.headers = { Host: trim(node.ws_host) };
		}
		ss.wsSettings = ws;
	} else if (network == 'grpc') {
		ss.grpcSettings = {
			serviceName: node.grpc_service_name || '',
			multiMode: false
		};
	} else if (network == 'httpupgrade') {
		let hu = {
			path: node.ws_path || '/'
		};
		if (node.ws_host && length(trim(node.ws_host)) > 0) {
			hu.host = trim(node.ws_host);
		}
		ss.httpupgradeSettings = hu;
	}

	if (security == 'tls') {
		let tls = {
			allowInsecure: as_bool(node.tls_insecure, false)
		};
		if (node.tls_sni && length(trim(node.tls_sni)) > 0) {
			tls.serverName = trim(node.tls_sni);
		} else if (node.ws_host && length(trim(node.ws_host)) > 0) {
			tls.serverName = trim(node.ws_host);
		}
		if (node.tls_fp && length(trim(node.tls_fp)) > 0) {
			tls.fingerprint = trim(node.tls_fp);
		}
		if (node.tls_alpn && length(trim(node.tls_alpn)) > 0) {
			tls.alpn = as_list(node.tls_alpn);
		}
		ss.security = 'tls';
		ss.tlsSettings = tls;
	} else if (security == 'reality') {
		let r = {
			fingerprint: (node.tls_fp && length(trim(node.tls_fp)) > 0) ? trim(node.tls_fp) : 'chrome',
			publicKey: trim(node.reality_pbk || ''),
			shortId: trim(node.reality_sid || '')
		};
		if (node.tls_sni && length(trim(node.tls_sni)) > 0) {
			r.serverName = trim(node.tls_sni);
		}
		if (node.reality_spx && length(trim(node.reality_spx)) > 0) {
			r.spiderX = trim(node.reality_spx);
		}
		ss.security = 'reality';
		ss.realitySettings = r;
	}

	return ss;
}

function build_proxy_outbound(node, outbound_mark) {
	let proto = lc(node.protocol || 'vmess');
	let addr = trim(node.address || '');
	let port = as_int(node.port, 443);

	if (length(addr) == 0) {
		die('Current node address is empty\n');
	}

	let outbound = {
		tag: 'proxy',
		protocol: proto,
		streamSettings: build_stream_settings(node, outbound_mark)
	};

	if (proto == 'vmess') {
		outbound.settings = {
			// Flat settings format (compatible with Xray 25.10.15+; required by 26.12.22+)
			// User info directly in settings, not nested under vnext[]
			address: addr,
			port: port,
			users: [
				{
					id: trim(node.uuid || ''),
					alterId: as_int(node.alter_id, 0),
					security: node.security_method || 'auto'
				}
			]
		};
	} else if (proto == 'vless') {
		let user = {
			id: trim(node.uuid || ''),
			encryption: trim(node.encryption || 'none') || 'none'
		};
		if (node.flow && length(trim(node.flow)) > 0) {
			user.flow = trim(node.flow);
		}
		outbound.settings = {
			// Flat settings format (compatible with Xray 25.10.15+; required by 26.12.22+)
			// User info directly in settings, not nested under vnext[]
			address: addr,
			port: port,
			users: [ user ]
		};
	} else if (proto == 'trojan') {
		outbound.settings = {
			// Flat settings format (compatible with Xray 25.10.15+; required by 26.12.22+)
			// Server info directly in settings, not nested under servers[]
			address: addr,
			port: port,
			password: trim(node.password || '')
		};
	} else if (proto == 'shadowsocks') {
		outbound.settings = {
			// Flat settings format (compatible with Xray 25.10.15+; required by 26.12.22+)
			// Server info directly in settings, not nested under servers[]
			address: addr,
			port: port,
			method: node.ss_method || 'aes-256-gcm',
			password: trim(node.password || '')
		};
	} else {
		die(`Unsupported protocol: ${proto}\n`);
	}

	return outbound;
}

let uci = cursor();
let g = uci.get_all('manaray', 'global') || {};
let r = uci.get_all('manaray', 'rules') || {};

let current_node_id = trim(g.current_node || '');
let node = null;

if (length(current_node_id) > 0) {
	node = uci.get_all('manaray', current_node_id);
}
if (!node) {
	uci.foreach('manaray', 'node', (s) => {
		if (!node) node = s;
	});
}
if (!node) {
	die('No node configured in /etc/config/manaray\n');
}

let socks_port = as_int(g.socks_port, 10808);
let tproxy_port = as_int(g.tproxy_port, 10809);
let outbound_mark = as_int(g.outbound_mark, 255);
let enable_transparent = g.enable_transparent;
let enable_tproxy = (enable_transparent == null || enable_transparent == '')
	? as_bool(g.enable_tproxy, false)
	: as_bool(enable_transparent, false);
let proxy_mode = g.proxy_mode || 'tproxy';
if (proxy_mode == 'none' || proxy_mode == 'off' || proxy_mode == 'disabled' || proxy_mode == '0')
	enable_tproxy = false;
else if (proxy_mode == 'tproxy' || proxy_mode == 'redirect')
	enable_tproxy = true;
if (proxy_mode != 'tproxy' && proxy_mode != 'redirect') proxy_mode = 'tproxy';
let loglevel = g.loglevel || 'warning';
let dns_foreign = trim(g.dns_foreign || '1.1.1.1');
let dns_domestic = trim(g.dns_domestic || '223.5.5.5');

let inbounds = [
	{
		tag: 'socks-in',
		port: socks_port,
		listen: '127.0.0.1',
		protocol: 'socks',
		settings: {
			auth: 'noauth',
			udp: true
		}
	}
];

if (enable_tproxy) {
	let transparent = {
		tag: 'transparent-in',
		port: tproxy_port,
		protocol: 'dokodemo-door',
		settings: {
			network: (proxy_mode == 'redirect') ? 'tcp' : 'tcp,udp',
			followRedirect: true
		},
		sniffing: {
			enabled: true,
			destOverride: (proxy_mode == 'redirect') ? [ 'http', 'tls' ] : [ 'http', 'tls', 'quic' ],
			routeOnly: true
		}
	};
	if (proxy_mode != 'redirect') {
		transparent.streamSettings = {
			sockopt: {
				tproxy: 'tproxy'
			}
		};
	}
	push(inbounds, transparent);
}

let mode = r.mode || 'gfw';
if (mode != 'gfw' && mode != 'bypass_cn' && mode != 'global') mode = 'gfw';

let direct_domains = as_list(r.direct_domain);
let direct_ips = as_list(r.direct_ip);
let proxy_domains = as_list(r.proxy_domain);
let proxy_ips = as_list(r.proxy_ip);
let block_domains = as_list(r.block_domain);

let routing_rules = [];

// 1. Private IPs always direct
push(routing_rules, {
	type: 'field',
	ip: [ 'geoip:private' ],
	outboundTag: 'direct'
});

// 2. Custom blocked domains
if (length(block_domains) > 0) {
	push(routing_rules, {
		type: 'field',
		domain: block_domains,
		outboundTag: 'block'
	});
}

// 3. Custom direct rules
if (length(direct_domains) > 0) {
	push(routing_rules, {
		type: 'field',
		domain: direct_domains,
		outboundTag: 'direct'
	});
}
if (length(direct_ips) > 0) {
	push(routing_rules, {
		type: 'field',
		ip: direct_ips,
		outboundTag: 'direct'
	});
}

// 4. Custom proxy rules
if (length(proxy_domains) > 0) {
	push(routing_rules, {
		type: 'field',
		domain: proxy_domains,
		outboundTag: 'proxy'
	});
}
if (length(proxy_ips) > 0) {
	push(routing_rules, {
		type: 'field',
		ip: proxy_ips,
		outboundTag: 'proxy'
	});
}

// 5. Mode rules
if (mode == 'gfw') {
	push(routing_rules, {
		type: 'field',
		domain: [ 'geosite:gfw' ],
		outboundTag: 'proxy'
	});
	push(routing_rules, {
		type: 'field',
		network: 'tcp,udp',
		outboundTag: 'direct'
	});
} else if (mode == 'bypass_cn') {
	push(routing_rules, {
		type: 'field',
		domain: [ 'geosite:cn' ],
		outboundTag: 'direct'
	});
	push(routing_rules, {
		type: 'field',
		ip: [ 'geoip:cn' ],
		outboundTag: 'direct'
	});
	push(routing_rules, {
		type: 'field',
		network: 'tcp,udp',
		outboundTag: 'proxy'
	});
} else if (mode == 'global') {
	push(routing_rules, {
		type: 'field',
		network: 'tcp,udp',
		outboundTag: 'proxy'
	});
}

let dns_servers = [];
if (mode == 'gfw') {
	push(dns_servers, { address: dns_foreign, port: 53, domains: [ 'geosite:gfw' ] });
	push(dns_servers, { address: dns_domestic, port: 53, domains: [ 'geosite:cn' ], expectIPs: [ 'geoip:cn' ] });
	push(dns_servers, dns_domestic);
} else if (mode == 'bypass_cn') {
	push(dns_servers, { address: dns_domestic, port: 53, domains: [ 'geosite:cn' ], expectIPs: [ 'geoip:cn' ] });
	push(dns_servers, dns_foreign);
	push(dns_servers, dns_domestic);
} else {
	// global / all
	push(dns_servers, dns_foreign);
	push(dns_servers, dns_domestic);
}

let config = {
	log: {
		loglevel: loglevel
	},
	dns: {
		servers: dns_servers
	},
	inbounds: inbounds,
	outbounds: [
		{
			tag: 'direct',
			protocol: 'freedom',
			streamSettings: {
				sockopt: {
					mark: outbound_mark
				}
			}
		},
		build_proxy_outbound(node, outbound_mark),
		{
			tag: 'block',
			protocol: 'blackhole'
		}
	],
	routing: {
		domainStrategy: 'IPIfNonMatch',
		rules: routing_rules
	}
};

print(sprintf('%.2J\n', config));
