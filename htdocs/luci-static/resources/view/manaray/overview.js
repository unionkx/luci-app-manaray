'use strict';
'require view';
'require form';
'require rpc';
'require uci';
'require ui';
'require poll';

var callStatus = rpc.declare({ object: 'luci.manaray', method: 'status', expect: {} });
var callTestProxy = rpc.declare({ object: 'luci.manaray', method: 'test_proxy', expect: {} });
var callServiceAction = rpc.declare({ object: 'luci.manaray', method: 'service_action', params: ['action'], expect: {} });
var callUpdateGeoIP = rpc.declare({ object: 'luci.manaray', method: 'update_geoip', expect: {} });
var callUpdateGeoSite = rpc.declare({ object: 'luci.manaray', method: 'update_geosite', expect: {} });
var callCheckGeo = rpc.declare({ object: 'luci.manaray', method: 'check_geo_update', expect: {} });

function ensureStyle() {
	if (document.getElementById('manaray-common-style'))
		return;
	var link = document.createElement('link');
	link.id = 'manaray-common-style';
	link.rel = 'stylesheet';
	link.href = L.resource('manaray/common.css');
	document.head.appendChild(link);
}

function badge(ok, yesText, noText) {
	return E('span', {
		'class': 'label ' + (ok ? 'success' : 'danger'),
		'style': 'display:inline-block;padding:2px 8px;border-radius:4px;font-size:12px;line-height:1.4;color:#fff;background:' + (ok ? '#2b8a3e' : '#c92a2a')
	}, ok ? yesText : noText);
}

function renderStatusContent(st) {
	if (!st || typeof st !== 'object') return E('em', {}, _('加载中...'));
	return E('table', { 'class': 'table', 'style': 'table-layout:fixed;width:100%;' }, [
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left', 'width': '25%' }, _('Xray Core')),
			E('td', { 'class': 'td left', 'style': 'word-break:break-word;overflow-wrap:anywhere;' }, [
				badge(st.running, _('运行中') + (st.pid ? ' (PID ' + st.pid + ')' : ''), _('已停止')),
				'  ',
				E('span', { 'style': 'opacity:.8;font-size:12px;word-break:break-word;overflow-wrap:anywhere;' }, st.xray_version || ''),
				st.xray_bin ? E('div', { 'style': 'opacity:.75;font-size:11px;margin-top:2px;word-break:break-all;overflow-wrap:anywhere;' }, _('二进制') + ': ' + st.xray_bin) : ''
			])
		]),
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, _('透明代理')),
			E('td', { 'class': 'td left', 'style': 'word-break:break-word;overflow-wrap:anywhere;' }, [
				badge(st.tproxy_active, _('已启用'), _('未启用')),
				'  ',
				E('span', { 'style': 'opacity:.8;font-size:12px;' },
					st.tproxy_active
						? ((st.proxy_mode || 'tproxy').toUpperCase() + ' · IPv4: ' + (st.route_v4_active ? 'OK' : 'OFF') + ' / IPv6: ' + ((st.ipv6_proxy === '1' || st.ipv6_proxy === 1) ? (st.route_v6_active ? 'OK' : 'OFF') : 'Disabled'))
						: _('当前未运行'))
			])
		]),
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, _('当前节点')),
			E('td', { 'class': 'td left', 'style': 'word-break:break-word;overflow-wrap:anywhere;' }, st.current_node_name ? st.current_node_name : E('em', {}, _('未选择')))
		]),
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, _('规则数据')),
			E('td', { 'class': 'td left', 'style': 'word-break:break-word;overflow-wrap:anywhere;' }, [
				badge(st.has_geosite, 'geosite.dat OK', 'geosite.dat Missing'),
				' ',
				badge(st.has_geoip, 'geoip.dat OK', 'geoip.dat Missing'),
				'  ',
				E('span', { 'style': 'opacity:.8;font-size:12px;word-break:break-word;overflow-wrap:anywhere;' }, _('节点数：') + ' ' + (st.node_count || 0) + ' · ' + (st.asset_dir || ''))
			])
		])
	]);
}

