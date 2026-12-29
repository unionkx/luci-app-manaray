'use strict';
'require view';
'require form';

return view.extend({
	render: function() {
		var m = new form.Map('manaray', _('Routing Rules'),
			_('Configure Xray routing mode and custom domain/IP rules. Private IPs (geoip:private) always bypass the proxy.'));

		var s = m.section(form.NamedSection, 'rules', 'rules', _('Rule Settings'));
		s.anonymous = true;

		var o;
		o = s.option(form.ListValue, 'mode', _('Routing Mode'));
		o.value('bypass_cn', _('绕过大陆白名单（推荐）'));
		o.value('gfw', _('GFWList 模式'));
		o.value('global', _('全局代理模式'));
		o.value('all', _('全部代理模式'));
		o.default = 'gfw';


		o = s.option(form.DynamicList, 'direct_domain', _('Custom Direct Domains'),
			_('Examples: domain:example.cn, geosite:apple, full:www.example.com'));

		o = s.option(form.DynamicList, 'direct_ip', _('Custom Direct IPs / CIDRs'),
			_('Examples: 1.2.3.4/32, 10.0.0.0/8, geoip:cn'));

		o = s.option(form.DynamicList, 'proxy_domain', _('Custom Proxy Domains'),
			_('Examples: domain:google.com, geosite:openai'));

		o = s.option(form.DynamicList, 'proxy_ip', _('Custom Proxy IPs / CIDRs'),
			_('Examples: 8.8.8.8/32, 1.1.1.1/32'));

		o = s.option(form.DynamicList, 'block_domain', _('Blocked Domains (Blackhole)'),
			_('Examples: geosite:category-ads-all'));

		return m.render();
	}
});
