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
			E('td', { 'class': 'td left', 'width': '25%' }, _('ManaRay 状态')),
			E('td', { 'class': 'td left', 'style': 'word-break:break-word;overflow-wrap:anywhere;' }, [
				badge(st.running, _('运行中') + (st.pid ? ' (PID ' + st.pid + ')' : ''), _('已停止')),
				'  ',
				E('span', { 'style': 'opacity:.8;font-size:12px;word-break:break-word;overflow-wrap:anywhere;' }, st.xray_version || '')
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
		o = s.option(form.ListValue, 'enabled', _('启用 ManaRay'));
		o.value('1', _('启用'));
		o.value('0', _('停用'));
		o.rmempty = false;

		o = s.option(form.ListValue, 'current_node', _('当前节点'));
		o.value('', _('-- 选择节点 --'));
		uci.sections('manaray', 'node', function(n) {
			var label = n.name || ((n.address || '') + ':' + (n.port || ''));
			o.value(n['.name'], '[' + (n.protocol || 'vmess').toUpperCase() + '] ' + label);
		});

		o = s.option(form.Value, '_proxy_mode_ui', _('代理方式'));
		o.rawhtml = true;
		o.cfgvalue = function(section_id) {
			var enabled = (uci.get('manaray', section_id, 'enable_transparent') ?? uci.get('manaray', section_id, 'enable_tproxy') ?? '1') === '1';
			var mode = uci.get('manaray', section_id, 'proxy_mode') || 'tproxy';
			if (mode !== 'tproxy' && mode !== 'redirect') mode = 'tproxy';
			if (!enabled) { enabled = true; mode = 'tproxy'; } // 不允许都不选，默认透明代理
			var ipv6 = (uci.get('manaray', section_id, 'ipv6_proxy') || '1') === '1';
			return JSON.stringify({ enabled: enabled, mode: mode, ipv6: ipv6 });
		};
		o.load = function(section_id) { return this.cfgvalue(section_id); };
		o.renderWidget = function(section_id, option_index, cfgvalue) {
			var v = { enabled: true, mode: 'tproxy', ipv6: true };
			try { v = JSON.parse(cfgvalue || '{}'); } catch(e) {}
			if (!v.enabled || (v.mode !== 'tproxy' && v.mode !== 'redirect')) { v.enabled = true; v.mode = 'tproxy'; }
			var idT = 'manaray-proxy-tproxy';
			var idR = 'manaray-proxy-redirect';
			var id6 = 'manaray-proxy-ipv6';
			var hidden = E('input', { id: this.cbid(section_id), name: this.cbid(section_id), type: 'hidden', value: cfgvalue || '' });
			var tproxy = E('input', { id: idT, type: 'checkbox', checked: (v.enabled && v.mode === 'tproxy') ? 'checked' : null });
			var redir  = E('input', { id: idR, type: 'checkbox', checked: (v.enabled && v.mode === 'redirect') ? 'checked' : null });
			var ipv6   = E('input', { id: id6, type: 'checkbox', checked: v.ipv6 ? 'checked' : null });
			function sync() {
				if (tproxy.checked) redir.checked = false;
				ipv6.disabled = !tproxy.checked;
				if (!tproxy.checked) ipv6.checked = false;
				hidden.value = JSON.stringify({ enabled: (tproxy.checked || redir.checked), mode: redir.checked ? 'redirect' : 'tproxy', ipv6: !!(tproxy.checked && ipv6.checked) });
			}
			tproxy.addEventListener('change', function() {
				if (tproxy.checked) { redir.checked = false; }
				else { tproxy.checked = true; redir.checked = false; } // 不能都不选
				sync();
			});
			redir.addEventListener('change', function() {
				if (redir.checked) { tproxy.checked = false; }
				else { tproxy.checked = true; redir.checked = false; } // 不能都不选
				sync();
			});
			sync();
			return E('div', { id: 'manaray-proxy-mode-row', style: 'display:flex;align-items:center;gap:28px;flex-wrap:wrap;' }, [
				hidden,
				E('label', { style: 'display:inline-flex;align-items:center;gap:6px;' }, [tproxy, E('span', {}, _('透明代理'))]),
				E('label', { id: 'manaray-proxy-ipv6-wrap', style: 'display:inline-flex;align-items:center;gap:6px;' }, [ipv6, E('span', {}, _('启用 IPv6 双栈'))]),
				E('label', { style: 'display:inline-flex;align-items:center;gap:6px;margin-left:28px;' }, [redir, E('span', {}, _('重定向 (REDIRECT)'))])
			]);
		};
		o.formvalue = function(section_id) {
			var el = document.getElementById(this.cbid(section_id));
			return el ? el.value : '';
		};
		o.write = function(section_id) {
			var tproxy = document.getElementById('manaray-proxy-tproxy');
			var redir = document.getElementById('manaray-proxy-redirect');
			var ipv6 = document.getElementById('manaray-proxy-ipv6');
			var useT = !!(tproxy && tproxy.checked);
			var useR = !!(redir && redir.checked);
			if (!useT && !useR) { useT = true; }
			var enabled = '1';
			var mode = useR ? 'redirect' : 'tproxy';
			var ipv6v = (useT && ipv6 && ipv6.checked) ? '1' : '0';
			uci.set('manaray', section_id, 'enable_transparent', enabled);
			uci.set('manaray', section_id, 'enable_tproxy', enabled);
			uci.set('manaray', section_id, 'proxy_mode', mode);
			uci.set('manaray', section_id, 'ipv6_proxy', ipv6v);
		};
		o.remove = function() {};
	o.validate = function() { return true; };

		o = s.option(form.Value, 'socks_port', _('本地 SOCKS5 端口'));
		o.datatype = 'port';
		o.default = '10808';

		o = s.option(form.Value, 'tproxy_port', _('TPROXY / REDIRECT 监听端口'));
		o.datatype = 'port';
		o.default = '10809';


		o = s.option(form.Value, 'dns_foreign', _('国外 DNS'));
		o.datatype = 'or(ip4addr,ip6addr,hostname)';
		o.default = '1.1.1.1';

		o = s.option(form.Value, 'dns_domestic', _('国内 DNS'));
		o.datatype = 'or(ip4addr,ip6addr,hostname)';
		o.default = '223.5.5.5';


		o = s.option(form.ListValue, 'loglevel', _('日志级别'));
		o.value('debug', 'debug');
		o.value('info', 'info');
		o.value('warning', 'warning');
		o.value('error', 'error');
		o.value('none', 'none');
		o.default = 'warning';

		var sr = m.section(form.NamedSection, 'rules', 'rules');
		sr.anonymous = true;
		sr.addremove = false;
		o = sr.option(form.ListValue, 'mode', _('分流模式'));
		o.value('bypass_cn', _('绕过大陆白名单（推荐）'));
		o.value('gfw', _('GFWList 模式'));
		o.value('global', _('全局代理模式'));
		o.default = 'gfw';

		return m.render().then(function(mapEl) {
			// 将分流模式移动到基本设置中，与日志级别同一行
			var modeField = mapEl.querySelector('[data-name="mode"]');
			var logField = mapEl.querySelector('[data-name="loglevel"]');
			if (modeField && logField && logField.parentNode) {
				logField.parentNode.insertBefore(modeField, logField.nextSibling);
			}
			// 隐藏空的 rules section 外壳
			var rulesSec = mapEl.querySelector('#cbi-manaray-rules');
			if (rulesSec) {
				var rulesWrap = rulesSec.closest('.cbi-section') || rulesSec;
				if (!rulesWrap.querySelector('.cbi-value:not([data-name="mode"])')) rulesWrap.style.display = 'none';
			}
			return E('div', {}, [statusBox, mapEl]);
		});
	}
});
