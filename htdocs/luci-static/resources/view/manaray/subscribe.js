'use strict';
'require view';
'require form';
'require rpc';
'require ui';
'require uci';

var callUpdateSubscribe = rpc.declare({
	object: 'luci.manaray',
	method: 'update_subscribe',
	params: [ 'sub_id' ],
	expect: {}
});

var callClearSubNodes = rpc.declare({
	object: 'luci.manaray',
	method: 'clear_sub_nodes',
	params: [ 'sub_id' ],
	expect: {}
});

function isValidHttpUrl(url) {
	var v = String(url || '').trim();
	if (!/^https?:\/\/[^\s'"]+$/.test(v))
		return false;
	// 对齐后端 is_http_url：拒绝 localhost/内网地址
	var rest = v.replace(/^https?:\/\//, '');
	var authority = rest.split(/[/?#]/)[0];
	var host = authority.split(':')[0];
	if (host === 'localhost' || host === '::1' || host === '[::1]')
		return false;
	if (/^127\./.test(host) || /^10\./.test(host) ||
		/^192\.168\./.test(host) || /^169\.254\./.test(host) ||
		/^172\.(1[6-9]|2\d|3[01])\./.test(host))
		return false;
	return true;
}

return view.extend({
	load: function() {
		return uci.load('manaray');
	},

	reloadView: function() {
		var self = this;
		return uci.load('manaray').then(function() {
			return self.render();
		}).then(function(newEl) {
			var root = document.querySelector('.manaray-subs-wrap');
			if (root && root.parentNode)
				root.parentNode.replaceChild(newEl, root);
		});
	},

	render: function() {
		var self = this;

		var m = new form.Map('manaray', _('订阅管理'),
			_('支持 Base64 或明文分享链接列表（vmess://、vless://、trojan://、ss://），仅替换对应订阅导入的节点。'));

		var s = m.section(form.GridSection, 'subscribe', _('订阅列表'));
		s.anonymous = true;
		s.addremove = true;
		s.nodescriptions = true;
		s.modaltitle = function(section_id) {
			return section_id ? _('编辑订阅') : _('新增订阅');
		};

		var o;

		o = s.option(form.Flag, 'enabled', _('启用'));
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Value, 'name', _('名称'));
		o.placeholder = _('例如：主力订阅');
		o.rmempty = false;

		o = s.option(form.Value, 'url', _('订阅地址（HTTP/HTTPS）'));
		o.placeholder = 'https://example.com/sub';
		o.rmempty = false;
		o.modalonly = true;
		o.validate = function(section_id, value) {
			var v = String(value || '').trim();
			if (!isValidHttpUrl(v))
				return _('仅允许填写有效的 http:// 或 https:// 订阅地址');
			return true;
		};

		o = s.option(form.DummyValue, '_url_masked', _('订阅地址'));
		o.modalonly = false;
		o.cfgvalue = function(section_id) {
			var u = String(uci.get('manaray', section_id, 'url') || '');
			return u.replace(/([?&](?:token|key|auth|pass|passwd|password)=)[^&]*/ig, '$1***');
		};

		o = s.option(form.DummyValue, 'node_count', _('节点数'));
		o.modalonly = false;
		o.cfgvalue = function(section_id) {
			return String(uci.get('manaray', section_id, 'node_count') || '0');
		};

		o = s.option(form.DummyValue, 'last_update', _('最近更新'));
		o.modalonly = false;
		o.cfgvalue = function(section_id) {
			return String(uci.get('manaray', section_id, 'last_update') || '-');
		};

		var origRenderRowActions = s.renderRowActions;
		s.renderRowActions = function(section_id) {
			var td = origRenderRowActions.apply(this, arguments);
			var container = td.querySelector('div') || td;

			var updateBtn = E('button', {
				'class': 'btn cbi-button cbi-button-apply',
				'click': ui.createHandlerFn(this, function() {
					updateBtn.disabled = true;
					return callUpdateSubscribe(section_id).then(function(res) {
						if (res && res.ok) {
							ui.addNotification(null, E('p', {},
								_('订阅更新成功，导入节点数：') + (res.count || 0)), 'info');
						} else {
							ui.addNotification(null, E('p', {},
								_('订阅更新失败：') + ((res && res.message) || _('未知错误'))), 'danger');
						}
						return self.reloadView();
					}).finally(function() {
						updateBtn.disabled = false;
					});
				})
			}, _('更新'));

			var clearBtn = E('button', {
				'class': 'btn cbi-button',
				'click': ui.createHandlerFn(this, function() {
					clearBtn.disabled = true;
					return callClearSubNodes(section_id).then(function(res) {
						if (res && res.ok) {
							ui.addNotification(null, E('p', {},
								_('已清空订阅节点数：') + (res.removed || 0)), 'info');
						} else {
							ui.addNotification(null, E('p', {},
								_('清空失败：') + ((res && res.message) || _('未知错误'))), 'danger');
						}
						return self.reloadView();
					}).finally(function() {
						clearBtn.disabled = false;
					});
				})
			}, _('清空节点'));

			container.insertBefore(clearBtn, container.firstChild);
			container.insertBefore(updateBtn, container.firstChild);
			return td;
		};

		var updateAllBtn = E('button', {
			'class': 'btn cbi-button cbi-button-action',
			'click': ui.createHandlerFn(this, function() {
				updateAllBtn.disabled = true;
				return callUpdateSubscribe('').then(function(res) {
					if (res && res.ok) {
						ui.addNotification(null, E('p', {},
							_('全部启用订阅更新完成：') + (res.message || 'OK')), 'info');
					} else {
						ui.addNotification(null, E('p', {},
							_('部分或全部订阅更新失败：') + ((res && res.message) || '')), 'danger');
					}
					return self.reloadView();
				}).finally(function() {
					updateAllBtn.disabled = false;
				});
			})
		}, _('更新全部订阅'));

		return m.render().then(function(mapEl) {
			var cssLink = document.querySelector('link[data-manaray-css="1"]');
			if (!cssLink && document.head) {
				cssLink = E('link', {
					'rel': 'stylesheet',
					'href': L.resource('manaray/common.css'),
					'data-manaray-css': '1'
				});
				document.head.appendChild(cssLink);
			}
			return E('div', { 'class': 'manaray-subs-wrap manaray-view' }, [
				mapEl,
				E('div', { 'class': 'cbi-page-actions', 'style': 'justify-content:flex-start;border-top:0;padding-top:0' }, [ updateAllBtn ])
			]);
		});
	}
});
