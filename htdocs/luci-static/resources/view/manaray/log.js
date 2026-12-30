'use strict';
'require view';
'require rpc';
'require ui';
'require poll';

var callStatus = rpc.declare({ object: 'luci.manaray', method: 'status', expect: {} });
var callLogs = rpc.declare({ object: 'luci.manaray', method: 'logs', params: ['lines'], expect: {} });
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

function renderDiag(st) {
	return E('table', { 'class': 'table' }, [
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left', 'width': '28%' }, _('服务启用 / 运行状态')),
			E('td', { 'class': 'td left' }, ((st.enabled === '1' || st.enabled === 1 || st.enabled === true) ? _('已启用') : _('已禁用')) + ' / ' + (st.running ? _('运行中') + ' (PID ' + (st.pid || '') + ')' : _('已停止')))
		]),
		E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left' }, _('Xray 版本')), E('td', { 'class': 'td left' }, st.xray_version || '-')]),
		E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left' }, _('接管方式')), E('td', { 'class': 'td left' }, (st.proxy_mode || 'tproxy') + ' · IPv6 ' + ((st.ipv6_proxy === '1' || st.ipv6_proxy === 1) ? _('启用') : _('关闭')))]),
		E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left' }, _('规则库目录')), E('td', { 'class': 'td left' }, st.asset_dir || '/usr/share/xray')]),
		E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left' }, _('端口（SOCKS5 / TPROXY）')), E('td', { 'class': 'td left' }, (st.socks_port || 10808) + ' / ' + (st.tproxy_port || 10809))]),
		E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left' }, _('透明代理状态')), E('td', { 'class': 'td left' },
			'table inet manaray_tproxy: ' + (st.tproxy_active ? 'OK' : 'OFF') + ' | IPv4 rule: ' + (st.route_v4_active ? 'OK' : 'OFF') + ' | IPv6 rule: ' + (st.route_v6_active ? 'OK' : 'OFF'))])
	]);
}

function preBox(id, text) {
	return E('pre', {
		'id': id,
		'class': 'command-output',
		'style': 'max-height:320px;overflow:auto;padding:10px;border-radius:4px;font-size:12px;white-space:pre-wrap;border:1px solid var(--border-color-medium,#d4d4d4);background:var(--background-color-low,#f7f7f7);color:inherit;'
	}, text || _('（无日志）'));
}

