'use strict';
'require view';
'require form';
'require rpc';
'require ui';
'require uci';

var callUpdateGeoIP = rpc.declare({ object: 'luci.manaray', method: 'update_geoip', expect: {} });
var callUpdateGeoSite = rpc.declare({ object: 'luci.manaray', method: 'update_geosite', expect: {} });
var callCheckGeo = rpc.declare({ object: 'luci.manaray', method: 'check_geo_update', expect: {} });
var callGeoUpdateStatus = rpc.declare({ object: 'luci.manaray', method: 'geo_update_status', expect: {} });

function ensureStyle() {
	if (document.getElementById('manaray-common-style'))
		return;
	var link = document.createElement('link');
	link.id = 'manaray-common-style';
	link.rel = 'stylesheet';
	link.href = L.resource('manaray/common.css');
	document.head.appendChild(link);
}

return view.extend({
	load: function() {
		return uci.load('manaray');
	},

	render: function() {
		ensureStyle();
		var m = new form.Map('manaray', _('分流规则'),
			_('配置路由分流模式与自定义域名/IP 规则列表。'));

		var o;

		var s2 = m.section(form.NamedSection, 'rules', 'rules', _('路由策略'));
		s2.anonymous = true;

		function listValue(name, title, desc, rows) {
			var opt = s2.option(form.TextValue, name, title, desc);
			opt.rows = rows || 4;
			opt.wrap = 'off';
			opt.cfgvalue = function(section_id) {
				var v = uci.get('manaray', section_id, name);
				if (Array.isArray(v)) return v.filter(function(x){ return x && String(x).trim(); }).join('\n');
				if (v == null) return '';
				return String(v).split(/[\r\n,]+/).map(function(s){ return s.trim(); }).filter(Boolean).join('\n');
			};
			opt.write = function(section_id, formvalue) {
				var vals = String(formvalue || '').split(/[\r\n,]+/).map(function(s){ return s.trim(); }).filter(Boolean);
				if (vals.length)
					uci.set('manaray', section_id, name, vals);
				else
					uci.unset('manaray', section_id, name);
			};
			return opt;
		}

		o = listValue('direct_domain', _('直连域名'),
			_('每行一个，示例：domain:example.cn、geosite:apple、full:www.example.com'), 3);

		o = listValue('direct_ip', _('直连 IP / CIDR'),
			_('每行一个，示例：1.2.3.4/32、10.0.0.0/8、geoip:cn'), 3);

		o = listValue('proxy_domain', _('代理域名'),
			_('每行一个，示例：geosite:google、geosite:github'), 3);

		o = listValue('proxy_ip', _('代理 IP / CIDR'),
			_('每行一个，示例：geoip:telegram'), 3);

		o = listValue('block_domain', _('拦截域名'),
			_('每行一个，示例：geosite:category-ads-all'), 3);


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

		o = s2.option(form.Flag, 'geo_auto_update', _('自动更新 Geo 数据'));
		o.default = '0';
		o.rmempty = false;

		o = s2.option(form.ListValue, 'geo_auto_interval', _('更新频率'));
		o.value('weekly', _('每周'));
		o.value('daily', _('每天'));
		o.default = 'weekly';
		o.depends('geo_auto_update', '1');

		function pollGeoUpdate(title, kind) {
			ui.showModal(title, [E('p', { 'class': 'spinning' }, _('正在下载并更新，请稍候...'))]);
			var tries = 0;
			var timer = window.setInterval(function() {
				tries++;
				callGeoUpdateStatus().then(function(s) {
					if (s && s.running) {
						if (tries > 90) {
							window.clearInterval(timer);
							ui.hideModal();
							ui.addNotification(null, E('p', {}, _('更新超时，请稍后查看日志或重试。')), 'warning');
						}
						return;
					}
					window.clearInterval(timer);
					ui.hideModal();
					if (s && s.ok)
						ui.addNotification(null, E('p', {}, (kind || 'Geo') + _(' 更新完成')), 'info');
					else
						ui.addNotification(null, E('p', {}, (kind || 'Geo') + _(' 更新失败: ') + ((s && s.error) || '')), 'error');
				}).catch(function(e) {
					window.clearInterval(timer);
					ui.hideModal();
					ui.addNotification(null, E('p', {}, _('更新状态查询失败: ') + e.message), 'error');
				});
			}, 2000);
		}

		var actionBar = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('GeoIP / GeoSite 规则数据更新')),
			E('p', { 'style': 'opacity:.8' }, _('更新规则数据后无需改节点配置；失败时保留旧文件。')),
			E('p', {}, _('GeoIP 和 GeoSite 可使用以下更新源：')),
			E('div', { 'style': 'margin:6px 0' }, [
				E('code', {}, 'https://github.com/XTLS/Xray-rules-dat/releases'),
				E('br'),
				E('code', {}, 'https://github.com/v2fly/domain-list-community/releases')
			]),
			E('p', { 'style': 'opacity:.8;margin:6px 0 0;' }, _('注意：domain-list-community 仅提供 GeoSite（dlc.dat）；GeoIP 请使用 Xray-rules-dat。')),
			E('div', { 'style': 'margin-top:10px;display:flex;gap:8px;flex-wrap:wrap;' }, [
				E('button', {
					'class': 'cbi-button cbi-button-apply',
					'click': function() {
						var src = uci.get('manaray', 'rules', 'geo_source') || 'xray-rules-dat';
						if (src === 'domain-list-community') {
							ui.addNotification(null, E('p', {}, _('domain-list-community 仅提供 GeoSite，不提供 GeoIP。请将更新源切换为 Xray-rules-dat 后再更新 GeoIP。')), 'warning');
							return;
						}
						ui.showModal(_('正在更新 GeoIP'), [E('p', { 'class': 'spinning' }, _('正在启动更新...'))]);
						callUpdateGeoIP().then(function(r) {
							if (r && (r.started || r.running)) { pollGeoUpdate(_('正在更新 GeoIP'), 'GeoIP'); return; }
							ui.hideModal();
							if (r && r.ok) ui.addNotification(null, E('p', {}, _('GeoIP 更新完成')), 'info');
							else ui.addNotification(null, E('p', {}, _('GeoIP 更新失败: ') + ((r && r.error) || '')), 'error');
						}).catch(function(e) { ui.hideModal(); ui.addNotification(null, E('p', {}, _('GeoIP 更新失败: ') + e.message), 'error'); });
					}
				}, _('更新 GeoIP')),
				E('button', {
					'class': 'cbi-button cbi-button-apply',
					'click': function() {
						ui.showModal(_('正在更新 GeoSite'), [E('p', { 'class': 'spinning' }, _('正在启动更新...'))]);
						callUpdateGeoSite().then(function(r) {
							if (r && (r.started || r.running)) { pollGeoUpdate(_('正在更新 GeoSite'), 'GeoSite'); return; }
							ui.hideModal();
							if (r && r.ok) ui.addNotification(null, E('p', {}, _('GeoSite 更新完成')), 'info');
							else ui.addNotification(null, E('p', {}, _('GeoSite 更新失败: ') + ((r && r.error) || '')), 'error');
						}).catch(function(e) { ui.hideModal(); ui.addNotification(null, E('p', {}, _('GeoSite 更新失败: ') + e.message), 'error'); });
					}
				}, _('更新 GeoSite')),
				E('button', {
					'class': 'cbi-button cbi-button-action',
					'click': function() {
						ui.showModal(_('检查更新源'), [E('p', { 'class': 'spinning' }, _('正在检查更新源...'))]);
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
			return E('div', {}, [ mapEl, actionBar ]);
		});
	}
});