return view.extend({
	load: function() {
		return Promise.all([uci.load('manaray'), callStatus()]);
	},

	render: function(data) {
		ensureStyle();
		var status = data[1] || {};
		var m = new form.Map('manaray', _('ManaRay'), _('用于 OpenWrt 25.12 的轻量 Xray 管理插件，支持透明代理和分流规则。'));

		var statusBox = E('div', { 'id': 'manaray-status-box', 'class': 'cbi-section', 'style': 'overflow-x:hidden;' }, [
			E('div', { 'class': 'alert-message warning', 'style': 'margin-bottom:10px;' },
				_('使用 TPROXY 透明代理时，请在防火墙中关闭软件/硬件 Flow Offloading；REDIRECT 模式仅适用于 TCP，不承诺 UDP/IPv6 能力。')),
			E('h3', {}, _('服务状态')),
			E('div', { 'id': 'manaray-status-content' }, [renderStatusContent(status)]),
			E('div', { 'style': 'margin-top:10px;display:flex;gap:8px;flex-wrap:wrap;' }, [
				E('button', { 'class': 'cbi-button cbi-button-apply', 'click': function() {
					ui.showModal(_('测试代理'), [E('p', { 'class': 'spinning' }, _('正在测试 SOCKS5 连通性...'))]);
					callTestProxy().then(function(res) {
						ui.hideModal();
						if (res && res.ok)
							ui.addNotification(null, E('p', {}, _('代理测试通过（HTTP %s，%d ms）。').format(res.http_code, res.latency_ms)), 'info');
						else
							ui.addNotification(null, E('p', {}, _('代理测试失败（HTTP %s）。').format(res ? res.http_code : '000')), 'warning');
					}).catch(function(e) { ui.hideModal(); ui.addNotification(null, E('p', {}, _('测试错误：') + e.message), 'error'); });
				} }, _('测试连通性')),
				E('button', { 'class': 'cbi-button cbi-button-action', 'click': function() {
					ui.showModal(_('正在重启'), [E('p', { 'class': 'spinning' }, _('正在重启 ManaRay 服务...'))]);
					callServiceAction('restart').then(function() {
						return new Promise(function(resolve) { setTimeout(resolve, 1500); }).then(callStatus);
					}).then(function(st) {
						ui.hideModal();
						var el = document.getElementById('manaray-status-content');
						if (el && st) {
							el.innerHTML = '';
							el.appendChild(renderStatusContent(st));
						}
						ui.addNotification(null, E('p', {}, _('ManaRay 已重启。')), 'info');
					}).catch(function(e) { ui.hideModal(); ui.addNotification(null, E('p', {}, _('重启失败：') + e.message), 'error'); });
				} }, _('重启服务'))
			])
		]);

		poll.add(function() {
			return callStatus().then(function(st) {
				var el = document.getElementById('manaray-status-content');
				if (el) {
					el.innerHTML = '';
					el.appendChild(renderStatusContent(st));
				}
			});
		}, 5);

		var s = m.section(form.NamedSection, 'global', 'global', _('基本设置'));
		s.anonymous = true;

		var o;
		o = s.option(form.Flag, 'enabled', _('启用 ManaRay'));
		o.rmempty = false;

		o = s.option(form.ListValue, 'current_node', _('当前节点'));
		o.value('', _('-- 选择节点 --'));
		uci.sections('manaray', 'node', function(n) {
			var label = n.name || ((n.address || '') + ':' + (n.port || ''));
			o.value(n['.name'], '[' + (n.protocol || 'vmess').toUpperCase() + '] ' + label);
		});

		o = s.option(form.Flag, 'enable_transparent', _('启用透明代理'));
		o.default = '1';
		o.rmempty = false;
		o.description = _('关闭后仅保留本地 SOCKS5 代理，不接管 LAN 透明流量。');

		o = s.option(form.ListValue, 'proxy_mode', _('代理接管方式'));
		o.value('tproxy', _('TPROXY（TCP/UDP，透明代理）'));
		o.value('redirect', _('REDIRECT（仅 TCP，透明代理）'));
		o.default = 'tproxy';
		o.rmempty = false;
		o.depends('enable_transparent', '1');
		o.description = _('TPROXY 支持 TCP/UDP；REDIRECT 仅适用于 TCP，不承诺 UDP/IPv6。');

		o = s.option(form.Flag, 'ipv6_proxy', _('启用 IPv6 双栈'));
		o.depends({ 'enable_transparent': '1', 'proxy_mode': 'tproxy' });
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Value, 'lan_ifname', _('LAN 接口'));
		o.default = 'br-lan';
		o.placeholder = 'br-lan';
		o.depends('enable_transparent', '1');

		o = s.option(form.Value, 'socks_port', _('本地 SOCKS5 端口'));
		o.datatype = 'port';
		o.default = '10808';

		o = s.option(form.Value, 'tproxy_port', _('TPROXY / REDIRECT 监听端口'));
		o.datatype = 'port';
		o.default = '10809';
		o.depends('enable_transparent', '1');

		o = s.option(form.Value, 'outbound_mark', _('出站防回环标记'));
		o.datatype = 'uinteger';
		o.default = '255';
		o.depends('enable_transparent', '1');
		o.description = _('匹配 Xray 出站 sockopt.mark 与 nftables 绕行规则（默认 255 / 0xff）。');

		o = s.option(form.Value, 'dns_foreign', _('国外 DNS'));
		o.default = '1.1.1.1';

		o = s.option(form.Value, 'dns_domestic', _('国内 DNS'));
		o.default = '223.5.5.5';

		o = s.option(form.Value, 'xray_bin', _('Xray 二进制路径'));
		o.default = '/usr/bin/xray';
		o.placeholder = '/usr/bin/xray';
		o.description = _('自动回退：/usr/bin/xray、/usr/local/bin/xray。');

		o = s.option(form.Value, 'asset_dir', _('规则目录（Geo 数据目录）'));
		o.value('/usr/share/xray', '/usr/share/xray');
		o.value('/usr/share/v2ray', '/usr/share/v2ray');
		o.default = '/usr/share/xray';
		o.description = _('目录中应包含 geoip.dat 和 geosite.dat。');

		o = s.option(form.ListValue, 'loglevel', _('日志级别'));
		o.value('debug', 'debug');
		o.value('info', 'info');
		o.value('warning', 'warning');
		o.value('error', 'error');
		o.value('none', 'none');
		o.default = 'warning';

		var sr = m.section(form.NamedSection, 'rules', 'rules', _('GeoIP / GeoSite 规则数据更新'));
		sr.anonymous = true;

		o = sr.option(form.DummyValue, '_geoip_path', _('GeoIP 路径'));
		o.cfgvalue = function() {
			var dir = uci.get('manaray', 'global', 'asset_dir') || '/usr/share/xray';
			return dir.replace(/\/+$/, '') + '/geoip.dat';
		};

		o = sr.option(form.DummyValue, '_geosite_path', _('GeoSite 路径'));
		o.cfgvalue = function() {
			var dir = uci.get('manaray', 'global', 'asset_dir') || '/usr/share/xray';
			return dir.replace(/\/+$/, '') + '/geosite.dat';
		};

		o = sr.option(form.ListValue, 'geo_source', _('更新源'));
		o.value('xray-rules-dat', 'Xray-rules-dat');
		o.value('domain-list-community', 'domain-list-community');
		o.default = 'xray-rules-dat';

		o = sr.option(form.Flag, 'geo_auto_update', _('每周自动更新一次'));
		o.default = '0';
		o.rmempty = false;

		var geoBar = E('div', { 'class': 'cbi-section' }, [
			E('p', { 'style': 'opacity:.8;margin-bottom:8px;' }, _('更新规则数据后无需改节点配置；失败时保留旧文件。')),
			E('div', { 'style': 'margin-top:10px;display:flex;gap:8px;flex-wrap:wrap;' }, [
				E('button', { 'class': 'cbi-button cbi-button-apply', 'click': function() {
					var src = uci.get('manaray', 'rules', 'geo_source') || 'xray-rules-dat';
					if (src === 'domain-list-community') {
						ui.addNotification(null, E('p', {}, _('domain-list-community 仅提供 GeoSite，不提供 GeoIP。请将更新源切换为 Xray-rules-dat 后再更新 GeoIP。')), 'warning');
						return;
					}
					ui.showModal(_('正在更新 GeoIP'), [E('p', { 'class': 'spinning' }, _('正在下载 GeoIP 数据...'))]);
					callUpdateGeoIP().then(function(r) {
						ui.hideModal();
						if (r && r.ok) ui.addNotification(null, E('p', {}, _('GeoIP 更新完成')), 'info');
						else ui.addNotification(null, E('p', {}, _('GeoIP 更新失败: ') + ((r && r.error) || '')), 'error');
					}).catch(function(e) { ui.hideModal(); ui.addNotification(null, E('p', {}, _('GeoIP 更新失败: ') + e.message), 'error'); });
				} }, _('更新 GeoIP')),
				E('button', { 'class': 'cbi-button cbi-button-apply', 'click': function() {
					ui.showModal(_('正在更新 GeoSite'), [E('p', { 'class': 'spinning' }, _('正在下载 GeoSite 数据...'))]);
					callUpdateGeoSite().then(function(r) {
						ui.hideModal();
						if (r && r.ok) ui.addNotification(null, E('p', {}, _('GeoSite 更新完成')), 'info');
						else ui.addNotification(null, E('p', {}, _('GeoSite 更新失败: ') + ((r && r.error) || '')), 'error');
					}).catch(function(e) { ui.hideModal(); ui.addNotification(null, E('p', {}, _('GeoSite 更新失败: ') + e.message), 'error'); });
				} }, _('更新 GeoSite')),
				E('button', { 'class': 'cbi-button cbi-button-action', 'click': function() {
					ui.showModal(_('检查更新源'), [E('p', { 'class': 'spinning' }, _('正在检查更新源...'))]);
					callCheckGeo().then(function(r) {
						ui.hideModal();
						var src = (r && r.source) || 'xray-rules-dat';
						var url = (src === 'domain-list-community')
							? 'https://github.com/v2fly/domain-list-community/releases'
							: 'https://github.com/XTLS/Xray-rules-dat/releases';
						ui.addNotification(null, E('p', {}, _('当前更新源：%s。发布页：').format(src) + url), 'info');
					}).catch(function(e) { ui.hideModal(); ui.addNotification(null, E('p', {}, _('检查失败: ') + e.message), 'error'); });
				} }, _('检查更新'))
			])
		]);

		return m.render().then(function(mapEl) {
			return E('div', {}, [statusBox, mapEl, geoBar]);
		});
	}
});
