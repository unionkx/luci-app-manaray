'use strict';
'require view';
'require form';
'require rpc';
'require ui';
'require uci';

var callUpdateGeoIP = rpc.declare({ object: 'luci.manaray', method: 'update_geoip', expect: {} });
var callUpdateGeoSite = rpc.declare({ object: 'luci.manaray', method: 'update_geosite', expect: {} });
var callCheckGeo = rpc.declare({ object: 'luci.manaray', method: 'check_geo_update', expect: {} });

return view.extend({
	load: function() {
		return uci.load('manaray');
	},

	render: function() {
		var m = new form.Map('manaray', _('分流规则'),
			_('配置 Xray 分流模式与自定义域名/IP 规则。私有地址始终直连。'));

		var o;

		var s2 = m.section(form.NamedSection, 'rules', 'rules', _('分流规则'));
		s2.anonymous = true;

		o = s2.option(form.ListValue, 'mode', _('分流规则'));
		o.value('bypass_cn', _('绕过大陆白名单（推荐）'));
		o.value('gfw', _('GFWList 模式'));
		o.value('global', _('全局代理模式'));
		o.default = 'gfw';

		o = s2.option(form.DynamicList, 'direct_domain', _('Custom Direct Domains'),
			_('Examples: domain:example.cn, geosite:apple, full:www.example.com'));

		o = s2.option(form.DynamicList, 'direct_ip', _('Custom Direct IPs / CIDRs'),
			_('Examples: 1.2.3.4/32, 10.0.0.0/8, geoip:cn'));

		o = s2.option(form.DynamicList, 'proxy_domain', _('Custom Proxy Domains'),
			_('Examples: domain:google.com, geosite:openai'));

		o = s2.option(form.DynamicList, 'proxy_ip', _('Custom Proxy IPs / CIDRs'),
			_('Examples: 8.8.8.8/32, 1.1.1.1/32'));

		o = s2.option(form.DynamicList, 'block_domain', _('Blocked Domains (Blackhole)'),
			_('Examples: geosite:category-ads-all'));

		o = s2.option(form.DummyValue, '_geoip_path', _('GeoIP 路径'));
		o.cfgvalue = function() {
			var dir = uci.get('manaray', 'global', 'asset_dir') || '/usr/share/xray';
			return dir.replace(/\/+$/, '') + '/geoip.dat';
		};

		o = s2.option(form.DummyValue, '_geosite_path', _('GeoSite 路径'));
		o.cfgvalue = function() {
			var dir = uci.get('manaray', 'global', 'asset_dir') || '/usr/share/xray';
			return dir.replace(/\/+$/, '') + '/geosite.dat';
		};

		o = s2.option(form.ListValue, 'geo_source', _('更新源'));
		o.value('xray-rules-dat', 'Xray-rules-dat');
		o.value('domain-list-community', 'domain-list-community');
		o.default = 'xray-rules-dat';

		o = s2.option(form.Flag, 'geo_auto_update', _('每周自动更新一次'));
		o.default = '0';
		o.rmempty = false;

		var actionBar = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('GeoIP / GeoSite 规则数据更新')),
			E('p', { 'style': 'color:#666' }, _('更新规则数据后无需改节点配置；失败时保留旧文件。')),
			E('p', {}, _('GeoIP 和 GeoSite 可使用以下更新源：')),
			E('div', { 'style': 'margin:6px 0' }, [
				E('code', {}, 'https://github.com/XTLS/Xray-rules-dat/releases'),
				E('br'),
				E('code', {}, 'https://github.com/v2fly/domain-list-community/releases')
			]),
			E('div', { 'style': 'margin-top:10px;display:flex;gap:8px;flex-wrap:wrap;' }, [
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
				}, _('更新 GeoSite')),
				E('button', {
					'class': 'cbi-button cbi-button-action',
					'click': function() {
						ui.showModal(_('Checking Geo Update Source'), [E('p', { 'class': 'spinning' }, _('Checking update source...'))]);
						callCheckGeo().then(function(r) {
							ui.hideModal();
							var src = (r && r.source) || 'xray-rules-dat';
							var url = (src === 'domain-list-community')
								? 'https://github.com/v2fly/domain-list-community/releases'
								: 'https://github.com/XTLS/Xray-rules-dat/releases';
							ui.addNotification(null, E('p', {}, _('当前更新源: %s。发布页: ').format(src) + url), 'info');
						}).catch(function(e) { ui.hideModal(); ui.addNotification(null, E('p', {}, _('检查失败: ') + e.message), 'error'); });
					}
				}, _('检查更新'))
			])
		]);

		return m.render().then(function(mapEl) {
			return E('div', {}, [ actionBar, mapEl ]);
		});
	}
});
