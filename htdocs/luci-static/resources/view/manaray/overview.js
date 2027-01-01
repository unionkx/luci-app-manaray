'use strict';
'require view';
'require form';
'require rpc';
'require ui';
'require uci';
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
	params: [ 'action' ],
	expect: {}
});

var pollBusy = false;

function formatBytes(bytes) {
	var n = Number(bytes || 0);
	if (!n || n <= 0)
		return '0 B';
	var units = [ 'B', 'KB', 'MB', 'GB' ];
	var i = 0;
	while (n >= 1024 && i < units.length - 1) {
		n /= 1024;
		i++;
	}
	return (i === 0 ? String(Math.round(n)) : n.toFixed(1)) + ' ' + units[i];
}

function makeBadge(text, cls) {
	return E('span', { 'class': 'label ' + cls }, text);
}

return view.extend({
	load: function() {
		return Promise.all([
			uci.load('manaray'),
			callStatus()
		]);
	},

	renderStatusCard: function(st) {
		var running = !!(st && st.running);
		var pid = (st && st.pid) ? st.pid : 0;
		var ver = (st && st.xray_version) ? st.xray_version : _('未知');
		var nodeText = (st && st.current_node_label) ? st.current_node_label : E('em', {}, _('未选择'));

		var geoipOk = !!(st && st.geoip && st.geoip.exists);
		var geositeOk = !!(st && st.geosite && st.geosite.exists);

		var tpActive = !!(st && st.tproxy_active);
		var tpMode = (st && st.tproxy_mode) ? String(st.tproxy_mode).toUpperCase() : 'STOPPED';

		var self = this;

		var testBtn = E('button', {
			'class': 'btn cbi-button cbi-button-apply',
			'click': ui.createHandlerFn(this, function() {
				testBtn.disabled = true;
				return callTestProxy().then(function(res) {
					if (res && res.ok) {
						ui.addNotification(null, E('p', {}, _('SOCKS5 连通性测试通过：') + (res.message || 'OK')), 'info');
					} else {
						ui.addNotification(null, E('p', {}, _('SOCKS5 连通性测试失败：') + ((res && res.message) || _('未知错误'))), 'danger');
					}
				}).finally(function() {
					testBtn.disabled = false;
				});
			})
		}, _('测试连通性'));

		var restartBtn = E('button', {
			'class': 'btn cbi-button cbi-button-action',
			'click': ui.createHandlerFn(this, function() {
				restartBtn.disabled = true;
				return callServiceAction('restart').then(function(res) {
					if (res && res.ok) {
						ui.addNotification(null, E('p', {}, _('ManaRay 服务已重启')), 'info');
					} else {
						ui.addNotification(null, E('p', {}, _('服务重启失败：') + ((res && res.message) || '')), 'danger');
					}
					return self.refreshStatus();
				}).finally(function() {
					restartBtn.disabled = false;
				});
			})
		}, _('重启服务'));

		var toggleBtn = E('button', {
			'class': 'btn cbi-button ' + (running ? 'cbi-button-reset' : 'cbi-button-positive'),
			'click': ui.createHandlerFn(this, function() {
				var action = running ? 'stop' : 'start';
				toggleBtn.disabled = true;
				return callServiceAction(action).then(function(res) {
					if (res && res.ok) {
						ui.addNotification(null, E('p', {}, running ? _('已停止服务') : _('已启动服务')), 'info');
					} else {
						ui.addNotification(null, E('p', {}, _('操作失败：') + ((res && res.message) || '')), 'danger');
					}
					return self.refreshStatus();
				}).finally(function() {
					toggleBtn.disabled = false;
				});
			})
		}, running ? _('停止服务') : _('启动服务'));

		var rows = [
			E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td', 'style': 'width:22%' }, _('Xray Core')),
				E('td', { 'class': 'td' }, [
					running
						? makeBadge(_('运行中') + ' (PID ' + pid + ')', 'success')
						: makeBadge(_('未运行'), 'danger'),
					E('span', { 'style': 'margin-left:8px;opacity:.85' }, ver)
				])
			]),
			E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, _('当前节点')),
				E('td', { 'class': 'td', 'id': 'manaray-cur-node' }, nodeText)
			]),
			E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, _('透明代理')),
				E('td', { 'class': 'td' }, [
					tpActive ? makeBadge(tpMode + ' ' + _('已启用'), 'success') : makeBadge(_('未启用'), 'danger'),
					E('span', { 'style': 'margin-left:8px;opacity:.85' },
						_('端口') + ' ' + (st.tproxy_port || 10809) + ' · SOCKS5 ' + (st.socks_port || 10808))
				])
			]),
			E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, _('Geo 数据状态')),
				E('td', { 'class': 'td' }, [
					geoipOk
						? makeBadge('geoip.dat OK (' + formatBytes(st.geoip.size) + ')', 'success')
						: makeBadge('geoip.dat ' + _('缺失'), 'danger'),
					' ',
					geositeOk
						? makeBadge('geosite.dat OK (' + formatBytes(st.geosite.size) + ')', 'success')
						: makeBadge('geosite.dat ' + _('缺失'), 'danger'),
					E('span', { 'style': 'margin-left:8px;opacity:.85' },
						_('节点数') + ': ' + (st.node_count || 0) + ' · ' + (st.asset_dir || '/usr/share/xray'))
				])
			])
		];

		if (st && st.has_gen_error) {
			rows.push(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, _('最近校验错误')),
				E('td', { 'class': 'td' }, [
					makeBadge(_('配置校验失败'), 'danger'),
					E('div', { 'style': 'margin-top:4px;font-family:monospace;white-space:pre-wrap' }, st.gen_error)
				])
			]));
		}

		return E('div', { 'class': 'cbi-section', 'id': 'manaray-status-section' }, [
			E('h3', {}, _('服务状态')),
			E('table', { 'class': 'table' }, rows),
			E('div', { 'class': 'cbi-page-actions', 'style': 'justify-content:flex-start;border-top:0;margin-top:8px;padding-top:0' }, [
				testBtn,
				restartBtn,
				toggleBtn
			])
		]);
	},

	refreshStatus: function() {
		var self = this;
		if (pollBusy)
			return Promise.resolve();
		pollBusy = true;
		return callStatus().then(function(st) {
			var container = document.getElementById('manaray-status-section');
			if (!container || !container.parentNode)
				return;
			var fresh = self.renderStatusCard(st || {});
			container.parentNode.replaceChild(fresh, container);
		}).catch(function(err) {
			var msg = _('状态查询失败：') + ((err && err.message) || _('未知错误'));
			ui.addNotification(null, E('p', {}, msg), 'danger');
		}).finally(function() {
			pollBusy = false;
		});
	},

	render: function(data) {
		var st = (data && data[1]) ? data[1] : {};
		var self = this;

		var m = new form.Map('manaray', _('ManaRay'),
			_('用于 OpenWrt 25.12 的轻量 Xray 管理插件，基于 fw4/nftables 透明代理与分流规则。使用 TPROXY 透明代理时，请在防火墙中关闭软件/硬件 Flow Offloading；REDIRECT 仅适用于 TCP，不承诺 UDP/IPv6。'));

		var s = m.section(form.NamedSection, 'global', 'global', _('基本设置'));
		s.anonymous = true;
		s.addremove = false;
		s.tab('basic', _('基本设置'));
		s.tab('advanced', _('高级设置'));

		var o;

		o = s.taboption('basic', form.Flag, 'enabled', _('启用服务'));
		o.rmempty = false;
		o.default = '0';

		o = s.taboption('basic', form.ListValue, 'current_node', _('当前节点'));
		o.value('', _('-- 未选择 --'));
		uci.sections('manaray', 'node', function(sec) {
			var proto = String(sec.protocol || '').toUpperCase();
			var remark = sec.remark || sec.name || sec['.name'];
			o.value(sec['.name'], '[' + proto + '] ' + remark);
		});
		o.write = function(section_id, value) {
			uci.set('manaray', section_id, 'current_node', value || '');
		};

		o = s.taboption('basic', form.ListValue, 'proxy_mode', _('代理接管方式'),
			_('开启服务后随服务一并生效；none 仅保留 SOCKS5，不接管透明代理；tproxy 支持 TCP/UDP（可选 IPv6）；redirect 仅支持 TCP。'));
		o.value('none', _('关闭透明代理（仅 SOCKS5）'));
		o.value('tproxy', _('TPROXY（TCP/UDP 透明代理）'));
		o.value('redirect', _('REDIRECT（TCP 重定向）'));
		o.default = 'tproxy';
		o.rmempty = false;

		o = s.taboption('basic', form.Flag, 'ipv6_proxy', _('启用 IPv6 透明代理'));
		o.default = '0';
		o.rmempty = false;
		o.depends('proxy_mode', 'tproxy');

		o = s.taboption('basic', form.Value, 'lan_ifname', _('LAN 接口名称'));
		o.default = 'br-lan';
		o.rmempty = false;

		o = s.taboption('basic', form.Value, 'socks_port', _('本地 SOCKS5 端口'));
		o.datatype = 'port';
		o.default = '10808';
		o.rmempty = false;

		o = s.taboption('basic', form.Value, 'tproxy_port', _('透明代理监听端口'));
		o.datatype = 'port';
		o.default = '10809';
		o.rmempty = false;
		o.validate = function(section_id, value) {
			var mode = this.section.formvalue(section_id, 'proxy_mode') || uci.get('manaray', section_id, 'proxy_mode') || 'tproxy';
			if (mode === 'none')
				return true;
			var socks = this.section.formvalue(section_id, 'socks_port');
			if (String(value) === String(socks))
				return _('透明代理监听端口不能与 SOCKS5 端口相同');
			return true;
		};

		o = s.taboption('basic', form.Value, 'dns_domestic', _('国内 DNS'));
		o.default = '223.5.5.5';
		o.rmempty = false;

		o = s.taboption('basic', form.Value, 'dns_foreign', _('国外 DNS'));
		o.default = '1.1.1.1';
		o.rmempty = false;

		o = s.taboption('advanced', form.Value, 'xray_bin', _('Xray 二进制路径'));
		o.default = '/usr/bin/xray';
		o.rmempty = false;

		o = s.taboption('advanced', form.Value, 'asset_dir', _('Geo 数据目录'));
		o.default = '/usr/share/xray';
		o.rmempty = false;

		o = s.taboption('advanced', form.ListValue, 'loglevel', _('日志级别'));
		o.value('debug', 'debug');
		o.value('info', 'info');
		o.value('warning', 'warning');
		o.value('error', 'error');
		o.value('none', 'none');
		o.default = 'warning';
		o.rmempty = false;

		o = s.taboption('advanced', form.Value, 'tproxy_mark', _('TPROXY 路由标记'));
		o.default = '0x1';
		o.rmempty = false;

		o = s.taboption('advanced', form.Value, 'outbound_mark', _('出站连接标记'));
		o.default = '255';
		o.rmempty = false;

		o = s.taboption('advanced', form.Value, 'route_table', _('策略路由表号'));
		o.datatype = 'uinteger';
		o.default = '100';
		o.rmempty = false;

		var r = m.section(form.NamedSection, 'rules', 'rules', _('分流模式'));
		r.anonymous = true;
		r.addremove = false;

		o = r.option(form.ListValue, 'mode', _('路由分流模式'));
		o.value('bypass_cn', _('绕过大陆白名单（推荐）'));
		o.value('gfw', _('GFWList 模式（按代理列表匹配，其余直连）'));
		o.value('global', _('全局代理模式'));
		o.default = 'bypass_cn';
		o.rmempty = false;

		poll.add(function() {
			return self.refreshStatus();
		}, 5);

		return m.render().then(function(mapEl) {
			var cssLink = document.querySelector('link[data-manaray-css="1"]');
			if (!cssLink) {
				cssLink = E('link', {
					'rel': 'stylesheet',
					'href': L.resource('manaray/common.css'),
					'data-manaray-css': '1'
				});
				document.head.appendChild(cssLink);
			}
			var card = self.renderStatusCard(st);
			return E('div', { 'class': 'manaray-view' }, [
				card,
				mapEl
			]);
		});
	}
});
