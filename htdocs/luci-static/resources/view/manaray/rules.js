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
		o.value('gfw', _('GFWList (geosite:gfw -> proxy, others direct)'));
		o.value('global', _('Global Proxy (optional CN bypass)'));
		o.value('all', _('All Proxy (only private IPs direct)'));
		o.default = 'gfw';

		o = s.option(form.Flag, 'bypass_cn_domain', _('Bypass CN Domains (geosite:cn)'));
		o.depends('mode', 'global');
		o.default = '1';

		o = s.option(form.Flag, 'bypass_cn_ip', _('Bypass CN IPs (geoip:cn)'));
		o.depends('mode', 'global');
		o.default = '1';

		o = s.option(form.ListValue, 'domain_strategy', _('Domain Strategy'));
		o.value('IPIfNonMatch', 'IPIfNonMatch');
		o.value('AsIs', 'AsIs');
		o.value('IPOnDemand', 'IPOnDemand');
		o.default = 'IPIfNonMatch';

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
