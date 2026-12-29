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

function summarizeResults(res) {
	if (!res || !Array.isArray(res.results)) {
		return (res && res.error) ? res.error : _('Unknown response.');
	}
	var parts = res.results.map(function(r) {
		if (r.ok) return r.id + ': OK (' + r.count + ' ' + _('nodes') + ')';
		return r.id + ': ' + _('FAILED') + ' - ' + (r.error || '');
	});
	return parts.join(' | ');
}

return view.extend({
	load: function() {
		return uci.load('manaray');
	},

	render: function() {
		var m = new form.Map('manaray', _('订阅'),
			_('支持从 Base64 或明文订阅导入 vmess://、vless://、trojan://、ss:// 节点。更新时保留手动节点。'));

		var actionBar = E('div', { 'class': 'cbi-section' }, [
			E('button', {
				'class': 'cbi-button cbi-button-apply',
				'click': function() {
					ui.showModal(_('Updating Subscriptions'), [ E('p', { 'class': 'spinning' }, _('Fetching and parsing all enabled subscriptions...')) ]);
					callUpdateSub('').then(function(res) {
						ui.hideModal();
						ui.addNotification(null, E('p', {}, summarizeResults(res)), 'info');
						window.location.reload();
					}).catch(function(e) {
						ui.hideModal();
						ui.addNotification(null, E('p', {}, _('Update failed: ') + e.message), 'error');
					});
				}
			}, _('Update All Subscriptions'))
		]);

		var s = m.section(form.GridSection, 'subscribe', _('订阅列表'));
		s.addremove = true;
		s.anonymous = true;
		s.nodescriptions = true;

		s.renderRowActions = function(section_id) {
			var td = form.GridSection.prototype.renderRowActions.apply(this, arguments);
			var btnUpdate = E('button', {
				'class': 'btn cbi-button cbi-button-apply',
				'style': 'margin-right:4px;',
				'click': ui.createHandlerFn(this, function() {
					ui.showModal(_('Updating Subscription'), [ E('p', { 'class': 'spinning' }, _('Fetching and parsing...')) ]);
					return callUpdateSub(section_id).then(function(res) {
						ui.hideModal();
						ui.addNotification(null, E('p', {}, summarizeResults(res)), 'info');
						window.location.reload();
					}).catch(function(e) {
						ui.hideModal();
						ui.addNotification(null, E('p', {}, _('Error: ') + e.message), 'error');
					});
				})
			}, _('Update'));

			var btnClear = E('button', {
				'class': 'btn cbi-button cbi-button-reset',
				'style': 'margin-right:4px;',
				'click': ui.createHandlerFn(this, function() {
					return callClearSubNodes(section_id).then(function(res) {
						ui.addNotification(null, E('p', {}, _('Removed %d imported nodes.').format(res ? (res.removed || 0) : 0)), 'info');
						window.location.reload();
					});
				})
			}, _('Clear Nodes'));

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
		o.modalonly = false;

		o = s.option(form.Value, 'url', _('订阅地址'));
		o.rmempty = false;
		o.modalonly = false;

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