return view.extend({
	load: function() {
		return Promise.all([callStatus(), callLogs(150)]);
	},

	render: function(data) {
		ensureStyle();
		var st = data[0] || {};
		var logs = data[1] || {};
		var activeTab = 'service_log';

		function errText(l) {
			var parts = [];
			if (l && l.gen_error) parts.push(_('配置生成/校验错误：\n') + l.gen_error);
			if (l && l.test_log) parts.push(_('xray -test 输出：\n') + l.test_log);
			return parts.length ? parts.join('\n\n') : _('无');
		}

		var diagContainer = E('div', { 'id': 'manaray-diag' }, [renderDiag(st)]);
		var xrayPre = preBox('manaray-xray-log', logs.xray || _('未找到 Xray 日志。'));
		var svcPre = preBox('manaray-svc-log', logs.manaray || _('未找到 ManaRay 日志。'));
		var errPre = preBox('manaray-last-err', errText(logs));
		var tabBody = E('div', {}, [svcPre]);

		function showTab(name) {
			activeTab = name;
			tabBody.innerHTML = '';
			tabBody.appendChild(name === 'xray_log' ? xrayPre : (name === 'last_error' ? errPre : svcPre));
			['service_log', 'xray_log', 'last_error'].forEach(function(k) {
				var b = document.getElementById('tab-' + k);
				if (b) b.className = 'cbi-button ' + (k === name ? 'cbi-button-positive' : 'cbi-button-neutral');
			});
		}

		function refreshAll() {
			return Promise.all([callStatus(), callLogs(150)]).then(function(res) {
				var d = document.getElementById('manaray-diag');
				if (d) { d.innerHTML = ''; d.appendChild(renderDiag(res[0] || {})); }
				var l = res[1] || {};
				xrayPre.textContent = l.xray || _('未找到 Xray 日志。');
				svcPre.textContent = l.manaray || _('未找到 ManaRay 日志。');
				errPre.textContent = errText(l);
			});
		}

		poll.add(refreshAll, 5);

		return E('div', {}, [
			E('h2', {}, _('状态与日志')),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, _('诊断摘要')),
				diagContainer,
				E('div', { 'style': 'margin-top:10px;display:flex;gap:8px;flex-wrap:wrap;' }, [
					E('button', { 'class': 'cbi-button cbi-button-action', 'click': refreshAll }, _('刷新日志')),
					E('button', { 'class': 'cbi-button cbi-button-action', 'click': function() {
						var text = (activeTab === 'xray_log' ? xrayPre.textContent : (activeTab === 'last_error' ? errPre.textContent : svcPre.textContent)) || '';
						if (navigator.clipboard && navigator.clipboard.writeText) {
							navigator.clipboard.writeText(text).then(function() {
								ui.addNotification(null, E('p', {}, _('日志已复制')), 'info');
							}).catch(function() {
								ui.addNotification(null, E('p', {}, _('复制失败，请手动复制')), 'warning');
							});
						} else {
							var ta = document.createElement('textarea');
							ta.value = text;
							ta.style.position = 'fixed';
							ta.style.left = '-9999px';
							document.body.appendChild(ta);
							ta.select();
							try { document.execCommand('copy'); ui.addNotification(null, E('p', {}, _('日志已复制')), 'info'); }
							catch (e) { ui.addNotification(null, E('p', {}, _('复制失败，请手动复制')), 'warning'); }
							document.body.removeChild(ta);
						}
					} }, _('复制日志')),
					E('button', { 'class': 'cbi-button cbi-button-apply', 'click': function() {
						ui.showModal(_('测试代理'), [E('p', { 'class': 'spinning' }, _('正在测试 SOCKS5 连通性...'))]);
						callTestProxy().then(function(res) {
							ui.hideModal();
							if (res && res.ok) ui.addNotification(null, E('p', {}, _('代理测试通过（HTTP %s，%d ms）。').format(res.http_code, res.latency_ms)), 'info');
							else ui.addNotification(null, E('p', {}, _('代理测试失败（HTTP %s）。').format(res ? res.http_code : '000')), 'warning');
						}).catch(function(e) { ui.hideModal(); ui.addNotification(null, E('p', {}, _('测试错误：') + e.message), 'error'); });
					} }, _('测试连通性')),
					E('button', { 'class': 'cbi-button cbi-button-action', 'click': function() {
						ui.showModal(_('正在重启'), [E('p', { 'class': 'spinning' }, _('正在重启 ManaRay 服务...'))]);
						callServiceAction('restart').then(function() {
							return new Promise(function(resolve) { setTimeout(resolve, 1500); }).then(refreshAll);
						}).then(function() { ui.hideModal(); ui.addNotification(null, E('p', {}, _('ManaRay 已重启。')), 'info'); })
						.catch(function(e) { ui.hideModal(); ui.addNotification(null, E('p', {}, _('重启失败：') + e.message), 'error'); });
					} }, _('重启服务'))
				])
			]),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, _('日志输出')),
				E('div', { 'style': 'display:flex;gap:8px;flex-wrap:wrap;margin-bottom:10px;' }, [
					E('button', { 'id': 'tab-service_log', 'class': 'cbi-button cbi-button-positive', 'click': function() { showTab('service_log'); } }, _('ManaRay')),
					E('button', { 'id': 'tab-xray_log', 'class': 'cbi-button cbi-button-neutral', 'click': function() { showTab('xray_log'); } }, _('Xray')),
					E('button', { 'id': 'tab-last_error', 'class': 'cbi-button cbi-button-neutral', 'click': function() { showTab('last_error'); } }, _('配置校验'))
				]),
				tabBody
			])
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
