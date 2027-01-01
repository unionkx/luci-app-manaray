'use strict';
'require view';
'require form';
'require rpc';
'require ui';
'require uci';

var callSetCurrentNode = rpc.declare({
	object: 'luci.manaray',
	method: 'set_current_node',
	params: [ 'node_id' ],
	expect: {}
});

return view.extend({
	load: function() {
		return uci.load('manaray');
	},

	render: function() {
		var self = this;

		var m = new form.Map('manaray', _('节点管理'),
			_('维护手动添加的 Xray 出站节点（使用扁平 settings 格式，兼容 Xray v26.11.9及更新版本）。'));

		var s = m.section(form.GridSection, 'node', _('节点列表'));
		s.anonymous = true;
		s.addremove = true;
		s.sortable = true;
		s.nodescriptions = true;
		s.modaltitle = function(section_id) {
			return section_id ? _('编辑节点') : _('新增节点');
		};

		var o;

		o = s.option(form.Value, 'remark', _('备注'));
		o.placeholder = _('例如：香港节点');
		o.rmempty = false;
		o.validate = function(section_id, value) {
			if (value && String(value).length > 128)
				return _('备注过长（最多 128 字符）');
			return true;
		};

		o = s.option(form.ListValue, 'protocol', _('协议'));
		o.value('vmess', 'VMess');
		o.value('vless', 'VLESS');
		o.value('trojan', 'Trojan');
		o.value('shadowsocks', 'Shadowsocks');
		o.default = 'vless';
		o.rmempty = false;

		o = s.option(form.Value, 'address', _('服务器地址'));
		o.placeholder = 'example.com';
		o.rmempty = false;
		o.validate = function(section_id, value) {
			var v = String(value || '').trim();
			if (v.length > 253) return _('服务器地址过长');
			if (v && !/^[A-Za-z0-9._:\\[\\]-]+$/.test(v)) return _('服务器地址包含非法字符');
			return true;
		};

		o = s.option(form.Value, 'port', _('端口'));
		o.datatype = 'port';
		o.default = '443';
		o.rmempty = false;

		o = s.option(form.ListValue, 'network', _('传输'));
		o.value('tcp', 'TCP');
		o.value('ws', 'WS');
		o.value('grpc', 'gRPC');
		o.value('httpupgrade', 'HTTPUpgrade');
		o.default = 'tcp';
		o.rmempty = false;

		o = s.option(form.ListValue, 'security', _('安全'));
		o.modalonly = true;
		o.value('none', _('无'));
		o.value('tls', 'TLS');
		o.value('reality', 'REALITY');
		o.default = 'tls';
		o.rmempty = false;

		s.tab('protocol', _('协议参数'));
		s.tab('transport', _('传输与安全'));

		o = s.taboption('protocol', form.Value, 'uuid', _('UUID（VMess / VLESS）'));
		o.modalonly = true;
		o.depends('protocol', 'vmess');
		o.depends('protocol', 'vless');
		o.validate = function(section_id, value) {
			var proto = this.section.formvalue(section_id, 'protocol') || uci.get('manaray', section_id, 'protocol');
			if ((proto === 'vmess' || proto === 'vless') && (!value || !String(value).trim()))
				return _('VMess / VLESS 协议必须填写 UUID');
			return true;
		};

		o = s.taboption('protocol', form.Value, 'alter_id', _('AlterID（VMess）'));
		o.modalonly = true;
		o.datatype = 'uinteger';
		o.default = '0';
		o.depends('protocol', 'vmess');

		o = s.taboption('protocol', form.ListValue, 'security_method', _('VMess 加密方式'));
		o.modalonly = true;
		o.value('auto', 'auto');
		o.value('aes-128-gcm', 'aes-128-gcm');
		o.value('chacha20-poly1305', 'chacha20-poly1305');
		o.value('zero', 'zero');
		o.value('none', 'none');
		o.default = 'auto';
		o.depends('protocol', 'vmess');

		o = s.taboption('protocol', form.Value, 'encryption', _('VLESS Encryption'));
		o.modalonly = true;
		o.default = 'none';
		o.depends('protocol', 'vless');

		o = s.taboption('protocol', form.Value, 'flow', _('VLESS Flow（可选）'));
		o.modalonly = true;
		o.placeholder = 'xtls-rprx-vision';
		o.depends('protocol', 'vless');

		o = s.taboption('protocol', form.Value, 'password', _('密码（Trojan / Shadowsocks）'));
		o.modalonly = true;
		o.password = true;
		o.depends('protocol', 'trojan');
		o.depends('protocol', 'shadowsocks');
		o.validate = function(section_id, value) {
			var proto = this.section.formvalue(section_id, 'protocol') || uci.get('manaray', section_id, 'protocol');
			if ((proto === 'trojan' || proto === 'shadowsocks') && (!value || !String(value).trim()))
				return _('Trojan / Shadowsocks 协议必须填写密码');
			return true;
		};

		o = s.taboption('protocol', form.ListValue, 'ss_method', _('Shadowsocks 加密方式'));
		o.modalonly = true;
		o.value('aes-256-gcm', 'aes-256-gcm');
		o.value('aes-128-gcm', 'aes-128-gcm');
		o.value('chacha20-ietf-poly1305', 'chacha20-ietf-poly1305');
		o.value('2022-blake3-aes-128-gcm', '2022-blake3-aes-128-gcm');
		o.value('2022-blake3-aes-256-gcm', '2022-blake3-aes-256-gcm');
		o.value('xchacha20-ietf-poly1305', 'xchacha20-ietf-poly1305');
		o.default = 'aes-256-gcm';
		o.depends('protocol', 'shadowsocks');

		o = s.taboption('transport', form.Value, 'ws_path', _('Path（WS / HTTPUpgrade）'));
		o.modalonly = true;
		o.default = '/';
		o.depends('network', 'ws');
		o.depends('network', 'httpupgrade');

		o = s.taboption('transport', form.Value, 'ws_host', _('Host（WS / HTTPUpgrade）'));
		o.modalonly = true;
		o.depends('network', 'ws');
		o.depends('network', 'httpupgrade');

		o = s.taboption('transport', form.Value, 'grpc_service_name', _('gRPC Service Name'));
		o.modalonly = true;
		o.depends('network', 'grpc');

		o = s.taboption('transport', form.Value, 'tls_sni', _('SNI / Server Name'));
		o.modalonly = true;
		o.depends('security', 'tls');
		o.depends('security', 'reality');

		o = s.taboption('transport', form.ListValue, 'tls_fp', _('uTLS Fingerprint'));
		o.modalonly = true;
		o.value('', _('默认'));
		o.value('chrome', 'chrome');
		o.value('firefox', 'firefox');
		o.value('safari', 'safari');
		o.value('ios', 'ios');
		o.value('edge', 'edge');
		o.value('random', 'random');
		o.value('randomized', 'randomized');
		o.depends('security', 'tls');
		o.depends('security', 'reality');

		o = s.taboption('transport', form.Value, 'tls_alpn', _('ALPN（逗号分隔）'));
		o.modalonly = true;
		o.placeholder = 'h2,http/1.1';
		o.depends('security', 'tls');

		o = s.taboption('transport', form.Flag, 'tls_insecure', _('允许不安全 TLS（不推荐）'));
		o.modalonly = true;
		o.default = '0';
		o.depends('security', 'tls');

		o = s.taboption('transport', form.Value, 'reality_pbk', _('REALITY Public Key'));
		o.modalonly = true;
		o.depends('security', 'reality');
		o.validate = function(section_id, value) {
			var sec = this.section.formvalue(section_id, 'security') || uci.get('manaray', section_id, 'security');
			if (sec === 'reality' && (!value || !String(value).trim()))
				return _('REALITY 节点必须填写 Public Key');
			return true;
		};

		o = s.taboption('transport', form.Value, 'reality_sid', _('REALITY Short ID'));
		o.modalonly = true;
		o.depends('security', 'reality');

		o = s.taboption('transport', form.Value, 'reality_spx', _('REALITY SpiderX'));
		o.modalonly = true;
		o.default = '/';
		o.depends('security', 'reality');

		var origRenderRowActions = s.renderRowActions;
		s.renderRowActions = function(section_id) {
			var td = origRenderRowActions ? origRenderRowActions.apply(this, arguments) : E('td', { 'class': 'td cbi-section-actions' });
			if (!td)
				td = E('td', { 'class': 'td cbi-section-actions' });

			td.querySelectorAll('.cbi-button-edit').forEach(function(btn) {
				btn.textContent = _('编辑');
				btn.title = _('编辑');
			});
			td.querySelectorAll('.cbi-button-remove').forEach(function(btn) {
				btn.textContent = _('删除');
				btn.title = _('删除');
			});

			var cur = uci.get('manaray', 'global', 'current_node') || '';
			var btn = E('button', {
				'class': 'btn cbi-button cbi-button-apply',
				'disabled': (cur === section_id),
				'click': ui.createHandlerFn(this, function() {
					btn.disabled = true;
					return callSetCurrentNode(section_id).then(function(res) {
						if (res && res.ok) {
							ui.addNotification(null, E('p', {}, _('已切换当前节点')), 'info');
							return uci.load('manaray').then(function() {
								return self.render();
							}).then(function(newEl) {
								var root = document.querySelector('.manaray-nodes-wrap');
								if (root && root.parentNode)
									root.parentNode.replaceChild(newEl, root);
							});
						}
						ui.addNotification(null, E('p', {}, _('切换节点失败：') + ((res && res.message) || '')), 'danger');
					}).catch(function(err) {
						ui.addNotification(null, E('p', {}, _('切换节点失败：') + ((err && err.message) || String(err))), 'danger');
					}).finally(function() {
						btn.disabled = false;
					});
				})
			}, (cur === section_id) ? _('当前') : _('设为当前'));

			var container = td.querySelector('div') || td;
			container.insertBefore(btn, container.firstChild);
			return td;
		};

		return m.render().then(function(el) {
			var cssLink = document.querySelector('link[data-manaray-css="1"]');
		if (!cssLink) {
			cssLink = E('link', {
				'rel': 'stylesheet',
				'href': L.resource('manaray/common.css'),
				'data-manaray-css': '1'
			});
			document.head.appendChild(cssLink);
		}
			return E('div', { 'class': 'manaray-nodes-wrap manaray-view' }, [ el ]);
		});
	}
});




