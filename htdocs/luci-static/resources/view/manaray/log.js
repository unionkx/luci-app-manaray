'use strict';
'require view';
'require rpc';
'require ui';

var callTailLog = rpc.declare({
	object: 'luci.manaray',
	method: 'tail_log',
	params: [ 'file', 'lines' ],
	expect: {}
});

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
		return callTailLog('manaray', '200');
	},

	render: function(res) {
		var initLog = (res && res.content) ? res.content : '';
		var currentLines = '200';

		var preEl = E('pre', {
			'class': 'cbi-section manaray-log-pre'
		}, initLog || _('暂无日志输出'));

		function loadLog() {
			return callTailLog('manaray', currentLines).then(function(r) {
				var text = (r && r.content) ? r.content : _('暂无日志输出');
				preEl.textContent = text;
			}).catch(function(err) {
				preEl.textContent = _('日志加载失败：') + String(err && err.message || err);
			});
		}

		var linesSelect = E('select', {
			'class': 'cbi-input-select',
			'style': 'width:auto',
			'change': function() {
				currentLines = String(this.value || '200');
				loadLog();
			}
		}, [
			E('option', { 'value': '10' }, '10 ' + _('行')),
			E('option', { 'value': '100' }, '100 ' + _('行')),
			E('option', { 'value': '200', 'selected': 'selected' }, '200 ' + _('行')),
			E('option', { 'value': '500' }, '500 ' + _('行'))
		]);

		var logSection = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('日志输出')),
			E('div', { 'style': 'display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin-bottom:10px' }, [
				E('button', {
					'class': 'btn cbi-button',
					'click': function() { loadLog(); }
				}, _('刷新日志')),
				E('button', {
					'class': 'btn cbi-button',
					'click': function() {
						copyToClipboard(preEl.textContent || '').then(function(ok) {
							ui.addNotification(null, E('p', {}, ok ? _('日志已复制') : _('复制失败，请手动复制')), ok ? 'info' : 'danger');
						});
					}
				}, _('复制日志')),
				linesSelect
			]),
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
			logSection
		]);
	}
});
