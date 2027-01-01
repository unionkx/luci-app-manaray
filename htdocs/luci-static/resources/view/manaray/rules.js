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
	params: [ 'force' ],
	expect: {}
});

var callUpdateGeoSite = rpc.declare({
	object: 'luci.manaray',
	method: 'update_geosite',
	params: [ 'force' ],
	expect: {}
});

var callGeoUpdateStatus = rpc.declare({
	object: 'luci.manaray',
	method: 'geo_update_status',
	expect: {}
});

function pollGeoUpdate(btn, label, done) {
	var tries = 0;
	var timer = window.setInterval(function() {
		tries++;
		callGeoUpdateStatus().then(function(st) {
			if (st && st.running) {
				if (tries > 150) {
					window.clearInterval(timer);
					btn.disabled = false;
					btn.textContent = label;
					ui.addNotification(null, E('p', {}, _('Geo 更新超时，请检查日志/网络后重试')), 'warning');
				}
				return;
			}
			window.clearInterval(timer);
			btn.disabled = false;
			btn.textContent = label;
			if (st && st.ok)
				ui.addNotification(null, E('p', {}, st.message || _('更新完成')), 'info');
			else
				ui.addNotification(null, E('p', {}, (st && st.message) || _('更新失败')), 'danger');
			if (typeof done === 'function')
				done(st || {});
		}).catch(function(e) {
			window.clearInterval(timer);
			btn.disabled = false;
			btn.textContent = label;
			ui.addNotification(null, E('p', {}, _('查询更新状态失败：') + (e.message || e)), 'danger');
		});
	}, 2000);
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
		var currentSource = uci.get('manaray', 'rules', 'geo_source') || geoInfo.source || 'v2raya-dist-rules-dat';
		var supportsGeoIP = !(geoInfo && geoInfo.supports_geoip === false);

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
		o.value('gfw', _('GFWList 模式（按代理列表匹配，其余直连）'));
		o.value('global', _('全局代理模式'));
		o.default = 'bypass_cn';
		o.rmempty = false;

		function addRuleListOption(name, label, placeholder) {
			var opt = s.taboption('routing', form.DynamicList, name, label);
			opt.datatype = 'string';
			opt.placeholder = placeholder;
			opt.rmempty = true;
		}

		addRuleListOption('direct_domain', _('直连域名'), 'geosite:private');
		addRuleListOption('direct_ip', _('直连 IP / CIDR'), 'geoip:private');
		addRuleListOption('proxy_domain', _('代理域名'), 'geosite:category-ads-all');
		addRuleListOption('proxy_ip', _('代理 IP / CIDR'), 'geoip:cn');
		addRuleListOption('block_domain', _('拦截域名'), 'geosite:category-ads-all');
		addRuleListOption('block_ip', _('拦截 IP / CIDR'), 'geoip:private');

		o = s.taboption('geo', form.DummyValue, 'geo_source', _('更新源'));
		o.cfgvalue = function() { return 'v2rayA/dist-v2ray-rules-dat（Loyalsoldier）'; };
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
				ipBtn.textContent = _('更新中...');
				return callUpdateGeoIP('1').then(function(res) {
					if (res && res.running) {
						ui.addNotification(null, E('p', {}, res.message || _('GeoIP 更新已启动')), 'info');
						pollGeoUpdate(ipBtn, _('更新 GeoIP'), function() { ipBtn.disabled = !supportsGeoIP; });
						return;
					}
					ipBtn.disabled = !supportsGeoIP;
					ipBtn.textContent = _('更新 GeoIP');
					if (res && res.ok)
						ui.addNotification(null, E('p', {}, res.message || _('GeoIP 更新完成')), 'info');
					else
						ui.addNotification(null, E('p', {}, (res && res.message) || _('GeoIP 更新失败')), 'danger');
				}).catch(function(e) {
					ipBtn.disabled = !supportsGeoIP;
					ipBtn.textContent = _('更新 GeoIP');
					ui.addNotification(null, E('p', {}, _('GeoIP 更新失败：') + (e.message || e)), 'danger');
				});
			})
		}, _('更新 GeoIP'));

		var siteBtn = E('button', {
			'class': 'btn cbi-button cbi-button-apply',
			'click': ui.createHandlerFn(this, function() {
				siteBtn.disabled = true;
				siteBtn.textContent = _('更新中...');
				return callUpdateGeoSite('1').then(function(res) {
					if (res && res.running) {
						ui.addNotification(null, E('p', {}, res.message || _('GeoSite 更新已启动')), 'info');
						pollGeoUpdate(siteBtn, _('更新 GeoSite'));
						return;
					}
					siteBtn.disabled = false;
					siteBtn.textContent = _('更新 GeoSite');
					if (res && res.ok)
						ui.addNotification(null, E('p', {}, res.message || _('GeoSite 更新完成')), 'info');
					else
						ui.addNotification(null, E('p', {}, (res && res.message) || _('GeoSite 更新失败')), 'danger');
				}).catch(function(e) {
					siteBtn.disabled = false;
					siteBtn.textContent = _('更新 GeoSite');
					ui.addNotification(null, E('p', {}, _('GeoSite 更新失败：') + (e.message || e)), 'danger');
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
				}).catch(function(e) {
					var msg = _('检查更新失败：') + ((e && e.message) ? e.message : _('未知错误'));
					ui.addNotification(null, E('p', {}, msg), 'danger');
				}).finally(function() {
					checkBtn.disabled = false;
				});
			})
		}, _('检查更新'));

		var assetDir = geoInfo.asset_dir || uci.get('manaray', 'global', 'asset_dir') || '/usr/share/xray';
		var geoCard = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('Geo 操作与目录状态')),
			E('p', { 'class': 'cbi-map-descr' },
				_('目标目录：') + assetDir),
			E('div', { 'style': 'display:flex;gap:8px;flex-wrap:wrap' }, [
				ipBtn,
				siteBtn,
				checkBtn
			])
		]);

		return m.render().then(function(mapEl) {
			/* 当前 Geo 源均支持 GeoIP/GeoSite，无需切换禁用 */
		var cssLink = document.querySelector('link[data-manaray-css="1"]');
		if (!cssLink) {
			cssLink = E('link', {
				'rel': 'stylesheet',
				'href': L.resource('manaray/common.css'),
				'data-manaray-css': '1'
			});
			document.head.appendChild(cssLink);
		}
			return Promise.resolve(mapEl); }).then(function(mapEl) {
			return E('div', { 'class': 'manaray-rules-wrap manaray-view' }, [
				mapEl,
				geoCard
			]);
		});
	}
});
