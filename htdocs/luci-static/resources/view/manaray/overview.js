'use strict';
'require view';
'require form';
'require rpc';
'require uci';
'require ui';
'require poll';

var callStatus = rpc.declare({
	object: 'luci.manaray',
	method: 'status',
	expect: {}
});

var callTestProxy = rpc.declare({
	object: 'luci.manaray',
	method: 'test_proxy',
	expect: {}
});

var callServiceAction = rpc.declare({
	object: 'luci.manaray',
	method: 'service_action',
	params: ['action'],
	expect: {}
});

function badge(ok, yesText, noText) {
	return E('span', {
		'style': 'display:inline-block;padding:2px 8px;border-radius:4px;font-size:12px;color:#fff;background:' +
			(ok ? '#2b8a3e' : '#c92a2a')
	}, ok ? yesText : noText);
}

function renderStatusContent(st) {
	if (!st || typeof st !== 'object') return E('em', {}, _('Loading...'));
	return E('table', { 'class': 'table' }, [
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left', 'width': '25%' }, _('Xray Core')),
			E('td', { 'class': 'td left' }, [
				badge(st.running, _('Running') + (st.pid ? ' (PID ' + st.pid + ')' : ''), _('Stopped')),
				'  ',
				E('span', { 'style': 'color:#666;font-size:12px;' }, st.xray_version || ''),
				st.xray_bin ? E('div', { 'style': 'color:#888;font-size:11px;margin-top:2px;' }, _('Binary') + ': ' + st.xray_bin) : ''
			])
		]),
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, _('TPROXY (fw4/nftables)')),
			E('td', { 'class': 'td left' }, [
				badge(st.tproxy_active, _('Active'), _('Inactive')),
				'  ',
				E('span', { 'style': 'color:#666;font-size:12px;' },
					st.tproxy_active
						? ('IPv4: ' + (st.route_v4_active ? 'OK' : 'OFF') + ' / IPv6: ' + ((st.ipv6_proxy === '1' || st.ipv6_proxy === 1) ? (st.route_v6_active ? 'OK' : 'OFF') : 'Disabled'))
						: _('当前未运行'))
			])
		]),
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, _('Current Node')),
			E('td', { 'class': 'td left' },
				st.current_node_name ? st.current_node_name : E('em', {}, _('None selected')))
		]),
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, _('Routing Assets')),
			E('td', { 'class': 'td left' }, [
				badge(st.has_geosite, 'geosite.dat OK', 'geosite.dat Missing'),
				' ',
				badge(st.has_geoip, 'geoip.dat OK', 'geoip.dat Missing'),
				'  ',
				E('span', { 'style': 'color:#666;font-size:12px;' },
					_('Nodes:') + ' ' + (st.node_count || 0))
			])
		])
	]);
}

