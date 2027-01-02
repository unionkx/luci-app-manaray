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
			_('维护 Xray 出站节点（面向 Xray v26.12.31：VLESS/VMess/Trojan/Shadowsocks 使用 flat settings；支持 XHTTP/XDRIVE/ECH 等传输与安全特性）。'));

		var s = m.section(form.GridSection, 'node', _('节点列表'));
		s.anonymous = true;
		s.addremove = true;
		s.sortable = true;
		s.nodescriptions = true;
		s.modaltitle = function(section_id) {
			return section_id ? _('编辑节点') : _('新增节点');
		};

		var o;

		o = s.option(form.DummyValue, '_current', _('状态'));
		o.modalonly = true;
		o.cfgvalue = function(section_id) {
			var cur = uci.get('manaray', 'global', 'current_node') || '';
			if (cur === section_id)
				return E('span', { 'class': 'label success' }, _('当前'));
			return E('span', { 'class': 'label' }, '-');
		};

		s.tab('basic', _('基本信息'));
		s.tab('protocol', _('协议参数'));
		s.tab('transport', _('传输层'));
		s.tab('security', _('TLS/REALITY 安全层'));
		s.tab('advanced', _('高级(VLESS/Mux)'));

		o = s.taboption('basic', form.Value, 'remark', _('备注'));
		o.placeholder = _('例如：香港节点');
		o.rmempty = false;

		o = s.taboption('basic', form.ListValue, 'protocol', _('协议'));
		o.value('vmess', 'VMess');
		o.value('vless', 'VLESS');
		o.value('trojan', 'Trojan');
		o.value('shadowsocks', 'Shadowsocks');
		o.default = 'vless';
		o.rmempty = false;

		o = s.taboption('basic', form.Value, 'address', _('服务器地址'));
		o.placeholder = 'example.com';
		o.rmempty = false;

		o = s.taboption('basic', form.Value, 'port', _('端口'));
		o.datatype = 'port';
		o.default = '443';
		o.rmempty = false;

		o = s.taboption('basic', form.ListValue, 'network', _('传输'));
		o.value('tcp', 'TCP (raw)');
		o.value('ws', 'WebSocket');
		o.value('grpc', 'gRPC');
		o.value('httpupgrade', 'HTTPUpgrade');
		o.value('xhttp', 'XHTTP (SplitHTTP)');
		o.value('xdrive', 'XDRIVE (VLESS only)');
		o.default = 'tcp';
		o.rmempty = false;

		o = s.taboption('basic', form.ListValue, 'security', _('安全'));
		o.modalonly = true;
		o.value('none', _('无'));
		o.value('tls', 'TLS');
		o.value('reality', 'REALITY');
		o.default = 'tls';
		o.rmempty = false;

		// ---- Protocol params ----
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

		o = s.taboption('protocol', form.ListValue, 'security_method', _('VMess 加密方式'));
		o.modalonly = true;
		o.value('auto', 'auto');
		o.value('aes-128-gcm', 'aes-128-gcm');
		o.value('chacha20-poly1305', 'chacha20-poly1305');
		o.value('zero', 'zero');
		o.value('none', 'none');
		o.default = 'auto';
		o.depends('protocol', 'vmess');

		o = s.taboption('protocol', form.Value, 'vmess_experiments', _('VMess Experiments（可选）'));
		o.modalonly = true;
		o.depends('protocol', 'vmess');

		o = s.taboption('protocol', form.Value, 'encryption', _('VLESS Encryption / decryption 对端参数'));
		o.modalonly = true;
		o.default = 'none';
		o.depends('protocol', 'vless');
		o.description = _('出站填写 encryption，如 "none" 或 mlkem768x25519plus...；VLESS 无 TLS/REALITY 公网出站时必须启用非 none。');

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

		// ---- Transport ----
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

		// XHTTP
		o = s.taboption('transport', form.ListValue, 'xhttp_mode', _('XHTTP Mode'));
		o.modalonly = true;
		o.value('', 'auto (默认)');
		o.value('auto', 'auto');
		o.value('packet-up', 'packet-up');
		o.value('stream-up', 'stream-up');
		o.value('stream-one', 'stream-one');
		o.depends('network', 'xhttp');

		o = s.taboption('transport', form.Value, 'xhttp_host', _('XHTTP Host'));
		o.modalonly = true;
		o.depends('network', 'xhttp');

		o = s.taboption('transport', form.Value, 'xhttp_path', _('XHTTP Path'));
		o.modalonly = true;
		o.placeholder = '/';
		o.depends('network', 'xhttp');

		o = s.taboption('transport', form.Value, 'xhttp_uplink_http_method', _('XHTTP Uplink HTTP Method'));
		o.modalonly = true;
		o.placeholder = 'POST';
		o.depends('network', 'xhttp');

		o = s.taboption('transport', form.Flag, 'xhttp_no_grpc_header', _('XHTTP noGRPCHeader'));
		o.modalonly = true;
		o.default = '0';
		o.depends('network', 'xhttp');

		o = s.taboption('transport', form.Flag, 'xhttp_no_sse_header', _('XHTTP noSSEHeader'));
		o.modalonly = true;
		o.default = '0';
		o.depends('network', 'xhttp');

		o = s.taboption('transport', form.Value, 'xhttp_x_padding_bytes', _('XHTTP xPaddingBytes（范围如 100-200）'));
		o.modalonly = true;
		o.depends('network', 'xhttp');

		o = s.taboption('transport', form.Value, 'xhttp_sc_max_each_post_bytes', _('XHTTP scMaxEachPostBytes'));
		o.modalonly = true;
		o.depends('network', 'xhttp');

		o = s.taboption('transport', form.Value, 'xhttp_sc_min_posts_interval_ms', _('XHTTP scMinPostsIntervalMs'));
		o.modalonly = true;
		o.depends('network', 'xhttp');

		o = s.taboption('transport', form.Value, 'xhttp_sc_max_buffered_posts', _('XHTTP scMaxBufferedPosts'));
		o.modalonly = true;
		o.datatype = 'uinteger';
		o.depends('network', 'xhttp');

		o = s.taboption('transport', form.Value, 'xhttp_sc_stream_up_server_secs', _('XHTTP scStreamUpServerSecs'));
		o.modalonly = true;
		o.depends('network', 'xhttp');

		o = s.taboption('transport', form.TextValue, 'xhttp_headers_json', _('XHTTP headers（JSON 对象，可选）'));
		o.modalonly = true;
		o.rows = 3;
		o.depends('network', 'xhttp');

		o = s.taboption('transport', form.TextValue, 'xhttp_xmux_json', _('XHTTP xmux（JSON 对象，可选）'));
		o.modalonly = true;
		o.rows = 3;
		o.depends('network', 'xhttp');

		o = s.taboption('transport', form.TextValue, 'xhttp_download_settings_json', _('XHTTP downloadSettings（JSON 对象，可选）'));
		o.modalonly = true;
		o.rows = 4;
		o.depends('network', 'xhttp');

		o = s.taboption('transport', form.TextValue, 'xhttp_extra_json', _('XHTTP extra（JSON 对象，可选，覆盖/补充高级字段）'));
		o.modalonly = true;
		o.rows = 4;
		o.depends('network', 'xhttp');

		// XDRIVE
		o = s.taboption('transport', form.ListValue, 'xdrive_service', _('XDRIVE Service'));
		o.modalonly = true;
		o.value('google-drive', 'google-drive');
		o.value('local', 'local');
		o.value('template', 'template');
		o.value('s3', 's3');
		o.value('db', 'db');
		o.depends('network', 'xdrive');

		o = s.taboption('transport', form.Value, 'xdrive_endpoint', _('XDRIVE Endpoint'));
		o.modalonly = true;
		o.depends('network', 'xdrive');

		o = s.taboption('transport', form.Value, 'xdrive_remote_folder', _('XDRIVE Remote Folder（兼容字段）'));
		o.modalonly = true;
		o.depends('network', 'xdrive');

		o = s.taboption('transport', form.DynamicList, 'xdrive_secrets', _('XDRIVE Secrets（逐项填写）'));
		o.modalonly = true;
		o.depends('network', 'xdrive');

		o = s.taboption('transport', form.Value, 'xdrive_segment_bytes', _('XDRIVE segmentBytes'));
		o.modalonly = true;
		o.datatype = 'uinteger';
		o.depends('network', 'xdrive');
		o = s.taboption('transport', form.Value, 'xdrive_flush_interval_ms', _('XDRIVE flushIntervalMs'));
		o.modalonly = true; o.datatype = 'uinteger'; o.depends('network', 'xdrive');
		o = s.taboption('transport', form.Value, 'xdrive_poll_interval_ms', _('XDRIVE pollIntervalMs'));
		o.modalonly = true; o.datatype = 'uinteger'; o.depends('network', 'xdrive');
		o = s.taboption('transport', form.Value, 'xdrive_max_poll_interval_ms', _('XDRIVE maxPollIntervalMs'));
		o.modalonly = true; o.datatype = 'uinteger'; o.depends('network', 'xdrive');
		o = s.taboption('transport', form.Value, 'xdrive_session_ttl_seconds', _('XDRIVE sessionTtlSeconds'));
		o.modalonly = true; o.datatype = 'uinteger'; o.depends('network', 'xdrive');
		o = s.taboption('transport', form.Value, 'xdrive_concurrency', _('XDRIVE concurrency'));
		o.modalonly = true; o.datatype = 'uinteger'; o.depends('network', 'xdrive');
		o = s.taboption('transport', form.Value, 'xdrive_eager_window_ms', _('XDRIVE eagerWindowMs'));
		o.modalonly = true; o.datatype = 'uinteger'; o.depends('network', 'xdrive');
		o = s.taboption('transport', form.Value, 'xdrive_hole_timeout_ms', _('XDRIVE holeTimeoutMs'));
		o.modalonly = true; o.datatype = 'uinteger'; o.depends('network', 'xdrive');

		o = s.taboption('transport', form.TextValue, 'xdrive_template_json', _('XDRIVE template（JSON 对象）'));
		o.modalonly = true; o.rows = 3; o.depends('network', 'xdrive');
		o = s.taboption('transport', form.TextValue, 'xdrive_s3_json', _('XDRIVE s3（JSON 对象）'));
		o.modalonly = true; o.rows = 3; o.depends('network', 'xdrive');
		o = s.taboption('transport', form.TextValue, 'xdrive_db_json', _('XDRIVE db（JSON 对象）'));
		o.modalonly = true; o.rows = 3; o.depends('network', 'xdrive');
		o = s.taboption('transport', form.TextValue, 'xdrive_xmux_json', _('XDRIVE xmux（JSON 对象，可选）'));
		o.modalonly = true; o.rows = 3; o.depends('network', 'xdrive');

		// ---- Security ----
		o = s.taboption('security', form.Value, 'tls_sni', _('SNI / Server Name'));
		o.modalonly = true;
		o.depends('security', 'tls');
		o.depends('security', 'reality');

		o = s.taboption('security', form.ListValue, 'tls_fp', _('uTLS Fingerprint'));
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

		o = s.taboption('security', form.Value, 'tls_alpn', _('ALPN（逗号分隔）'));
		o.modalonly = true;
		o.placeholder = 'h2,http/1.1';
		o.depends('security', 'tls');

		o = s.taboption('security', form.Value, 'tls_ech_config_list', _('TLS ECH Config List（echConfigList）'));
		o.modalonly = true;
		o.depends('security', 'tls');
		o.description = _('Xray v26.12.31 TLS ECH 客户端配置（通常为 DNS HTTPS 记录获取的 ECHConfigList，按 Xray 格式填写）。');

		o = s.taboption('security', form.TextValue, 'tls_ech_sockopt_json', _('TLS ECH Sockopt（JSON 对象，可选）'));
		o.modalonly = true;
		o.rows = 3;
		o.depends('security', 'tls');

		o = s.taboption('security', form.Value, 'tls_pinned_peer_sha256', _('TLS pinnedPeerCertSha256（可选）'));
		o.modalonly = true;
		o.depends('security', 'tls');
		o = s.taboption('security', form.Value, 'tls_verify_peer_name', _('TLS verifyPeerCertByName（可选）'));
		o.modalonly = true;
		o.depends('security', 'tls');
		o = s.taboption('security', form.Value, 'tls_min_version', _('TLS minVersion（可选）'));
		o.modalonly = true;
		o.depends('security', 'tls');
		o = s.taboption('security', form.Value, 'tls_max_version', _('TLS maxVersion（可选）'));
		o.modalonly = true;
		o.depends('security', 'tls');
		o = s.taboption('security', form.Value, 'tls_cipher_suites', _('TLS cipherSuites（可选）'));
		o.modalonly = true;
		o.depends('security', 'tls');
		o = s.taboption('security', form.Value, 'tls_curve_preferences', _('TLS curvePreferences（逗号分隔，可选）'));
		o.modalonly = true;
		o.depends('security', 'tls');
		o = s.taboption('security', form.Flag, 'tls_enable_session_resumption', _('TLS enableSessionResumption'));
		o.modalonly = true; o.default = '0'; o.depends('security', 'tls');
		o = s.taboption('security', form.Flag, 'tls_disable_system_root', _('TLS disableSystemRoot'));
		o.modalonly = true; o.default = '0'; o.depends('security', 'tls');
		o = s.taboption('security', form.Flag, 'tls_use_system_ca', _('TLS useSystemCA'));
		o.modalonly = true; o.default = '0'; o.depends('security', 'tls');
		o = s.taboption('security', form.Value, 'tls_master_key_log', _('TLS masterKeyLog（可选）'));
		o.modalonly = true;
		o.depends('security', 'tls');

		o = s.taboption('security', form.Value, 'reality_pbk', _('REALITY Public Key'));
		o.modalonly = true;
		o.depends('security', 'reality');
		o.validate = function(section_id, value) {
			var sec = this.section.formvalue(section_id, 'security') || uci.get('manaray', section_id, 'security');
			if (sec === 'reality' && (!value || !String(value).trim()))
				return _('REALITY 节点必须填写 Public Key');
			return true;
		};

		o = s.taboption('security', form.Value, 'reality_sid', _('REALITY Short ID'));
		o.modalonly = true;
		o.depends('security', 'reality');

		o = s.taboption('security', form.Value, 'reality_spx', _('REALITY SpiderX'));
		o.modalonly = true;
		o.default = '/';
		o.depends('security', 'reality');

		o = s.taboption('security', form.Value, 'reality_mldsa65_verify', _('REALITY mldsa65Verify（可选）'));
		o.modalonly = true;
		o.depends('security', 'reality');

		// ---- Advanced VLESS/Mux ----
		o = s.taboption('advanced', form.Value, 'vless_level', _('Level（VLESS/VMess/Trojan/SS，可选）'));
		o.modalonly = true;
		o.datatype = 'uinteger';

		o = s.taboption('advanced', form.Value, 'vless_email', _('Email（可选）'));
		o.modalonly = true;

		o = s.taboption('advanced', form.Flag, 'mux_enabled', _('启用 Multiplex（VLESS/VMess）'));
		o.modalonly = true;
		o.default = '0';
		o.depends('protocol', 'vless');
		o.depends('protocol', 'vmess');

		o = s.taboption('advanced', form.Value, 'mux_max_inner_conns', _('mux.maxInnerConns'));
		o.modalonly = true; o.datatype = 'integer'; o.depends('mux_enabled', '1');
		o = s.taboption('advanced', form.Value, 'mux_xudp_max_inner_conns', _('mux.xudpMaxInnerConns'));
		o.modalonly = true; o.datatype = 'integer'; o.depends('mux_enabled', '1');
		o = s.taboption('advanced', form.Value, 'mux_xudp_proxy_udp443', _('mux.xudpProxyUDP443'));
		o.modalonly = true; o.placeholder = 'reject'; o.depends('mux_enabled', '1');
		o = s.taboption('advanced', form.Value, 'mux_max_reuse_times', _('mux.maxReuseTimes'));
		o.modalonly = true; o.datatype = 'integer'; o.depends('mux_enabled', '1');
		o = s.taboption('advanced', form.Value, 'mux_xudp_max_reuse_times', _('mux.xudpMaxReuseTimes'));
		o.modalonly = true; o.datatype = 'integer'; o.depends('mux_enabled', '1');

		o = s.taboption('advanced', form.Value, 'vless_reverse_tag', _('VLESS Reverse Tag（可选）'));
		o.modalonly = true;
		o.depends('protocol', 'vless');

		o = s.taboption('advanced', form.Flag, 'vless_reverse_sniffing_enabled', _('VLESS Reverse Sniffing Enabled'));
		o.modalonly = true; o.default = '0'; o.depends('protocol', 'vless');
		o = s.taboption('advanced', form.DynamicList, 'vless_reverse_sniffing_dest_override', _('Reverse Sniffing destOverride'));
		o.modalonly = true; o.depends('vless_reverse_sniffing_enabled', '1');
		o = s.taboption('advanced', form.DynamicList, 'vless_reverse_sniffing_domains_excluded', _('Reverse Sniffing domainsExcluded'));
		o.modalonly = true; o.depends('vless_reverse_sniffing_enabled', '1');
		o = s.taboption('advanced', form.Flag, 'vless_reverse_sniffing_metadata_only', _('Reverse Sniffing metadataOnly'));
		o.modalonly = true; o.default = '0'; o.depends('vless_reverse_sniffing_enabled', '1');
		o = s.taboption('advanced', form.Flag, 'vless_reverse_sniffing_route_only', _('Reverse Sniffing routeOnly'));
		o.modalonly = true; o.default = '0'; o.depends('vless_reverse_sniffing_enabled', '1');

		o = s.taboption('advanced', form.Value, 'vless_testpre', _('VLESS testpre（可选，实验）'));
		o.modalonly = true; o.datatype = 'uinteger'; o.depends('protocol', 'vless');
		o = s.taboption('advanced', form.Value, 'vless_testseed', _('VLESS testseed（可选，逗号/空格分隔或JSON数组）'));
		o.modalonly = true; o.depends('protocol', 'vless');

		o = s.taboption('advanced', form.TextValue, 'sockopt_json', _('streamSettings.sockopt（JSON 对象，可选，高级）'));
		o.modalonly = true;
		o.rows = 3;
		o.description = _('可配置 dialerProxy/interface 等；mark 由系统 outbound_mark 强制覆盖。');

		o = s.taboption('advanced', form.TextValue, 'finalmask_json', _('streamSettings.finalmask（JSON 对象，可选，Xray 26.12+）'));
		o.modalonly = true;
		o.rows = 4;
		o.description = _('按 Xray 26.12.31 finalmask 配置结构填写（tcp/udp/quicParams 等）。');

		var origRenderRowActions = s.renderRowActions;
		s.renderRowActions = function(section_id) {
			var td = origRenderRowActions ? origRenderRowActions.apply(this, arguments) : E('td', { 'class': 'td cbi-section-actions' });
			if (!td)
				td = E('td', { 'class': 'td cbi-section-actions' });
			var cur = uci.get('manaray', 'global', 'current_node') || '';
			var btn = E('button', {
				'class': 'btn cbi-button cbi-button-apply',
				'disabled': (cur === section_id),
				'click': ui.createHandlerFn(this, function() {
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
					});
				})
			}, (cur === section_id) ? _('已选中') : _('设为当前'));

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
