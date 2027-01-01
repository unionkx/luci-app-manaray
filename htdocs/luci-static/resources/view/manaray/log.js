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
			callTailLog('manaray', '200')
		]);
	},

	render: function(data) {
		var st = (data && data[0]) ? data[0] : {};
		var initLog = (data && data[1]) ? (data[1].content || '') : '';
		var currentKey = 'manaray';
		var currentLines = '200';

		var preEl = E('pre', {
			'class': 'cbi-section manaray-log-pre'
		}, initLog || _('暂无日志输出'));

		var tabButtons = {};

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
				preEl.textContent = text;
			}).catch(function(err) {
				preEl.textContent = _('日志加载失败：') + String(err && err.message || err);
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
				currentLines = String(this.value || '200');
				loadLog(currentKey);
			}
		}, [
			E('option', { 'value': '10' }, '10 ' + _('行')),
			E('option', { 'value': '100' }, '100 ' + _('行')),
			E('option', { 'value': '200', 'selected': 'selected' }, '200 ' + _('行')),
			E('option', { 'value': '500' }, '500 ' + _('行'))
		]);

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
				]),
				E('tr', { 'class': 'tr' }, [
					E('td', { 'class': 'td', 'style': 'width:22%' }, _('Flow Offloading')),
					E('td', { 'class': 'td' }, st.flow_offloading ? _('已开启（可能绕过透明代理，请在防火墙中关闭）') : _('关闭'))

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
						}).catch(function(err) {
							ui.addNotification(null, E('p', {}, _('测试失败：') + String(err && err.message || err)), 'danger');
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
						}).catch(function(err) {
							ui.addNotification(null, E('p', {}, _('重启失败：') + String(err && err.message || err)), 'danger');
						});
					}
				}, _('重启服务')),
				E('button', {
					'class': 'btn cbi-button cbi-button-negative',
					'click': function() {
						if (!window.confirm(_('确认执行紧急清理？将停止服务并清理运行态文件/透明代理规则。')))
							return;
						callServiceAction('cleanup').then(function(res) {
							ui.addNotification(null, E('p', {},
								(res && res.ok) ? (res.message || _('已清理')) : (_('清理失败：') + ((res && res.message) || ''))),
								(res && res.ok) ? 'info' : 'danger');
							return loadLog(currentKey);
						}).catch(function(err) {
							ui.addNotification(null, E('p', {}, _('清理失败：') + String(err && err.message || err)), 'danger');
						});
					}
				}, _('紧急清理')),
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

