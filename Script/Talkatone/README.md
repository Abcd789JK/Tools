# Talkatone 去广告

29 条广告域名拦截，抓包后真机二分测出来的。`tktn.be` 本体别拦，拦了 Talkatone 不能联网，只拦它的广告子域名 `lb-iad-*.tktn.be`。底部「Want Ad-Free Talkatone?」横幅是 App 本地写死的，规则去不掉。

- `Talkatone.sgmodule`：Surge 模块。
- `Talkatone.plugin`：Loon 插件。

两份规则一样，不用开 MitM。
