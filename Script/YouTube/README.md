# YouTube 净化脚本

基于 [Maasea/sgmodule](https://github.com/Maasea/sgmodule) 的 YouTube.Enhance（Apache-2.0），增加隐藏底栏订阅按钮。

- `YouTube.Enhance.sgmodule`：Surge 模块，参数比上游多一个「屏蔽订阅按钮」，默认开启。thNylHx/Tools 的 MyBlockads 清单以此为来源，只合并进 Loon。
- `YouTube.Enhance.plugin`：Loon 插件，与模块同一套参数和脚本，可直接单独安装。
- `youtube.response.js`：上游打包脚本的本地副本，只改了两处：
  1. 默认参数 `decodeParams({...})` 里加 `blockSubscriptions:!0`
  2. guide 底栏移除列表里加 `e.blockSubscriptions&&t.push("FEsubscriptions")`
- `youtube.request.js`：上游原样复制，未修改，模块里两个 request 脚本路径都指向本地副本。

上游更新后：重新下载上游 `Script/Youtube/youtube.response.js` 和 `youtube.request.js` 覆盖本地副本，response 按上面两处重新打补丁，文件头保留出处和修改说明。
