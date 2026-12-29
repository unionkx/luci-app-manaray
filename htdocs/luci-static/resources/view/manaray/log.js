'use strict';
'require view';
'require rpc';
'require ui';
'require poll';

var callStatus = rpc.declare({
	object: 'luci.manaray',
	method: 'status',
	expect: {}
});

var callLogs = rpc.declare({
	object: 'luci.manaray',
	method: 'logs',
	params: ['lines'],
	expect: {}
});

var callTestProxy = rpc.declare({
	object: 'luci.manaray',
	method: 'test_proxy',
	expect: {}
});

function renderDiag(st) {
	return E('table', { 'class': 'table' }, [
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left', 'width': '28%' }, _('Service Enabled / Running')),
			E('td', { 'class': 'td left' }, ((st.enabled === '1' || st.enabled === 1 || st.enabled === true) ? 'Enabled' : 'Disabled') + ' / ' + (st.running ? 'Running (PID ' + (st.pid || '') + ')' : 'Stopped'))
		]),
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, _('Xray 版本')),
			E('td', { 'class': 'td left' }, st.xray_version || '-')
		]),
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, _('端口（SOCKS5 / TPROXY）')),
			E('td', { 'class': 'td left' }, (st.socks_port || 10808) + ' / ' + (st.tproxy_port || 10809))
		]),
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, _('透明代理状态')),
			E('td', { 'class': 'td left' },
				'table inet manaray_tproxy: ' + (st.tproxy_active ? 'OK' : 'OFF') +
				' | IPv4 rule: ' + (st.route_v4_active ? 'OK' : 'OFF') +
				' | IPv6 rule: ' + (st.route_v6_active ? 'OK' : 'OFF'))
		])
	]);
}

function preBox(id, text) {
	return E('pre', {
		'id': id,
		'style': 'max-height:320px;overflow:auto;background:#111;color:#d8dee9;padding:10px;border-radius:4px;font-size:12px;white-space:pre-wrap;'
	}, text || _('No logs yet.'));
}

return view.extend({
	load: function() {
		return Promise.all([
			callStatus(),
			callLogs(150)
		]);
	},

	render: function(data) {
		var st = data[0] || {};
		var logs = data[1] || {};

		var diagContainer = E('div', { 'id': 'manaray-diag' }, [ renderDiag(st) ]);
		var errPre = preBox('manaray-last-err', logs.last_error || _('None'));
		var xrayPre = preBox('manaray-xray-log', logs.xray_log || _('No xray log entries found.'));
		var svcPre = preBox('manaray-svc-log', logs.service_log || _('No manaray log entries found.'));

		function refreshAll() {
			return Promise.all([callStatus(), callLogs(150)]).then(function(res) {
				var d = document.getElementById('manaray-diag');
				if (d) {
					d.innerHTML = '';
					d.appendChild(renderDiag(res[0] || {}));
				}
				var l = res[1] || {};
				var eEl = document.getElementById('manaray-last-err');
				var xEl = document.getElementById('manaray-xray-log');
				var sEl = document.getElementById('manaray-svc-log');
				if (eEl) eEl.textContent = l.last_error || _('None');
				if (xEl) xEl.textContent = l.xray_log || _('No xray log entries found.');
				if (sEl) sEl.textContent = l.service_log || _('No manaray log entries found.');
			});
		}

		poll.add(refreshAll, 5);

		return E('div', {}, [
			E('h2', {}, _('状态与日志')),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, _('Runtime Diagnostics')),
				diagContainer,
				E('div', { 'style': 'margin-top:10px;display:flex;gap:8px;flex-wrap:wrap;' }, [
					E('button', {
						'class': 'cbi-button cbi-button-action',
						'click': refreshAll
					}, _('Refresh Now')),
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
					}, _('Test SOCKS5'))
				])
			]),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, _('Last Config Generation / Validation Output')),
				errPre
			]),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, _('Xray Log (logread -e xray)')),
				xrayPre
			]),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, _('ManaRay Service Log (logread -e manaray)')),
				svcPre
			])
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
