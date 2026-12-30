'use strict';
'require view';
'require form';
'require rpc';
'require uci';
'require ui';

var callSetCurrent = rpc.declare({
	object: 'luci.manaray',
	method: 'set_current_node',
	params: ['node_id'],
	expect: {}
});

var callServiceAction = rpc.declare({
	object: 'luci.manaray',
	method: 'service_action',
	params: ['action'],
	expect: {}
});

return view.extend({
	load: function() {
		return uci.load('manaray');
	},

	render: function() {
		var currentId = uci.get('manaray', 'global', 'current_node') || '';
		var m = new form.Map('manaray', _('节点'),
			_('手动管理或通过订阅导入多个 Xray 出站节点。'));

		var s = m.section(form.GridSection, 'node', _('节点列表'));
		s.addremove = true;
		s.anonymous = true;
		s.sortable = true;
		s.nodescriptions = true;
		s.addbtntitle = _('新增节点');

		s.modaltitle = function(section_id) {
			var name = uci.get('manaray', section_id, 'name');
			return _('编辑节点') + (name ? ': ' + name : '');
		};

		s.renderRowActions = function(section_id) {
			var td = form.GridSection.prototype.renderRowActions.apply(this, arguments);
			var isCurrent = (section_id === currentId);
			var btn = E('button', {
				'class': 'btn cbi-button ' + (isCurrent ? 'cbi-button-neutral' : 'cbi-button-apply'),
				'disabled': isCurrent ? 'disabled' : null,
				'style': 'margin-right:4px;',
				'click': ui.createHandlerFn(this, function() {
					return callSetCurrent(section_id).then(function(res) {
						if (res && res.ok) {
							return callServiceAction('reload').catch(function() { return null; }).then(function() {
								ui.addNotification(null, E('p', {}, _('已切换当前节点并应用。')), 'info');
								window.location.reload();
							});
						}
						ui.addNotification(null, E('p', {}, _('切换节点失败。')), 'error');
					});
				})
			}, isCurrent ? _('使用中') : _('启用'));
			td.insertBefore(btn, td.firstChild);
			return td;
		};

		var o;
		o = s.option(form.Value, 'name', _('备注'));
		o.rmempty = false;
		o.modalonly = false;

		o = s.option(form.ListValue, 'protocol', _('协议'));
		o.value('vmess', 'VMess');
		o.value('vless', 'VLESS');
		o.value('trojan', 'Trojan');
		o.value('shadowsocks', 'Shadowsocks');
		o.default = 'vmess';
		o.modalonly = false;

		o = s.option(form.Value, 'address', _('服务器地址'));
		o.datatype = 'host';
		o.rmempty = false;
		o.modalonly = false;

		o = s.option(form.Value, 'port', _('端口'));
		o.datatype = 'port';
		o.default = '443';
		o.rmempty = false;
		o.modalonly = false;

		o = s.option(form.ListValue, 'network', _('传输方式'));
		o.value('tcp', 'TCP');
		o.value('ws', 'WebSocket (ws)');
		o.value('grpc', 'gRPC');
		o.value('httpupgrade', 'HTTPUpgrade');
		o.default = 'ws';
		o.modalonly = false;

		o = s.option(form.ListValue, 'security', _('安全层'));
		o.value('none', _('无'));
		o.value('tls', 'TLS');
		o.value('reality', 'REALITY');
		o.default = 'tls';
		o.modalonly = false;

		// Protocol-specific fields (modal only)
		o = s.option(form.Value, 'uuid', _('UUID（VMess/VLESS 必填）'));
		o.depends('protocol', 'vmess');
		o.depends('protocol', 'vless');
		o.rmempty = false;
		o.placeholder = 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx';
		o.modalonly = true;

		o = s.option(form.Value, 'alter_id', _('AlterID（VMess）'));
		o.depends('protocol', 'vmess');
		o.datatype = 'uinteger';
		o.default = '0';
		o.modalonly = true;

		o = s.option(form.ListValue, 'security_method', _('VMess 加密方式'));
		o.depends('protocol', 'vmess');
		o.value('auto', 'auto');
		o.value('aes-128-gcm', 'aes-128-gcm');
		o.value('chacha20-poly1305', 'chacha20-poly1305');
		o.value('zero', 'zero');
		o.value('none', 'none');
		o.default = 'auto';
		o.modalonly = true;

		o = s.option(form.Value, 'flow', _('VLESS Flow（xtls-rprx-vision 可选）'));
		o.depends('protocol', 'vless');
		o.placeholder = 'xtls-rprx-vision';
		o.modalonly = true;

		o = s.option(form.Value, 'encryption', _('VLESS Encryption'));
		o.depends('protocol', 'vless');
		o.default = 'none';
		o.placeholder = 'none';
		o.modalonly = true;

		o = s.option(form.Value, 'password', _('密码（必填）'));
		o.depends('protocol', 'trojan');
		o.depends('protocol', 'shadowsocks');
		o.password = true;
		o.rmempty = false;
		o.modalonly = true;

		o = s.option(form.ListValue, 'ss_method', _('Shadowsocks Cipher'));
		o.depends('protocol', 'shadowsocks');
		o.value('aes-256-gcm', 'aes-256-gcm');
		o.value('aes-128-gcm', 'aes-128-gcm');
		o.value('chacha20-ietf-poly1305', 'chacha20-ietf-poly1305');
		o.value('2022-blake3-aes-128-gcm', '2022-blake3-aes-128-gcm');
		o.value('2022-blake3-aes-256-gcm', '2022-blake3-aes-256-gcm');
		o.default = 'aes-256-gcm';
		o.modalonly = true;

		// Transport options
		o = s.option(form.Value, 'ws_path', _('Path (WS / HTTPUpgrade)'));
		o.depends('network', 'ws');
		o.depends('network', 'httpupgrade');
		o.default = '/';
		o.modalonly = true;

		o = s.option(form.Value, 'ws_host', _('Host Header (WS / HTTPUpgrade)'));
		o.depends('network', 'ws');
		o.depends('network', 'httpupgrade');
		o.modalonly = true;

		o = s.option(form.Value, 'grpc_service_name', _('gRPC Service Name'));
		o.depends('network', 'grpc');
		o.modalonly = true;

		// TLS / REALITY options
		o = s.option(form.Value, 'tls_sni', _('SNI / Server Name'));
		o.depends('security', 'tls');
		o.depends('security', 'reality');
		o.modalonly = true;

		o = s.option(form.Value, 'tls_fp', _('uTLS Fingerprint'));
		o.depends('security', 'tls');
		o.depends('security', 'reality');
		o.placeholder = 'chrome';
		o.modalonly = true;

		o = s.option(form.Value, 'tls_alpn', _('ALPN (comma-separated)'));
		o.depends('security', 'tls');
		o.placeholder = 'h2,http/1.1';
		o.modalonly = true;

		o = s.option(form.Flag, 'tls_insecure', _('Allow Insecure TLS'));
		o.depends('security', 'tls');
		o.default = '0';
		o.modalonly = true;

		o = s.option(form.Value, 'reality_pbk', _('REALITY Public Key'));
		o.depends('security', 'reality');
		o.modalonly = true;

		o = s.option(form.Value, 'reality_sid', _('REALITY Short ID'));
		o.depends('security', 'reality');
		o.modalonly = true;

		o = s.option(form.Value, 'reality_spx', _('REALITY SpiderX'));
		o.depends('security', 'reality');
		o.modalonly = true;

		return m.render();
	}
});
