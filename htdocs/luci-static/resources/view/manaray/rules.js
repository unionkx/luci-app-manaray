'use strict';
'require view';
'require form';
'require rpc';
'require ui';
'require uci';

var callCheckGeoUpdate = rpc.declare({
	object: 'luci.manaray',
	method: 'check_geo_update',
	expect: {}
});

var callUpdateGeoIP = rpc.declare({
	object: 'luci.manaray',
	method: 'update_geoip',
	expect: {}
});

var callUpdateGeoSite = rpc.declare({
	object: 'luci.manaray',
	method: 'update_geosite',
	expect: {}
});

function splitLines(val) {
	if (Array.isArray(val))
		return val;
	return String(val || '')
		.split(/[\r\n,]+/)
		.map(function(s) { return s.trim(); })
		.filter(function(s) { return s.length > 0; });
}

return view.extend({
	load: function() {
		return Promise.all([
			uci.load('manaray'),
			callCheckGeoUpdate()
		]);
	},

	render: function(data) {
		var geoInfo = (data && data[1]) ? data[1] : {};
		var currentSource = uci.get('manaray', 'rules', 'geo_source') || geoInfo.source || 'xray-rules-dat';
		var supportsGeoIP = (currentSource !== 'domain-list-community');

		var m = new form.Map('manaray', _('分流规则'),
			_('配置路由分流模式、自定义域名/IP 列表以及 GeoIP / GeoSite 规则数据更新。'));

		var s = m.section(form.NamedSection, 'rules', 'rules', _('分流与 Geo 规则'));
		s.anonymous = true;
		s.addremove = false;
		s.tab('routing', _('路由策略'));
		s.tab('geo', _('Geo 数据更新'));

		var o;

		o = s.taboption('routing', form.ListValue, 'mode', _('分流模式'));
		o.value('bypass_cn', _('绕过大陆白名单（推荐）'));
		o.value('gfw', _('GFWList 模式（geosite:gfw）'));
		o.value('global', _('全局代理模式'));
		o.default = 'bypass_cn';
		o.rmempty = false;
		o.description = _('GFWList 模式使用 geosite:gfw 规则；推荐 Geo 源选择 v2rayA dist-v2ray-rules-dat 并更新 GeoSite（该源提供 gfw 分类）。');

		function addRuleListOption(name, label, placeholder) {
			var opt = s.taboption('routing', form.TextValue, name, label);
			opt.rows = 4;
			opt.placeholder = placeholder;
			opt.cfgvalue = function(section_id) {
				var list = uci.get('manaray', section_id, name);
				if (Array.isArray(list))
					return list.join('\n');
				return String(list || '');
			};
			opt.write = function(section_id, value) {
				var items = splitLines(value);
				if (items.length > 0)
					uci.set('manaray', section_id, name, items);
				else
					uci.unset('manaray', section_id, name);
			};
		}

		addRuleListOption('direct_domain', _('直连域名'), 'geosite:private');
		addRuleListOption('direct_ip', _('直连 IP / CIDR'), 'geoip:private');
		addRuleListOption('proxy_domain', _('代理域名'), 'geosite:telegram');
		addRuleListOption('proxy_ip', _('代理 IP / CIDR'), 'geoip:telegram');
		addRuleListOption('block_domain', _('拦截域名'), 'geosite:category-ads-all');

		o = s.taboption('geo', form.ListValue, 'geo_source', _('更新源'),
			_('Xray-rules-dat / v2rayA dist-v2ray-rules-dat 提供 GeoIP+GeoSite（含 gfw/geolocation-cn 等分类）；domain-list-community 仅提供 GeoSite（dlc.dat）。'));
		o.value('xray-rules-dat', 'XTLS Xray-rules-dat（推荐）');
		o.value('v2raya-dist', 'v2rayA dist-v2ray-rules-dat（GeoIP+GeoSite）');
		o.value('domain-list-community', 'domain-list-community（仅 GeoSite）');
		o.default = 'xray-rules-dat';
		o.rmempty = false;

		o = s.taboption('geo', form.Flag, 'geo_auto_update', _('启用自动更新'));
		o.default = '0';
		o.rmempty = false;

		o = s.taboption('geo', form.ListValue, 'geo_auto_interval', _('更新周期'));
		o.value('weekly', _('每周一次'));
		o.value('daily', _('每天一次'));
		o.default = 'weekly';
		o.depends('geo_auto_update', '1');

		var ipBtn = E('button', {
			'class': 'btn cbi-button cbi-button-apply',
			'disabled': !supportsGeoIP,
			'click': ui.createHandlerFn(this, function() {
				ipBtn.disabled = true;
				return callUpdateGeoIP().then(function(res) {
					if (res && res.ok) {
						ui.addNotification(null, E('p', {}, res.message || _('GeoIP 更新完成')), 'info');
					} else {
						ui.addNotification(null, E('p', {}, (res && res.message) || _('GeoIP 更新失败')), 'danger');
					}
				}).finally(function() {
					ipBtn.disabled = !supportsGeoIP;
				});
			})
		}, _('更新 GeoIP'));

		var siteBtn = E('button', {
			'class': 'btn cbi-button cbi-button-apply',
			'click': ui.createHandlerFn(this, function() {
				siteBtn.disabled = true;
				return callUpdateGeoSite().then(function(res) {
					if (res && res.ok) {
						ui.addNotification(null, E('p', {}, res.message || _('GeoSite 更新完成')), 'info');
					} else {
						ui.addNotification(null, E('p', {}, (res && res.message) || _('GeoSite 更新失败')), 'danger');
					}
				}).finally(function() {
					siteBtn.disabled = false;
				});
			})
		}, _('更新 GeoSite'));

		var checkBtn = E('button', {
			'class': 'btn cbi-button',
			'click': ui.createHandlerFn(this, function() {
				checkBtn.disabled = true;
				return callCheckGeoUpdate().then(function(res) {
					var src = (res && res.source) || currentSource;
					var ipOk = !!(res && res.supports_geoip);
					ui.addNotification(null, E('p', {},
						_('当前源：') + src + ' · ' +
						_('支持 GeoIP：') + (ipOk ? _('是') : _('否')) + ' · ' +
						_('支持 GeoSite：') + _('是')), 'info');
				}).finally(function() {
					checkBtn.disabled = false;
				});
			})
		}, _('刷新本地状态'));

		var assetDir = geoInfo.asset_dir || uci.get('manaray', 'global', 'asset_dir') || '/usr/share/xray';
		var geoCard = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('Geo 操作与目录状态')),
			E('p', { 'class': 'cbi-map-descr' },
				_('目标目录：') + assetDir +
				(supportsGeoIP ? '' : ' · ' + _('当前源不支持 GeoIP 更新'))),
			E('div', { 'style': 'display:flex;gap:8px;flex-wrap:wrap' }, [
				ipBtn,
				siteBtn,
				checkBtn
			])
		]);

		return m.render().then(function(mapEl) {
			var srcSelect = mapEl.querySelector('select[id*="geo_source"]');
			if (srcSelect) {
				var syncGeoIPBtn = function() {
					ipBtn.disabled = (srcSelect.value === 'domain-list-community');
				};
				srcSelect.addEventListener('change', syncGeoIPBtn);
				syncGeoIPBtn();
			}
			var cssLink = document.querySelector('link[data-manaray-css="1"]');
			if (!cssLink) {
				cssLink = E('link', {
					'rel': 'stylesheet',
					'href': L.resource('manaray/common.css'),
					'data-manaray-css': '1'
				});
				document.head.appendChild(cssLink);
			}
			return Promise.resolve(mapEl);
		}).then(function(mapEl) {
			return E('div', { 'class': 'manaray-rules-wrap manaray-view' }, [
				mapEl,
				geoCard
			]);
		});
	}
});
