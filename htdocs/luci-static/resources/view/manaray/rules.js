'use strict';
'require view';
'require form';
'require rpc';
'require ui';

var callUpdateGeoIP = rpc.declare({ object: 'luci.manaray', method: 'update_geoip', expect: {} });
var callUpdateGeoSite = rpc.declare({ object: 'luci.manaray', method: 'update_geosite', expect: {} });

return view.extend({
	render: function() {
		var m = new form.Map('manaray', _('分流规则'),
			_('配置 Xray 分流模式与自定义域名/IP 规则。私有地址始终直连。'));

		var s = m.section(form.NamedSection, 'global', 'global', _('分流设置'));
		s.anonymous = true;

		var o;
		o = s.option(form.Flag, 'enable_transparent', _('启用透明代理'),
			_('使用 fw4/nftables 接管局域网流量。请关闭软/硬件 Flow Offloading 以避免绕过代理规则。'));
		o.rmempty = false;

		o = s.option(form.ListValue, 'proxy_mode', _('代理接管方式'));
		o.value('tproxy', _('透明代理（TPROXY，支持 TCP/UDP）'));
		o.depends('enable_transparent', '1');
		o.default = 'tproxy';
		o.rmempty = false;
		o.description = _('当前版本仅支持 TPROXY（fw4/nftables）。');

		o = s.option(form.Flag, 'ipv6_proxy', _('启用 IPv6 透明代理'));
		o.depends('enable_transparent', '1');
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.ListValue, 'mode', _('分流规则'));
		o.uciconfig = 'manaray';
		o.ucisection = 'rules';
		o.value('bypass_cn', _('绕过大陆白名单（推荐）'));
		o.value('gfw', _('GFWList 模式'));
		o.value('global', _('全局代理模式'));
		o.default = 'gfw';


		o = s.option(form.DynamicList, 'direct_domain', _('Custom Direct Domains'),
			_('Examples: domain:example.cn, geosite:apple, full:www.example.com'));
		o.ucisection = 'rules';

		o = s.option(form.DynamicList, 'direct_ip', _('Custom Direct IPs / CIDRs'),
			_('Examples: 1.2.3.4/32, 10.0.0.0/8, geoip:cn'));
		o.ucisection = 'rules';

		o = s.option(form.DynamicList, 'proxy_domain', _('Custom Proxy Domains'),
			_('Examples: domain:google.com, geosite:openai'));
		o.ucisection = 'rules';

		o = s.option(form.DynamicList, 'proxy_ip', _('Custom Proxy IPs / CIDRs'),
			_('Examples: 8.8.8.8/32, 1.1.1.1/32'));
		o.ucisection = 'rules';

		o = s.option(form.DynamicList, 'block_domain', _('Blocked Domains (Blackhole)'),
			_('Examples: geosite:category-ads-all'));
		o.ucisection = 'rules';

		o = s.option(form.ListValue, 'geo_source', _('规则数据更新源'));
		o.ucisection = 'rules';
		o.value('xray-rules-dat', 'Xray-rules-dat');
		o.value('domain-list-community', 'domain-list-community');
		o.default = 'xray-rules-dat';

		o = s.option(form.Flag, 'geo_auto_update', _('每周自动更新规则数据'));
		o.ucisection = 'rules';
		o.default = '0';
		o.rmempty = false;

		var actionBar = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('规则数据更新')),
			E('p', {}, _('GeoIP 和 GeoSite 可使用以下更新源：')),
			E('div', { 'style': 'margin:6px 0' }, [
				E('code', {}, 'https://github.com/XTLS/Xray-rules-dat/releases'),
				E('br'),
				E('code', {}, 'https://github.com/v2fly/domain-list-community/releases')
			]),
			E('div', { 'style': 'margin-top:10px;display:flex;gap:8px' }, [
				E('button', {
					'class': 'cbi-button cbi-button-apply',
					'click': function() {
						ui.showModal(_('Updating GeoIP'), [E('p', { 'class': 'spinning' }, _('Downloading GeoIP data...'))]);
						callUpdateGeoIP().then(function(r) {
							ui.hideModal();
							if (r && r.ok)
								ui.addNotification(null, E('p', {}, _('GeoIP 更新完成')), 'info');
							else
								ui.addNotification(null, E('p', {}, _('GeoIP 更新失败: ') + ((r && r.error) || '')), 'error');
						}).catch(function(e) {
							ui.hideModal();
							ui.addNotification(null, E('p', {}, _('GeoIP 更新失败: ') + e.message), 'error');
						});
					}
				}, _('更新 GeoIP')),
				E('button', {
					'class': 'cbi-button cbi-button-apply',
					'click': function() {
						ui.showModal(_('Updating GeoSite'), [E('p', { 'class': 'spinning' }, _('Downloading GeoSite data...'))]);
						callUpdateGeoSite().then(function(r) {
							ui.hideModal();
							if (r && r.ok)
								ui.addNotification(null, E('p', {}, _('GeoSite 更新完成')), 'info');
							else
								ui.addNotification(null, E('p', {}, _('GeoSite 更新失败: ') + ((r && r.error) || '')), 'error');
						}).catch(function(e) {
							ui.hideModal();
							ui.addNotification(null, E('p', {}, _('GeoSite 更新失败: ') + e.message), 'error');
						});
					}
				}, _('更新 GeoSite'))
			])
		]);

		return m.render().then(function(mapEl) {
			return E('div', {}, [ actionBar, mapEl ]);
		});
	}
});
