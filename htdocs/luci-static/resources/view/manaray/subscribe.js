'use strict';
'require view';
'require form';
'require rpc';
'require uci';
'require ui';

var callUpdateSub = rpc.declare({
	object: 'luci.manaray',
	method: 'update_subscribe',
	params: ['sub_id'],
	expect: {}
});

var callClearSubNodes = rpc.declare({
	object: 'luci.manaray',
	method: 'clear_sub_nodes',
	params: ['sub_id'],
	expect: {}
});

var callServiceAction = rpc.declare({
	object: 'luci.manaray',
	method: 'service_action',
	params: ['action'],
	expect: {}
});

function ensureStyle() {
	if (document.getElementById('manaray-common-style'))
		return;
	var link = document.createElement('link');
	link.id = 'manaray-common-style';
	link.rel = 'stylesheet';
	link.href = L.resource('manaray/common.css');
	document.head.appendChild(link);
}

function reloadServiceBestEffort() {
	return callServiceAction('reload').catch(function() { return null; });
}

function summarizeResults(res) {
	if (!res || !Array.isArray(res.results)) {
		return (res && res.error) ? res.error : _('未知响应。');
	}
	var parts = res.results.map(function(r) {
		if (r.ok) return r.id + ': OK (' + r.count + ' 个节点)';
		return r.id + ': 失败 - ' + (r.error || '');
	});
	return parts.join(' | ');
}

return view.extend({
	load: function() {
		return uci.load('manaray');
	},

	render: function() {
		ensureStyle();
		var m = new form.Map('manaray', _('订阅'),
			_('支持从 Base64 或明文订阅导入 vmess://、vless://、trojan://、ss:// 节点链接（HTTP/HTTPS）。更新订阅时仅替换该订阅导入的节点，手动节点保留。'));

		var actionBar = E('div', { 'class': 'cbi-section' }, [
			E('button', {
				'class': 'cbi-button cbi-button-apply',
				'click': function() {
					ui.showModal(_('正在更新订阅'), [ E('p', { 'class': 'spinning' }, _('正在获取并解析所有已启用订阅...')) ]);
					callUpdateSub('').then(function(res) {
						ui.hideModal();
						ui.addNotification(null, E('p', {}, summarizeResults(res)), 'info');
						reloadServiceBestEffort().then(function() { window.location.reload(); });
					}).catch(function(e) {
						ui.hideModal();
						ui.addNotification(null, E('p', {}, _('更新失败：') + e.message), 'error');
					});
				}
			}, _('更新全部订阅'))
		]);

		var s = m.section(form.GridSection, 'subscribe', _('订阅列表'));
		s.addremove = true;
		s.anonymous = true;
		s.nodescriptions = true;

		s.renderRowActions = function(section_id) {
			var td = form.GridSection.prototype.renderRowActions.apply(this, arguments);
			while (td.firstChild) td.removeChild(td.firstChild);
			var btnUpdate = E('button', {
				'class': 'btn cbi-button cbi-button-apply',
				'style': 'margin-right:4px;',
				'click': ui.createHandlerFn(this, function() {
					ui.showModal(_('正在更新订阅'), [ E('p', { 'class': 'spinning' }, _('正在获取并解析...')) ]);
					return callUpdateSub(section_id).then(function(res) {
						ui.hideModal();
						ui.addNotification(null, E('p', {}, summarizeResults(res)), 'info');
						reloadServiceBestEffort().then(function() { window.location.reload(); });
					}).catch(function(e) {
						ui.hideModal();
						ui.addNotification(null, E('p', {}, _('错误：') + e.message), 'error');
					});
				})
			}, _('更新'));

			var btnClear = E('button', {
				'class': 'btn cbi-button cbi-button-reset',
				'style': 'margin-right:4px;',
				'click': ui.createHandlerFn(this, function() {
					return callClearSubNodes(section_id).then(function(res) {
						ui.addNotification(null, E('p', {}, _('已移除 %d 个导入节点。').format(res ? (res.removed || 0) : 0)), 'info');
						reloadServiceBestEffort().then(function() { window.location.reload(); });
					});
				})
			}, _('清空节点'));

			var btnEdit = E('button', {
				'class': 'btn cbi-button cbi-button-edit',
				'style': 'margin-right:4px;',
				'click': ui.createHandlerFn(this, 'renderMoreOptionsModal', section_id)
			}, _('编辑'));

			var btnDelete = E('button', {
				'class': 'btn cbi-button cbi-button-negative',
				'style': 'margin-right:4px;',
				'click': ui.createHandlerFn(this, 'removeSection', section_id)
			}, _('删除'));

			td.insertBefore(btnDelete, td.firstChild);
			td.insertBefore(btnEdit, td.firstChild);
			td.insertBefore(btnClear, td.firstChild);
			td.insertBefore(btnUpdate, td.firstChild);
			return td;
		};

		var o;
		o = s.option(form.Flag, 'enabled', _('已启用'));
		o.default = '1';
		o.rmempty = false;
		o.modalonly = false;

		o = s.option(form.Value, 'name', _('名称'));
		o.rmempty = false;
		o.placeholder = _('例如：机场A');
		o.modalonly = false;

		o = s.option(form.Value, 'url', _('订阅地址（Base64 / 明文）'));
		o.rmempty = false;
		o.placeholder = 'https://example.com/sub?token=...';
		o.modalonly = false;
		o.validate = function(section_id, value) {
			if (!value || !value.match(/^https?:\/\//i))
				return _('订阅地址必须以 http:// 或 https:// 开头。');
			return true;
		};

		o = s.option(form.DummyValue, 'node_count', _('节点数'));
		o.default = '0';
		o.modalonly = false;

		o = s.option(form.DummyValue, 'last_update', _('最近更新'));
		o.default = '-';
		o.modalonly = false;

		return m.render().then(function(mapEl) {
			return E('div', {}, [ actionBar, mapEl ]);
		});
	}
});
