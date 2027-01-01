'use strict';
'require view';
'require form';
'require rpc';
'require ui';
'require uci';

var callServiceAction = rpc.declare({
	object: 'luci.manaray',
	method: 'service_action',
	params: [ 'action' ],
	expect: {}
});

return view.extend({
	load: function() {
		return uci.load('manaray');
	},

	handleAction: function(action, ev) {
		var btn = ev ? ev.target : null;
		if (btn)
			btn.disabled = true;
		return callServiceAction(action).then(function(res) {
			var ok = !!(res && res.ok);
			var msg = (res && (res.message || res.detail)) ? (res.message || res.detail) : '';
			if (!msg)
				msg = ok ? _('操作成功') : _('操作失败');
			ui.addNotification(null, E('p', {}, msg), ok ? 'info' : 'danger');
		}).catch(function(err) {
			ui.addNotification(null, E('p', {}, _('操作失败：') + (err && err.message ? err.message : err)), 'danger');
		}).finally(function() {
			if (btn)
				btn.disabled = false;
		});
	},

	render: function() {
		var self = this;
		var m = new form.Map('manaray', _('ManaRay 概览'),
			_('用于 OpenWrt 25.12 的轻量 Xray 管理插件，基于 fw4/nftables 透明代理与分流规则。'));

		var s = m.section(form.NamedSection, 'global', 'global', _('服务控制'));
		s.anonymous = true;
		s.addremove = false;

		var o;

		o = s.option(form.DummyValue, '_actions', _('服务操作'));
		o.rawhtml = true;
		o.cfgvalue = function() { return ''; };
		o.render = function(option_index, section_id, in_table) {
			var btns = E('div', { 'style': 'display:flex;gap:8px;flex-wrap:wrap;' }, [
				E('button', {
					'class': 'btn cbi-button cbi-button-positive',
					'click': function(ev) { return self.handleAction('start', ev); }
				}, _('启动服务')),
				E('button', {
					'class': 'btn cbi-button cbi-button-negative',
					'click': function(ev) { return self.handleAction('stop', ev); }
				}, _('停止服务')),
				E('button', {
					'class': 'btn cbi-button cbi-button-action',
					'click': function(ev) { return self.handleAction('restart', ev); }
				}, _('重启服务'))
			]);
			return E('div', { 'class': 'cbi-value' }, [
				E('label', { 'class': 'cbi-value-title' }, _('服务操作')),
				E('div', { 'class': 'cbi-value-field' }, btns)
			]);
		};

		o = s.option(form.Flag, 'enabled', _('启用服务'));
		o.rmempty = false;

		o = s.option(form.ListValue, 'proxy_mode', _('代理模式'));
		o.value('none', _('关闭透明代理（仅 SOCKS5）'));
		o.value('tproxy', _('TPROXY（推荐）'));
		o.value('redirect', _('REDIRECT（仅 TCP）'));
		o.default = 'tproxy';
		o.rmempty = false;

		o = s.option(form.Flag, 'ipv6_proxy', _('启用 IPv6 透明代理'));
		o.depends('proxy_mode', 'tproxy');
		o.default = '0';
		o.rmempty = false;

		o = s.option(form.Value, 'socks_port', _('本地 SOCKS5 端口'));
		o.datatype = 'port';
		o.default = '10808';
		o.rmempty = false;

		o = s.option(form.Value, 'tproxy_port', _('透明代理监听端口'));
		o.datatype = 'port';
		o.default = '10809';
		o.rmempty = false;
		o.validate = function(section_id, value) {
			var socksPort = this.section.formvalue(section_id, 'socks_port');
			if (value && socksPort && String(value) === String(socksPort))
				return _('透明代理监听端口不能与 SOCKS5 端口相同');
			return true;
		};

		o = s.option(form.Value, 'lan_ifname', _('LAN 接口'));
		o.default = 'br-lan';
		o.rmempty = false;
		o.depends('proxy_mode', 'tproxy');
		o.depends('proxy_mode', 'redirect');

		s = m.section(form.NamedSection, 'global', 'global', _('高级设置'));
		s.anonymous = true;
		s.addremove = false;

		o = s.option(form.ListValue, 'loglevel', _('日志级别'));
		o.value('debug', 'debug');
		o.value('info', 'info');
		o.value('warning', 'warning');
		o.value('error', 'error');
		o.value('none', 'none');
		o.default = 'error';
		o.rmempty = false;

		o = s.option(form.Value, 'xray_bin', _('Xray 可执行文件路径'));
		o.default = '/usr/bin/xray';
		o.rmempty = false;

		o = s.option(form.Value, 'asset_dir', _('Geo 资源目录'));
		o.default = '/usr/share/xray';
		o.rmempty = false;

		o = s.option(form.Value, 'dns_foreign', _('国外 DNS'));
		o.default = '1.1.1.1';
		o.rmempty = false;

		o = s.option(form.Value, 'dns_domestic', _('国内 DNS'));
		o.default = '223.5.5.5';
		o.rmempty = false;

		var cssLink = document.querySelector('link[data-manaray-css="1"]');
		if (!cssLink) {
			cssLink = E('link', {
				'rel': 'stylesheet',
				'href': L.resource('manaray/common.css'),
				'data-manaray-css': '1'
			});
			document.head.appendChild(cssLink);
		}

		return m.render();
	}
});
