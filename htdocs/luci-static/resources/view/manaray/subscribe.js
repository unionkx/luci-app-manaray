'use strict';
'require view';
'require form';
'require rpc';
'require uci';
'require ui';

var callUpdateSub = rpc.declare({
	object: 'luci.manaray',
	method: 'update_sub',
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
		var m = new form.Map('manaray', _('Subscriptions'),
			_('Import nodes from Base64 or plain subscription links (vmess://, vless://, trojan://, ss://). Manually added nodes are preserved when updating.'));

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

		var s = m.section(form.GridSection, 'subscribe', _('Subscription List'));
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
		o = s.option(form.Flag, 'enabled', _('Enabled'));
		o.default = '1';
		o.rmempty = false;
		o.modalonly = false;

		o = s.option(form.Value, 'name', _('Name'));
		o.rmempty = false;
		o.modalonly = false;

		o = s.option(form.Value, 'url', _('Subscription URL'));
		o.rmempty = false;
		o.modalonly = false;

		o = s.option(form.DummyValue, 'node_count', _('Nodes'));
		o.default = '0';
		o.modalonly = false;

		o = s.option(form.DummyValue, 'last_update', _('Last Updated'));
		o.default = '-';
		o.modalonly = false;

		return m.render().then(function(mapEl) {
			return E('div', {}, [ actionBar, mapEl ]);
		});
	}
});
