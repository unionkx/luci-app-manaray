'use strict';
'require view';
'require rpc';
'require ui';

var callStatus = rpc.declare({
	object: 'luci.manaray',
	method: 'status',
	expect: {}
});

var callTailLog = rpc.declare({
	object: 'luci.manaray',
	method: 'tail_log',
	params: [ 'file', 'lines' ],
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

var callDepCheck = rpc.declare({
	object: 'luci.manaray',
	method: 'dep_check',
	expect: {}
});

var callLogs = rpc.declare({
	object: 'luci.manaray',
	method: 'logs',
	params: [ 'lines' ],
	expect: {}
});

const LOG_TABS = [
	{ key: 'manaray', label: 'ManaRay' },
	{ key: 'xray', label: 'Xray' },
	{ key: 'config', label: '配置摘要（已脱敏）' },
	{ key: 'generr', label: '校验错误' },
	{ key: 'testlog', label: '测试记录' }
];

function copyToClipboard(text) {
	if (navigator.clipboard && navigator.clipboard.writeText) {
		return navigator.clipboard.writeText(text).then(function() {
			return true;
		}, function() {
			return false;
		});
	}
	return new Promise(function(resolve) {
		var ta = E('textarea', {
			'style': 'position:fixed;opacity:0'
		}, [ text ]);
		document.body.appendChild(ta);
		ta.select();
		var ok = false;
		try {
			ok = document.execCommand('copy');
		} catch (e) {
			ok = false;
		}
		document.body.removeChild(ta);
		resolve(ok);
	});
}

return view.extend({
	load: function() {
		return Promise.all([
			callStatus(),
			callTailLog('manaray', 200)
		]);
	},

	render: function(data) {
		var st = (data && data[0]) ? data[0] : {};
		var initLog = (data && data[1]) ? (data[1].content || '') : '';
		var currentKey = 'manaray';
		var currentLines = 200;

		var preEl = E('pre', {
			'class': 'cbi-section manaray-log-pre'
		}, initLog || _('暂无日志输出'));

		var tabButtons = {};

		function redactConfig(text) {
		if (text === '' || text === _('暂无日志输出'))
			return text;
		let obj;
		try {
			obj = JSON.parse(text);
		} catch (e) {
			return text;
		}
		// Strip sensitive fields from config
		if (obj && typeof obj === 'object' && obj.constructor === Object) {
			// Remove UUIDs, passwords, REALITY keys from proxy outbounds
			if (obj.outbounds && Array.isArray(obj.outbounds)) {
				obj.outbounds = obj.outbounds.map(function(o) {
					let result = { tag: o.tag, protocol: o.protocol };
					if (o.protocol === 'vmess' && o.settings) {
						result.settings = {
							address: o.settings.address,
							port: o.settings.port,
							id: '*****REDACDED*****',
							alterId: o.settings.alterId,
							security: o.settings.security
						};
					} else if (o.protocol === 'vless' && o.settings) {
						result.settings = {
							address: o.settings.address,
							port: o.settings.port,
							id: '*****REDACDED*****',
							encryption: o.settings.encryption
						};
					} else if (o.protocol === 'trojan' && o.settings) {
						result.settings = {
							address: o.settings.address,
							port: o.settings.port,
							password: '*****REDACDED*****'
						};
					} else if (o.protocol === 'shadowsocks' && o.settings) {
						result.settings = {
							address: o.settings.address,
							port: o.settings.port,
							method: o.settings.method,
							password: '*****REDACDED*****'
						};
					} else if (o.protocol === 'reality' && o.settings) {
						// Redact REALITY private fields, keep publicKey
						result.settings = {
							show: o.settings.show,
							publicKey: '*****REDACDED*****',
							fingerprint: o.settings.fingerprint,
							serverName: o.settings.serverName,
							shortId: '*****REDACDED*****',
							spiderX: '*****REDACDED*****'
						};
					} else if (o.protocol === 'freedom' || o.protocol === 'blackhole') {
						result.settings = o.settings;
					}
					return result;
				});
			}
		}
		return JSON.stringify(obj);
	}

function loadLog(key) {
			currentKey = key;
			LOG_TABS.forEach(function(t) {
				var b = tabButtons[t.key];
				if (!b)
					return;
				if (t.key === key)
					b.classList.add('cbi-button-apply');
				else
					b.classList.remove('cbi-button-apply');
			});
			return callTailLog(key, currentLines).then(function(res) {
				var text = (res && res.content) ? res.content : _('暂无日志输出');
				if (key === 'config') {
					text = redactConfig(text);
				}
				preEl.textContent = text;
			});
		}

		var tabBar = E('div', { 'style': 'display:flex;gap:6px;flex-wrap:wrap;margin-bottom:10px' },
			LOG_TABS.map(function(t) {
				var btn = E('button', {
					'class': 'btn cbi-button' + (t.key === currentKey ? ' cbi-button-apply' : ''),
					'click': function() { loadLog(t.key); }
				}, _(t.label));
				tabButtons[t.key] = btn;
				return btn;
			})
		);

		var linesSelect = E('select', {
			'class': 'cbi-input-select',
			'style': 'width:auto',
			'change': function() {
				currentLines = Number(this.value || 200);
				loadLog(currentKey);
			}
		}, [
			E('option', { 'value': '50' }, '50 ' + _('行')),
			E('option', { 'value': '100' }, '100 ' + _('行')),
			E('option', { 'value': '200', 'selected': 'selected' }, '200 ' + _('行')),
			E('option', { 'value': '500' }, '500 ' + _('行'))
		]);

		var depBtn = E('button', {
			'class': 'btn cbi-button',
			'click': function() {
				depBtn.disabled = true;
				return callDepCheck().then(function(res) {
					preEl.textContent = (res && res.output) ? res.output : _('无输出');
					ui.addNotification(null, E('p', {},
						(res && res.ok) ? _('依赖检查通过') : _('依赖检查发现问题，详见下方输出')),
						(res && res.ok) ? 'info' : 'danger');
				}).catch(function(err) {
					ui.addNotification(null, E('p', {}, _('依赖检查失败：') + (err && err.message ? err.message : String(err))), 'danger');
				}).finally(function() {
					depBtn.disabled = false;
				});
			}
		}, _('依赖检查'));

		var diagSection = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('诊断摘要')),
			E('table', { 'class': 'table' }, [
				E('tr', { 'class': 'tr' }, [
					E('td', { 'class': 'td', 'style': 'width:22%' }, _('服务状态')),
					E('td', { 'class': 'td' }, st.running ? _('运行中') + ' (PID ' + st.pid + ')' : _('未运行'))
				]),
				E('tr', { 'class': 'tr' }, [
					E('td', { 'class': 'td' }, _('Xray 版本')),
					E('td', { 'class': 'td' }, st.xray_version || _('未知'))
				]),
				E('tr', { 'class': 'tr' }, [
					E('td', { 'class': 'td' }, _('规则目录')),
					E('td', { 'class': 'td' }, st.asset_dir || '/usr/share/xray')
				]),
				E('tr', { 'class': 'tr' }, [
					E('td', { 'class': 'td' }, _('透明代理')),
					E('td', { 'class': 'td' }, (st.tproxy_mode || 'stopped').toUpperCase())
				])
			]),
			E('div', { 'style': 'display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin-top:10px' }, [
				E('button', {
					'class': 'btn cbi-button',
					'click': function() { loadLog(currentKey); }
				}, _('刷新日志')),
				E('button', {
					'class': 'btn cbi-button',
					'click': function() {
						copyToClipboard(preEl.textContent || '').then(function(ok) {
							ui.addNotification(null, E('p', {}, ok ? _('日志已复制') : _('复制失败，请手动复制')), ok ? 'info' : 'danger');
						});
					}
				}, _('复制日志')),
				E('button', {
					'class': 'btn cbi-button cbi-button-apply',
					'click': function() {
						callTestProxy().then(function(res) {
							ui.addNotification(null, E('p', {},
								(res && res.ok ? _('测试通过：') : _('测试失败：')) + ((res && res.message) || '')),
								(res && res.ok) ? 'info' : 'danger');
						});
					}
				}, _('测试连通性')),
				E('button', {
					'class': 'btn cbi-button cbi-button-action',
					'click': function() {
						callServiceAction('restart').then(function(res) {
							ui.addNotification(null, E('p', {},
								(res && res.ok) ? _('服务已重启') : _('重启失败：') + ((res && res.message) || '')),
								(res && res.ok) ? 'info' : 'danger');
							return loadLog(currentKey);
						});
					}
				}, _('重启服务')),
				depBtn,
				linesSelect
			])
		]);

		var logSection = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('日志输出')),
			tabBar,
			preEl
		]);

		var cssLink = document.querySelector('link[data-manaray-css="1"]');
		if (!cssLink) {
			cssLink = E('link', {
				'rel': 'stylesheet',
				'href': L.resource('manaray/common.css'),
				'data-manaray-css': '1'
			});
			document.head.appendChild(cssLink);
		}

		return E('div', { 'class': 'manaray-log-wrap manaray-view' }, [
			diagSection,
			logSection
		]);
	}
});
