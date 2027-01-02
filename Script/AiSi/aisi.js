// 爱思助手：精选、应用、游戏三页空白，搜索页热门搜索、热门推荐全清。
// 字段置空数组不删除，删了搜索页读 .length 会报 undefined。
let body = $response.body;
try {
  const obj = JSON.parse(body);
  if ($request.url.includes("getAppList")) {
    obj.app = [];
    obj.spappli = [];
    obj.ad = [];
    obj.adli = [];
    obj.bannerMenuItem = [];
  } else if ($request.url.includes("getHotSearchList")) {
    obj.list = [];
    obj.list2 = [];
    obj.adli = [];
    obj.spappli = [];
  }
  body = JSON.stringify(obj);
} catch (e) {}
$done({ body });