return view.extend({
	load: function() {
		return Promise.all([
			uci.load('manaray'),
			callStatus()
		]);
	},

	render: function(data) {
		var status = data[1] || {};
		var statusBox = E('div', { 'id': 'manaray-status-box', 'class': 'cbi-section' }, [
			E('h3', {}, _('Service Status')),
			renderStatusContent(status),
			E('div', { 'style': 'margin-top:10px;display:flex;gap:8px;flex-wrap:wrap;' }, [
				E('button', {
					'class': 'cbi-button cbi-button-apply',
					'click': function() {
						ui.showModal(_('Testing Proxy'), [ E('p', { 'class': 'spinning' }, _('Testing SOCKS5 connectivity...')) ]);
						callTestProxy().then(function(res) {
							ui.hideModal();
							if (res && res.ok) {
								ui.addNotification(null, E('p', {}, _('Proxy test passed (HTTP %s, %d ms).').format(res.http_code, res.latency_ms)), 'info');
							} else {
								ui.addNotification(null, E('p', {}, _('Proxy test failed (HTTP %s).').format(res ? res.http_code : '000')), 'warning');
							}
						}).catch(function(e) {
							ui.hideModal();
							ui.addNotification(null, E('p', {}, _('Test error: ') + e.message), 'error');
						});
					}
				}, _('Test Connectivity')),
				E('button', {
					'class': 'cbi-button cbi-button-action',
					'click': function() {
						ui.showModal(_('Restarting'), [ E('p', { 'class': 'spinning' }, _('Restarting ManaRay service...')) ]);
						callServiceAction('restart').then(function() {
							return new Promise(function(resolve) { setTimeout(resolve, 1500); }).then(callStatus);
						}).then(function(st) {
							ui.hideModal();
							var el = document.getElementById('manaray-status-box');
							if (el && st) {
								el.replaceChild(renderStatusContent(st), el.children[1]);
							}
							ui.addNotification(null, E('p', {}, _('ManaRay restarted.')), 'info');
						}).catch(function(e) {
							ui.hideModal();
							ui.addNotification(null, E('p', {}, _('Restart failed: ') + e.message), 'error');
						});
					}
				}, _('Restart Service'))
			])
		]);

		poll.add(function() {
			return callStatus().then(function(st) {
				var el = document.getElementById('manaray-status-box');
				if (el && el.children[1]) {
					el.replaceChild(renderStatusContent(st), el.children[1]);
				}
			});
		}, 5);

		var m = new form.Map('manaray', _('ManaRay'),
			_('用于 OpenWrt 25.12 的轻量 Xray 管理插件，支持透明代理和分流规则。'));

		var s = m.section(form.NamedSection, 'global', 'global', _('基本设置'));
		s.anonymous = true;

		var o;
		o = s.option(form.Flag, 'enabled', _('启用 ManaRay'));
		o.rmempty = false;

		o = s.option(form.ListValue, 'current_node', _('当前节点'));
		o.value('', _('-- Select a node --'));
		uci.sections('manaray', 'node', function(n) {
			var label = n.name || ((n.address || '') + ':' + (n.port || ''));
			o.value(n['.name'], '[' + (n.protocol || 'vmess').toUpperCase() + '] ' + label);
		});

		o = s.option(form.Flag, 'enable_transparent', _('启用透明代理'),
			_('使用 fw4/nftables 接管局域网流量。请关闭软/硬件 Flow Offloading 以避免绕过代理规则。'));
		o.rmempty = false;

		o = s.option(form.ListValue, 'proxy_mode', _('代理接管方式'));
		o.value('tproxy', _('透明代理（TPROXY，支持 TCP/UDP）'));
		o.depends('enable_transparent', '1');
		o.default = 'tproxy';
		o.rmempty = false;
		o.description = _('当前版本仅支持 TPROXY（fw4/nftables）。');


		o = s.option(form.Flag, 'ipv6_proxy', _('Enable IPv6 Transparent Proxy'));
		o.depends('enable_transparent', '1');
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Value, 'lan_ifname', _('LAN Interface'));
		o.depends('enable_transparent', '1');
		o.default = 'br-lan';
		o.placeholder = 'br-lan';

		o = s.option(form.Value, 'socks_port', _('Local SOCKS5 Port'));
		o.datatype = 'port';
		o.default = '10808';

		o = s.option(form.Value, 'tproxy_port', _('TPROXY Listen Port'));
		o.depends('enable_transparent', '1');
		o.datatype = 'port';
		o.default = '10809';

		o = s.option(form.Value, 'outbound_mark', _('Outbound Anti-loop Mark'));
		o.datatype = 'uinteger';
		o.default = '255';
		o.description = _('Matches sockopt.mark in Xray outbounds and bypass rule in nftables (default 255 / 0xff).');

		o = s.option(form.Value, 'dns_foreign', _('Foreign DNS (GFW)'));
		o.default = '1.1.1.1';

		o = s.option(form.Value, 'dns_domestic', _('Domestic DNS (CN)'));
		o.default = '223.5.5.5';

		o = s.option(form.Value, 'xray_bin', _('Xray Binary Path'));
		o.default = '/usr/bin/xray';
		o.placeholder = '/usr/bin/xray';
		o.description = _('Path to Xray executable. Auto-fallback: /usr/bin/xray, /usr/local/bin/xray.');

		o = s.option(form.Value, 'asset_dir', _('Geo Data Directory'));
		o.default = '/usr/share/xray';
		o.description = _('Directory containing geosite.dat and geoip.dat.');

		o = s.option(form.ListValue, 'loglevel', _('Log Level'));
		o.value('debug', 'debug');
		o.value('info', 'info');
		o.value('warning', 'warning');
		o.value('error', 'error');
		o.value('none', 'none');
		o.default = 'warning';

		return m.render().then(function(mapEl) {
			return E('div', {}, [ statusBox, mapEl ]);
		});
	}
});
