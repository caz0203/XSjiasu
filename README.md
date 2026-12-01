# 文件下载助手

[![Build IPA](https://github.com/caz0203/XSjiasu/actions/workflows/build.yml/badge.svg)](https://github.com/caz0203/XSjiasu/actions/workflows/build.yml)

**粘贴一个链接，剩下的交给它。**

一个自建的 iOS 16+ 通用链接解析 / 预览 / 高速下载 App：网盘分享（可进文件夹挑文件）、短视频、网页视频、GitHub、磁力链接，一个入口搞定。

| 项 | 值 |
| --- | --- |
| 包名 | `com.shilian.linkharvest` |
| 版本 | 3.7.0 (27) |
| 最低系统 | iOS 16.0，arm64 |
| 安装包 | `FileDownloadAssistant-3.7.0-ios16.ipa` · 846 KB |
| SHA-256 | `1a032e30ca8fb6d8d6dde21be72a7df0447ef19befe91358277e1cac65221de2` |
| 体积 | 纯 Objective-C + 系统框架，无第三方二进制 |
| 安装方式 | TrollStore 巨魔 / 证书签名（Sideloadly、Esign、AltStore、爱思） |
| 作者 | 小帅 · 57844458@qq.com |

---

## 一、3.7.0：资源页的热门发现

资源页不再是一块空态：没输入关键词时，网盘侧给「热门推荐」，GitHub 侧给「热门 Star」，都是两列卡片，点开就能用。

### 1. 网盘热门推荐

- 取一组热门词（电影、剧集、教程、资料、软件等 12 个，分两批），每个词搜一条最靠前的分享，做成卡片：封面渐变 + 平台标签 + 标题 + 时间 / 文件数。
- 点卡片直接进分享目录挑文件，和搜索结果的体验一致。
- 索引没命中时不硬凑：这张卡退化成「热门搜索」词卡，点一下就拿这个词去搜。
- 右上角「换一批」在两批词之间轮换。

### 2. GitHub 热门 Star

- 取最近 7 天创建、star 超过 50 的仓库，按 star 排序取前 12 个；切到 30 天时门槛抬到 300，避免榜单被小项目铺满。
- 卡片显示 `owner/repo`、语言和 star 数，点进仓库详情，README、Release、源码 ZIP 都在。
- 右上角在「近 7 天」和「近 30 天」之间切换，切回来仍用缓存。

### 3. 缓存与兜底

- 热门结果缓存 10 分钟，来回切分段不重复请求。
- GitHub 取不到时用上一次的榜单顶上，并在下方注明；一次都没取到就显示错误和「重试」。
- 网盘并发 3 个词，8 秒还没齐就先把已有的卡片摆出来，缺的位置补词卡。
- 清空搜索框会回到热门，不会停在「没有找到」的空态。

### 版本信息

- 版本：**3.7.0 (27)**，iOS 16.0+ / arm64
- 安装包：`FileDownloadAssistant-3.7.0-ios16.ipa` · 846 KB
- SHA-256：`1a032e30ca8fb6d8d6dde21be72a7df0447ef19befe91358277e1cac65221de2`

---

## 二、3.6.1：互联状态一眼可见

两个小修：解析页的「互联」胶囊现在会显示服务状态，扫码页的取景框在旋转和 iPad 上不会再错位。

### 1. 胶囊会变色

- 互联开着的时候，解析页页头的胶囊变成绿色「互联中」；关掉就回到蓝色的「互联」。
- 从互联页返回、从别的页签切回来都会刷新，不用再进去确认服务还在不在。
- 开着的时候旁白读作「设备互联已开启」。

### 2. 取景框跟随布局

- 扫码页的白色取景框以前只在第一次显示时算一次位置，横屏或 iPad 分屏旋转后会偏。
- 现在每次布局都重算，框始终在屏幕中央，尺寸跟着屏宽收（最大 240pt）。

### 版本信息

- 版本：**3.6.1 (26)**，iOS 16.0+ / arm64
- 安装包：`FileDownloadAssistant-3.6.1-ios16.ipa` · 825 KB
- SHA-256：`7af9e27d16ccc12738e3d2a523176d076ca769522f77fa53078c72f699fb43c3`

---

## 三、3.6.0：设备互联与独立资源页

搜索从解析页里搬了出来：底栏多了一个「资源」，解析页原来的资源搜索入口换成设备互联。手机和电脑连同一个 Wi-Fi，手机上点一下开启，电脑浏览器打开地址或扫码，就能互传文字、链接和文件。

### 1. 资源单独一页

- 底栏从四项变成五项：解析 / 资源 / 网盘 / 传输 / 我的。
- 资源页有自己的大标题、副标题和搜索框，网盘资源与 GitHub 分段、平台筛选、排序都保持原样。
- 解析页只留解析本身：粘贴、口令、收藏、最近解析，不再挤一个搜索入口。

### 2. 解析页的「互联」

- 页头右侧是「互联」胶囊，下面是「设备互联」卡片，点进去是独立的设备互联页。
- 页面里可以开启 / 关闭互联，查看访问地址和二维码，复制地址，扫码连接，输入设备地址，打开分享链接。
- 附近设备 / 我的分享 / 收件箱三段：电脑浏览器连进来会出现在「附近设备」，手机分享出去的文件在「我的分享」，电脑发来的文字和文件在「收件箱」。

### 3. 怎么传

- 开启后手机在本机起一个局域网 HTTP 服务（随机端口），电脑连同一 Wi-Fi，浏览器打开 `http://192.168.x.x:端口`。
- 网页可以发文字或链接，也可以拖拽、多选上传文件；手机收件箱里能复制文字、预览文件、删除条目。
- 手机可以选文件、选文件夹（逐个加入分享），或者从下载目录挑文件，生成下载链接和二维码，电脑网页直接下载。
- 手机给电脑发消息，网页每 2 秒自动刷新；iOS 会挂起后台的本地服务，页面里提示保持 App 在前台。

### 版本信息

- 版本：**3.6.0 (25)**，iOS 16.0+ / arm64
- 安装包：`FileDownloadAssistant-3.6.0-ios16.ipa` · 825 KB
- SHA-256：`1138b5976ab50821e3d3d9a5e9c01aff9f0bb17e48511921cc24fcaa12a3ecaf`

---

## 四、3.5.3：README 里点链接原地看

README 里的链接以前会推开一个内置浏览器页面，看完要一层层返回。现在点链接直接在 README 卡片里打开：卡片顶部出现「‹ README」和当前域名，网页在卡片里滚动，点一下回到原来的 README，详情页不会跳走。

### 1. 卡片内浏览

- 点 README 里任意 http(s) 链接，都在原位置打开，不再 push 新页面。
- 卡片高度收成屏幕高度的 60%（380–600pt），网页在卡片里自己滚，不会把详情页拉成几千点长。
- 顶部工具条左边是「‹ README」返回，右边显示当前域名；返回后 README 还是原来那一份，不用重新加载。
- 网页里的 `target="_blank"` 也塞回同一个浏览视图，不会另开窗口。

### 2. 边界处理

- `mailto:`、`tel:` 这类不是网页的链接仍交给系统处理。
- 页面打不开时提示「这个页面打不开」，工具条还在，可以直接返回。
- 进入浏览时自动把卡片顶部滚进视野，返回按钮始终看得见。

### 版本信息

- 版本：**3.5.3 (24)**，iOS 16.0+ / arm64
- 安装包：`FileDownloadAssistant-3.5.3-ios16.ipa` · 768 KB
- SHA-256：`5e5ab7a5e8f35981dd11059fdac986ce85972f5c31bfb53a2d69565fa2a92aa0`

---

## 五、3.5.2：点仓库名复制地址

仓库详情页顶部的 `owner/repo` 现在可以点：点一下就把仓库地址放进剪贴板，名字右侧多了一个小小的复制图标，提示这里能点。

### 1. 复制的是网页地址

- 复制 `https://github.com/owner/repo`，不是 `api.github.com` 的接口地址，粘到浏览器、微信、Issue 里都能直接打开。
- 地址优先取接口返回的 `html_url`，接口没给时按 `fullName` 拼一份，保证复制出来的永远是仓库主页。

### 2. 点击与反馈

- 点击区域覆盖整行，包括名字右侧的图标；按在名字上或图标上都能触发，不用精确点中文字。
- 复制成功轻震一下，并弹出「已复制仓库地址」，和搜索结果左滑复制是同一句提示。
- 无障碍旁白把这一行读作按钮，提示「复制仓库地址」，旁白用户也能用。

### 版本信息

- 版本：**3.5.2 (23)**，iOS 16.0+ / arm64
- 安装包：`FileDownloadAssistant-3.5.2-ios16.ipa` · 764 KB
- SHA-256：`aedc0042f1a50b8b7cd29a97f80a0a8688fbd6c80885556f39f2e21d2c84d5a3`

---

## 六、3.5.1：传输页布局修复

3.5.0 的传输页出现内容被挤成中间一条：卡片只剩几十点宽，速度数字被一条竖直的空白切断。根因不在传输页本身，而在背景视图的布局转换。

### 1. 零尺寸背景把父视图挤窄

- `LHUIStyle backdrop` 现在统一关闭 `translatesAutoresizingMaskIntoConstraints`。之前调用方漏了这一步，`CGRectZero` 的 frame 会被转成必需的宽高约束，和四边贴齐冲突；约束被打破后，传输页外层容器失去确定宽度，退化成由内部文字决定的细条。
- 传输页容器改为「铺满 + 子页自己留 18」，和页头落在同一条内容列，不再叠成 36。

### 2. 限宽约束改成确定解

- `pinColumn` / `pinColumnInScroll` 从「左边贴住 + 上限」改为三条：宽度等于可视宽度（999）、宽度等于上限（998）、宽度不超过上限（必需）。任意一条被打破时宽度仍有唯一解，不会再出现宽度未定义、由 intrinsic 尺寸决定的细条。

### 3. 顺带对齐的几处

- 网盘页：表格改为整屏铺，单元格自己的 18 生效，账号面板、分组表头、卡片从 36 回到 18。
- 网盘目录：表格整屏、卡片 12；排序条和底部操作条同步到 12，图标与文字落在 24。
- 传输页：页头与速率卡之间 2 → 10pt；任务行高 104 → 98，进度条按卡片底部定位，上下留白对称；标题右边界与百分比之间留出间距。

### 版本信息

- 版本：**3.5.1 (22)**，iOS 16.0+ / arm64
- 安装包：`FileDownloadAssistant-3.5.1-ios16.ipa` · 762 KB
- SHA-256：`c10478b2f6ce47826df4317bd2dd2728bfbf8672d317e6caf6ea35ab132dd989`

---

## 七、3.5.0：README 与网页一致

上一版 README 是自绘富文本，碰到 `<div align="center">`、徽章图片、表格就露馅：标签原样显示成一行行文字，badge 变成一堆链接，个别项目还会因为围栏配错让整段变成灰底代码。这一版把 README 交给 WebKit，按 GitHub 网页的排版重画。

### 1. 真网页渲染

- 新增 `LHMarkdownHTML`（纯 Foundation）把 Markdown 和内嵌 HTML 转成一份完整网页，再交给 `LHReadmeView` 里的 `WKWebView` 显示。
- 支持标题、段落、粗斜体、删除线、行内代码、围栏代码块、缩进代码块、有序 / 无序列表（含嵌套与任务列表）、引用、GFM 表格（含对齐）、分割线、引用式链接、裸链接、`<details>` 折叠块。
- GitHub 的提示块语法 `> [!NOTE]` / `[!TIP]` / `[!IMPORTANT]` / `[!WARNING]` / `[!CAUTION]` 按官方配色渲染成带左边框和标题的卡片。
- 内嵌 HTML 原样保留：`<div align="center">` 居中、`<img>` 徽章、`<br>`、`<sub>`、`<kbd>`、HTML 表格都与网页一致；`<script>`、`on*` 事件和 `javascript:` 链接会被清掉。

### 2. 图片与链接

- 相对路径按仓库和分支补成绝对地址：`docs/a.png` → `raw.githubusercontent.com/owner/repo/branch/docs/a.png`；`/owner/repo/raw/main/x.svg` 这类站内绝对路径也能认。
- `srcset` 逐项补全，`<picture>` 正常显示；失效图片自动隐藏，不留破图占位。
- 点 README 里的链接不再跳系统 Safari，改用 App 内置浏览器打开；页内锚点忽略。

### 3. 排版与性能

- 样式按 GitHub `markdown-body` 重写：15px 正文、1.55 行高、标题下边框、行内代码浅灰底、代码块 8pt 圆角、表格斑马纹、引用左边框。
- 深色模式单独一套配色（正文 `#e6edf3`、链接 `#4493f8`、代码块 `#151b23`），切换外观即时重载。
- 页面高度用 `ResizeObserver` 加多次定时测量回传原生，图片陆续加载完也不会被截断；网页本身不滚动，跟外层详情页一起滚。
- README 截断上限从 20,000 字放到 **120,000 字**，按行截断，不会切坏标签或代码块。

### 版本信息

- 版本：**3.5.0 (21)**，iOS 16.0+ / arm64
- 安装包：`FileDownloadAssistant-3.5.1-ios16.ipa` · 762 KB
- SHA-256：`c10478b2f6ce47826df4317bd2dd2728bfbf8672d317e6caf6ea35ab132dd989`

---

## 八、3.4.0：屏幕适配

这一版不加功能，把界面从「按 iPhone 竖屏写死」改成一套能跟着屏幕走的布局：小屏不挤、大屏不散、iPad 能正常用。

### 1. 一条 680pt 的内容列

- 首页、网盘、传输、我的、GitHub、搜索页、仓库详情、代码预览，内容宽度统一收在 **680pt** 以内，宽屏时水平居中。
- iPhone 竖屏（375–440pt）仍按 18pt 边距铺满，观感与 3.3.0 一致；iPad 竖屏两侧各留 44pt，横屏居中一块阅读区，长 README 不会拉成一整行。
- 表格把单元格自带的 18pt 内边距算进去，卡片边缘、页头标题、搜索框、分段、空态全部落在同一条竖线上。

### 2. iPad 原生尺寸

- 设备族从 iPhone 扩到 **iPhone + iPad**，iPad 支持竖屏、倒置与左右横屏。
- 底栏胶囊在宽屏下不再拉成一条长条，收成 **520pt 居中**；页签变宽后药丸底板最多 96pt。
- 所有 action sheet 都补了 popover 锚点，iPad 上点排序、收藏、账号菜单不会崩。

### 3. 横屏与安全区

- 底栏左右跟着安全区走，横屏时不会被圆角或系统手势条切掉。
- 旋转、分屏、台前调度改变窗口大小时，Auto Layout 页面自动重排；网盘目录、GitHub 列表这类 frame 布局的页面在 `viewDidLayoutSubviews` 里重新计算列宽。
- 页头、筛选条、底部操作条与列表共用同一条列，宽屏下不会出现「标题在中间、按钮在屏幕边缘」。

### 4. 细节

- 首页与 GitHub 建仓页补上键盘避让：键盘弹起时只补足超出的高度，不会多出一大截空白。
- 底栏药丸宽度按页签宽度自适应，小屏不溢出、大屏不显小。
- `textFaint` 提亮一档（浅色 `#6E7789` / 深色 `#7B869B`），10.5pt 的辅助说明与未选中页签对比度更好。
- Toast 最大宽度 320pt，iPad 上不会再拉成一条通栏提示。
- 发布包默认**不含本机访问令牌**：`LHSecrets.local.h` 只参与自用构建，`scripts/build_linux.sh` 对外打包时定义 `LH_RELEASE_BUILD`，二进制里搜不到 `ghp_` 字符串；要打自用包时加 `INCLUDE_LOCAL_SECRETS=1`。

### 版本信息

- 版本：**3.4.0 (20)**，iOS 16.0+ / arm64
- 安装包：`FileDownloadAssistant-3.4.0-ios16.ipa` · 740 KB
- SHA-256：`6e9f86bd7f75a2522798d9db302f8e0a3f40d08c180df947aedc0831e5ca8354`

---

## 九、3.3.0：GitHub 社区

这一版只动 GitHub 板块，把它从「搜仓库 + 下 ZIP」补成能正常逛社区：搜索、看文件、Star、建仓。

### 1. 搜索：三类目标，能翻页

- **仓库 / 用户 / 代码**三种类型切换，代码搜索按 GitHub 规定要求登录。
- 排序保留**最佳匹配 / 最多星标 / 最近更新**；换类型自动回到最佳匹配。
- 结果滚到底自动加载下一页。分页严格按响应头 `Link: rel="next"` 判断是否还有，不自己拼页码，和网页行为一致。
- 空关键词时首屏不是空白，而是**本周热门**（近七天有推送、星标过千，按星标排序，等价于网页 Trending 的近似口径）加三个入口：新建仓库 / 我的仓库 / 我的 Star。

### 2. 仓库详情：README 会排版了

- README 从等宽纯文本改成 **Markdown 渲染**：标题、粗斜体、行内代码、代码围栏、列表、引用、链接、分割线都有对应样式，链接可直接点。
- 截断上限从 5,000 字放到 20,000 字，长 README 不用再去浏览器看。

> 3.5.0 起这块换成 WebKit 网页渲染，徽章、表格、提示块都能显示，截断上限提到 120,000 字，详见第一章。
- 操作行三颗按钮：**源码 ZIP / 浏览文件 / Star**；「浏览器打开」挪到右上角，不再占按钮位。
- Star 走 `PUT / DELETE /user/starred`，进页面先查一次状态，点一下即切换，带触感反馈。

### 3. 文件浏览：像在网页里点目录

- 走 contents API **逐层进入**，目录在前、文件在后，各自按名称排序。
- 按扩展名给图标：文件夹、图片、压缩包、音视频、代码、配置、文档。
- **文本文件直接预览**（Markdown、代码、配置、日志都算），等宽排版、可选中复制，右上角可存到下载目录；超过 400 KB 或二进制文件走下载。
- 任意文件**左滑下载**，行尾显示体积；目录行点进去继续浏览。
- 右上角**切分支**，切完重新列目录——源码 ZIP 和单文件下载都跟着当前分支走。

### 4. 建仓与个人仓库

- **新建仓库**：仓库名、简介、私有开关、自动生成 README，建好直接进详情页。
- **我的仓库 / 我 Star 的**：分页加载 + 下拉刷新。
- **用户与组织主页**：头像、简介、关注者、仓库数，下面是他的公开仓库列表。
- 未登录也能浏览公开仓库、文件和 Release；只有代码搜索、Star、建仓需要令牌。

### 5. 额度与实现说明

- 匿名 60 次/小时，登录 5,000 次/小时；右上角账号菜单会显示当前身份，方便判断是不是该登录了。
- 接口组合参考了三个开源 iOS 客户端：`ZLGithubClient`（搜索 / 个人仓库 / star 的调用方式）、`SwiftyGitClient`（分页只认 Link 头）、`SwiftHub`（语言筛选与文件查看器的取舍）。

## 十、3.2.0：整体界面统一

这一版不加新功能，把四个主页面收进同一套版式，重点重做了「网盘与账号」和底部导航。

### 1. 四个根页面共用一套页头

- **25pt 粗标题 + 12pt 副标题 + 38×38 右侧按钮**，首页 / 网盘 / 传输 / 我的全部对齐到 18pt 边距。
- 根页面隐藏系统导航栏，推入详情页时才出现返回栏；不再出现「网盘」导航标题压着「网盘与账号」的情况。
- 首页标题从居中改到左对齐，与其余三个页面同一基线、同一字重。

### 2. 网盘与账号重排

- 顶部新增**「已登录 / 收藏 / 订阅」统计卡**，登录进度和收藏数量一眼看到。
- 8 个可解析平台改成**双列 72pt 卡**：36pt 图标、名称、状态点；未登录只写「未登录」，不再挤「点此登录」。
- 9 个登录型平台改成**三列 80pt 磁贴**：图标在上、名称和状态在下，长名字自动缩放，GitHub 显示 `@账号`。
- 原来占掉半张卡位的「凭据只存本机」改成页头副标题 + 底部整行说明，平台网格不再被说明卡切断。
- 收藏 / 订阅分段头改成**吸顶磨砂条**，滚动时不会和卡片文字叠在一起；刷新按钮常驻，收藏页也可手动刷新。

### 3. 底部胶囊导航

- 64pt 高的悬浮玻璃胶囊，四个页签等宽，图标 22pt、文字 10.5pt。
- 选中态改成一枚**会在页签之间滑动的药丸底板**，点按时图标轻微回弹、带轻触感。
- 未选中图标与文字保持同一灰阶；进入详情页整条淡出，回到根页面淡入。
- 底栏改成**自绘容器**（不再继承 `UITabBarController`）：iOS 26 的系统浮动标签栏即使 `tabBar.hidden = YES` 也会自己画一遍标题，和胶囊叠成上下两排字，这一版彻底绕开。
- 内容底部留白按安全区算：有 home indicator 时胶囊贴着安全区上沿，滚到底最后一行正好露在胶囊之上。

### 4. 传输与我的

- 传输页把「下载 / 文件」切换收进页头右侧，页头更紧凑，列表整体上移。
- 「我的」页加统一页头，品牌卡压到 76pt，图标、版本、作者、邮箱一次排开。
- 任务卡、文件卡、收藏卡统一 18pt 边距，圆角收到 16–18pt，同一屏里不再三种疏密。
- 卡片描边统一 0.5pt `LHTheme line`，深色下不再有亮绿、亮蓝的彩色边框跳出来。

### 版本信息

- 版本：**3.2.0 (18)**，iOS 16.0+ / arm64
- 安装包：`FileDownloadAssistant-3.2.0-ios16.ipa` · 674 KB
- SHA-256：`86ed29a426932c3adef1ca141f6915c79aca5625666a7fb1fcdfdd19ae8b50a7`

---

## 十一、3.1.0 更新了什么

这一版参考开源项目 [文析助手 · AsterLink](https://github.com/z7786/wenxi) 的信息架构与交互（只参考布局与交互，界面用 Objective-C/UIKit 重写，没有复制它的 Dart 代码），把整个 App 的外壳重做了一遍。

### 1. 底部换成悬浮胶囊导航

| 之前 | 现在 |
| --- | --- |
| 系统 TabBar，图标 + 文字贴底 | 一条浮在内容上的胶囊，四项：**解析 / 网盘 / 传输 / 我的** |
| 选中只有变色 | 选中项是浅蓝胶囊 + 蓝色图标，点按有回弹和轻触感反馈 |
| 详情页仍占一条底栏 | 进入分享目录、搜索结果等详情页时整条淡出，把屏幕让给内容 |

再点一次当前页签会回到该页顶部；「网盘」从设置里提到了主 tab，账号、收藏、订阅一眼可达。

### 2. 解析首页按「粘贴 → 识别 → 开始」重排

- **粘贴卡**：左上「粘贴内容」，下面实时显示 `已识别 · 夸克网盘 · 提取码 a1B2`；右上「历史」一点滚到解析记录。
- **剪贴板横幅**：回到首页时用系统的模式检测判断剪贴板里有没有链接，**不读取内容**、不弹「允许粘贴」；点横幅上的「粘贴」才真正读入。
- **资源搜索卡**：聚合网盘公开分享与 GitHub 项目，原「搜索」页签收进这里，点一下全屏打开。
- **网盘收藏卡**：直接列出最近两条收藏，点进去就是分享目录，右侧「全部」跳到网盘页。
- 底部保留最近解析、作者与免责声明。

### 3. 传输页更像一个任务中心

- 顶部「下载 / 文件」分段改成浅底胶囊，选中项白底。
- 新增 **全部 / 进行中 / 已完成 / 失败** 四个筛选，带数量语义的浅蓝选中态。
- 任务卡保留进度条与右侧操作按钮，进度、速度、线程数实时刷新。

### 4. 「我的」页重做

- 顶部品牌卡：图标、名称、版本、作者收进一张圆角卡。
- 功能图标从「整块实色」改成**浅色圆角底 + 品牌色线稿**，更轻。
- 分组标题独立在卡片外，行高从 50 提到 56，分隔线从文字处开始。
- 新增 **链接识别** 分组（剪贴板开关）和 **备份与恢复**（导出 / 导入设置、收藏、解析历史；不含登录凭据）。
- 卡片统一成实色卡面，浅色模式不再有灰雾感。

### 5. 保留并沿用 3.0.0 的能力

聚合搜索、GitHub 账号、下载目录自选、迅雷分享直链优先，全部保留。

### 版本信息

- 版本：**3.1.0 (16)**，iOS 16.0+ / arm64
- 安装包：`FileDownloadAssistant-3.1.0-ios16.ipa` · 667 KB
- SHA-256：`8af2fe136b04454a081b800a46261665d2a3796d3fedddab0c744c73cb555da1`

> 文析助手以 AGPL-3.0 发布。本版只参考它的页面结构、导航形态与交互反馈，所有界面与逻辑仍为本项目原有 Objective-C 实现，未复制其源代码。

---

## 十二、3.0.0 更新了什么

这一版补上了两个入口，并把「文件存到哪」交回给你。

### 1. 搜索：网盘资源 + GitHub 项目

底部新增「搜索」页签，一块地方搜两类东西：

| 分段 | 数据来源 | 能做什么 |
| --- | --- | --- |
| 网盘资源 | yunso（聚合 Bing / Google 的公开分享索引）+ quarkres（夸克资源索引） | 按夸克 / 阿里 / 百度 / 迅雷 / UC 等平台筛选；点结果直接进分享目录，挑文件下载；长按可复制链接或转浏览器 |
| GitHub 项目 | GitHub 官方 REST API | 按最佳匹配 / Star / 最近更新排序；看仓库简介、语言、Star、Fork、License、Topics、README；直接下载 Release 资产或源码 ZIP |

索引站对没有会话的请求会弹人机验证，这一版会自动带一个随机 `PHPSESSID`，请求直接返回结果；两个索引并发查询、合并去重，按平台聚合度排序。

### 2. GitHub 账号进了「网盘与账号」

「设置 → 网盘与账号」的「更多平台」里新增 **GitHub** 卡片，已用你的 Personal Access Token 登录（账号 `@caz0203`）：

- 令牌在启动时用 `GET /user` 校验一次，卡片显示账号名；API 限额从匿名 60 次/小时提高到 **5000 次/小时**。
- 点卡片可以：搜索开源项目、更新账号信息、更换访问令牌、退出登录。
- 填新令牌时会先校验，401 会直接提示「令牌无效或已过期」，不会把坏令牌存下来。
- 令牌只存本机（NSUserDefaults，随 App 沙盒），不上传任何服务器。

> **注意**：安装包里内置了这枚令牌，请不要把 IPA 转发给别人。万一泄露，到 GitHub → Settings → Developer settings → Personal access tokens 撤销即可；App 里也能随时更换或退出。

### 3. 下载目录可以自己选

「设置 → 数据 → 下载目录」现在是一个独立页面：

| 能力 | 说明 |
| --- | --- |
| 系统文件夹 | 用系统「文件」选择器挑 iCloud Drive、「我的 iPhone」或外接存储里的任意文件夹；保存安全作用域书签，重启后仍然可写 |
| 应用内目录 | 默认 `Documents/下载`，可改成任意子目录，支持多层（如 `电影/2026`，最多 4 层） |
| 可用空间 | 实时显示目标目录所在卷的剩余空间 |
| 恢复默认 | 一键回到应用内 `Documents/下载`，不会删除已下载文件 |
| 失效回退 | 系统文件夹被删除或授权失效时，自动回到应用内目录并提示，不会让下载全盘失败 |

选择文件夹时会先写一个临时文件做可写性探测，只读位置（例如某些云盘根目录）会直接拒绝并说明原因。目录改动只影响新的下载任务，正在下载和已完成的文件保持原位。

### 版本信息

- 版本：**3.0.0 (15)**，iOS 16.0+ / arm64
- 安装包：`FileDownloadAssistant-3.0.0-ios16.ipa` · 640 KB
- SHA-256：`4a2e25ecec8a3030f8239ea992d8e02905576cc81fe0503aa28afd16bdacf927`

---

## 十三、2.9.3 更新了什么

**先确认一件事：你截图里的「迅雷转存失败：请求参数错误」这句话，只存在于 2.9.0 的包里。** 2.9.1 起这句文案已经换成「服务端返回：…」。也就是说，手机上跑的还是 2.9.0，2.9.1 / 2.9.2 的修复没有真正生效过。装完这版请在「设置 → 关于」确认显示 **2.9.3 (14)**。

### 2.9.0 为什么会报「请求参数错误」

对着迅雷分享页脚本 `pages/s/_id/index` 的 `onAppSaveData`、以及开源安卓应用 YunGet 的 `XunleiApi.restore()` 逐字比对，2.9.0 的转存请求有三处和官方不一致：

| 字段 | 2.9.0 发的 | 官方 / YunGet 实际发的 |
| --- | --- | --- |
| `parent_id` | `""` | 目标目录的真实 id；官方网页默认值是空串，但空串在部分账号上被判非法 |
| `pass_code_token` | 没有提取码也塞一个 `""` | 没有提取码时**整个字段不出现**，空串会被判参数错误 |
| `params` | 2.9.2 额外塞了 `{"origin":…}` 对象 | 官方只在 URL 带 `origin` 查询参数时才带，平时不带 |

三处叠加，服务端连参数都没接住，直接回「请求参数错误」——所以刷新登录态、重新登录当然没用。

### 现在的做法（按开源实现重写）

1. **先试分享直链**：`GET /drive/v1/share/file_info?...&usage=CONSUME`。文档类分享（txt / pdf / docx）匿名就能拿到 `web_content_link`，一个请求直接下，完全不碰你的网盘。
2. **归档 / 安装包再转存**：在「我的网盘」建一个固定目录 `文件下载助手`，把文件转进去，而不是丢在根目录。请求体严格按官方：`parent_id=该目录 id`、`ancestor_ids: []`、`file_ids: [分享文件 id]`、`specify_parent_id: true`；没有提取码就不带 `pass_code_token`，也不带 `params`。
3. **直接读映射拿新 id**：转存响应里 `params.trace_file_ids` 是「JSON 字符串」，形如 `{"分享文件id":"转存后新id"}`。拿到新 id 就不再靠猜文件名。
4. **取直链**：`GET /drive/v1/files/{id}?_magic=2021&usage=PLAY&...`，读 `links["application/octet-stream"].url`；老接口 `usage=CONSUME` 的 `web_content_link` 作为备选。
5. 任务异步时轮询 `GET /drive/v1/tasks/{id}?type=share`（`type=share` 是官方参数，之前漏了），完成后再回临时目录按「同名 + 同大小 + 最新」确认。

参数仍然保留 4 组自动兜底（临时目录 → 显式空 token → 根目录空串 → `params` 字符串），一组被拒就换下一组，全部在后台完成，你只点一次。

### 参考的开源实现

| 项目 | 用到的部分 |
| --- | --- |
| `jiayuxuan123/YunGet`（Android，支持迅雷分享直下） | 临时目录转存、`trace_file_ids` 映射、`files/{id}?usage=PLAY` 取链 |
| `GopeedLab` 迅雷扩展 | 先 `share/file_info` 再回退转存；`parent_id` 用空串、`ancestor_ids` 恒为 `[]` |
| `fn-seekbox` `backend/pansou/cloud/xunlei.go` | `phase` / `partial_failed` 判任务终态 |
| 迅雷分享页 `pages/s/_id/index` | `onAppSaveData` 的真实请求体、`restore_status` 终态 |

### 全部网盘自检（这一轮）

| 平台 | 检查点 | 结果 |
| --- | --- | --- |
| 迅雷 | 直链优先、临时目录转存、trace 映射、PLAY 取链、任务 `type=share` | 重写 |
| 夸克 / UC | 任务终态、同名判定 | 无回归 |
| 百度 / 天翼 | 直链失败提示分流 | 无回归 |
| 移动 | 分页推进 | 无回归 |
| 阿里 / 123 | 取链 | 无回归 |
| 115 / 微云 / 华为 / 小米 / PikPak / 蓝奏 / 微盘 / Google Drive | 登录后浏览器兜底 | 无回归 |

## 十四、2.9.1 更新了什么

> 这一版的部分结论已被 2.9.3 修正：`parent_id` 不再用空串，完成确认也改成在专用目录里找；保留此节仅作排查记录。

**迅雷转存不再「一直转存超时」，也不再拿业务错误反复要求重新登录。**

### 根因：任务状态读错了字段

迅雷 `GET /drive/v1/tasks/{taskId}` 返回的是任务对象本身，完成状态在 `phase`：

```json
{"id":"...","phase":"PHASE_TYPE_COMPLETE","params":{"partial_failed":false}}
```

2.9.0 只读 `restore_status` / `phase_type` / `status`，没有读 `phase`。转存其实已经完成，轮询却一直判不出来，40 次后报「迅雷转存超时」。刷新登录态、重新登录都不会改变结果——登录本来就没问题，是完成判定错了。

### 修法

| 改动 | 说明 |
| --- | --- |
| 状态解析 | 同时认 `phase` / `restore_status` / `phase_type` / `task_status`，并递归拆 `data`、`task`、`result`、`params` 多层包装 |
| 完成收尾 | 官方任务完成响应不带 `trace_file_ids`。完成后回个人网盘根目录，按「同名（兼容 `(1)` 后缀）+ 同大小 + 最新修改」找到转存文件，再取 `files/{id}?usage=CONSUME` |
| 子目录转存 | 浏览时记录分享内目录链，转存时带 `ancestor_ids`；子文件夹里的文件不再因为缺祖先目录而一直不完成 |
| 失败识别 | `params.partial_failed`、`PHASE_TYPE_ERROR` 直接给出失败原因；不再一律翻译成「需要登录」 |
| 轮询时长 | 40 次 × 1.1 秒改为 90 次（前 15 次 0.8 秒，之后 1.4 秒），给大文件留足转存时间 |
| 404 快速失败 | 任务号或转存文件 ID 无效时不再空转到超时，立刻按名字确认 |
| 提示分流 | 只有 401 / 登录态 / 令牌错误才显示「刷新登录态 / 重新登录」；转存超时、空间不足、直链没生成改为「重试 / 浏览器打开」 |
| 令牌缺失 | 接口报「没有可用的登录令牌」时也先静默补抓一次（2.9.0 是直接弹登录）；补抓仍拿不到才提示去登录 |
| 业务错误识别 | 错误文案里带「空间不足 / 会员 / 分享方限制 / 转存超时」时，即使同时出现 401、403 也按业务错误处理，不再把用户推去重登 |

### 全部网盘自检（这一轮）

| 平台 | 检查点 | 结果 |
| --- | --- | --- |
| 迅雷 | 转存任务状态、完成确认、子目录 `ancestor_ids` | 修复 |
| 夸克 / UC | 任务 `status=2` 且没有 `save_as` 时不再空转 13 次；`share_fid_token` 兼容 `fid_token` | 修复 |
| 百度 | 无直链时不再提示「Cookie 过期」，避免误导去重登 | 文案修正 |
| 天翼 | 无直链时不再写成「登录态失效」 | 文案修正 |
| 移动 | 分页改为按页号推进，跨页重复条目不再反复请求同一段 | 修复潜在死循环 |
| 阿里 / 123 | 分页、取链复查 | 无回归 |
| 全部已登录平台 | 点下载遇到 401 或「没有可用的登录令牌」时自动补抓一次再重试；批量下载前统一刷新凭据 | 统一 |

参考实现：[gopeed-extension-xunlei](https://github.com/cybdarlnig-png/gopeed-extension-xunlei)、[fn-seekbox `xunlei.go`](https://github.com/kidoneself/fn-seekbox/blob/main/backend/pansou/cloud/xunlei.go)（`phase` + `partial_failed` 判定）、迅雷网页 `utils-initial...js` 的 `checkRestoreStatus`（读任务对象 `phase`）。

## 十五、2.9.0 更新了什么

**登录过的网盘，点下载就直接下；迅雷不再拿「去登录」挡人。**

### 问题出在哪

迅雷分享里的普通文件不给直链，要先 `share/restore` 转存到本人网盘，这一步必须带 OAuth `Authorization`。网页登录时这个 token 只在页面请求头里，Cookie 里不一定有；只要保存凭据的那几秒没抓到，后面点下载就会被判成「未登录」，让人再去登一次——明明账号还登着。

还有一类更常见的情况：分享页是登录前打开的，会话里的 `Cookie` 是旧的；之后去设置里登录，回来点下载，请求仍然带着空 Cookie。

### 修法

| 改动 | 说明 |
| --- | --- |
| 凭据自愈 | 点下载发现没有 Bearer 时，先读共享 `WKWebsiteDataStore` 的 Cookie；还是没有，就在屏幕外开一个 4pt 的 `WKWebView` 回网盘首页，等页面自己发一次 API，把请求头里的 `Authorization` 抄回来。全程不弹登录页 |
| 401 重试 | 转存返回 401/403（token 过期）时，强制重抓一次凭据再重试，不直接把「需要登录」抛给用户 |
| 会话刷新 | 每次进目录、点下载前重读一次本机凭据，把会话里的旧 Cookie 换掉；中途登录也能立刻生效 |
| 提示分流 | 取链失败时先看 `isLoggedIn`：已登录就显示「取链失败 / 刷新登录态」，只有真没登录才显示「需要登录 / 去登录」 |
| 抓取加强 | 登录后最多再等 3 次（1.1s / 1.6s / 2.1s）抓 `Authorization`；Cookie 里的 `authorization` / JWT 形状的值都能当 Bearer 用 |
| Cookie 排序 | 拼 Cookie header 时把 `authorization`、`pan_auth`、`__puus`、`SEID` 这些鉴权项排在最前，避免 6000 字符截断刚好切掉 token |

### 全部 16 个平台自检

| 平台 | 登录态怎么带 | 结论 |
| --- | --- | --- |
| 阿里 | Cookie + share_token | 正常，会话自动刷新 |
| 百度 | Cookie | 正常；dlink 仍受会员策略限制 |
| 夸克 | Cookie `__puus` | 正常，会话自动刷新 |
| UC | Cookie | 正常 |
| 123 | 匿名签名 | 无需登录 |
| 天翼 | Cookie | 正常 |
| 移动 | 匿名 + App 授权 | 网页登录拿不到直链，提示改用内置浏览器（原本如此） |
| 迅雷 | OAuth Bearer | 本次修复，自愈 + 401 重试 |
| 其余 8 个登录型 | 内置浏览器 | 只保存登录态，不参与解析 |

参考实现：[gopeed-extension-xunlei](https://github.com/cybdarlnig-png/gopeed-extension-xunlei)（明确要求 OAuth `Authorization`，仅 Cookie 不足以转存）、OpenList `drivers/thunder`（Bearer + captcha 刷新流程）。

## 十六、2.8 更新了什么

**网盘目录能排序了；同时把 8 个可解析平台的翻页逐个查了一遍，修掉一批会漏文件的 bug。**

### 迅雷：为什么文件夹里的文件不全

两个原因叠在一起：

1. **根目录被当成了子目录。** 迅雷的根 ID 是空字符串，浏览页初始化时兜底成了 `"0"`，根目录请求于是走了 `share/detail?parent_id=0`，拿到的只是根下的一部分。现在根 ID 原样交给各平台解释。
2. **下一页 token 只认了一个字段名。** 迅雷分享接口返回过 `next_page_token`，新版本改成 `page_token_next`；只读前者的话第二页起全部丢失。现在两个都认，并且 `pass_code_token` 同时从顶层和 `share_info` 里取，子目录请求始终带上它。

另外放宽了文件夹识别：`kind`、`type`、`file_category`、`is_dir` 任一命中都算文件夹，避免文件夹被当成文件、点进去取直链失败。

### 逐平台自检结果

| 平台 | 原问题 | 修复 |
| --- | --- | --- |
| 迅雷 | 根 ID 兜底错误、只认一个分页字段 | 根 ID 透传、双字段 token、`pass_code_token` 兜底 |
| 百度 | `page=1&num=100` 写死，超过 100 个文件只看得到第一页 | 按整页循环翻页 |
| 移动 | `bNum=1&eNum=200` 写死，超过 200 项只看得到第一页 | 用合并序号翻页，兼容 `nextPageCursor` |
| 天翼 | 用 `fileListAO.count` 判断结束，该字段可能只统计文件 | 改为「本页满 100 条就继续」 |
| 夸克 / UC | `_total` 缺失时只拉第一页 | `_total` 缺失时按整页判断 |
| 123 | `Next` 为 0 时会把第 2 页重复拉一遍 | 只在 `Next > 当前页` 时继续，并按返回页码跳转 |
| 阿里 | 2000 条硬上限 | 提到 2 万条，空页直接结束 |

分页中途某一页失败时，已经取到的条目会照常显示，并提示「只取到 N 项」，不再整页清空。

### 排序

网盘目录顶部新增一条排序栏，显示当前排序和条目统计（`n 个文件夹 · n 个文件`），点它或点导航栏的 ↕ 都能换：

- **名称**：自然序，`第 2 集` 排在 `第 10 集` 前面
- **大小** / **修改时间** / **类型**（扩展名）
- **升序 / 降序** 切换
- **文件夹始终置顶**，默认开启，可关

偏好存在 NSUserDefaults，所有网盘共用，下次进入还是上次的选择。时间字段各平台叫法不同（`updated_at` / `UpdateAt` / `lastOpTime` / `udTime` / `modified_time` …），统一折算成时间戳再比较，取不到的排到最后。

## 十七、2.7 更新了什么

**迅雷能进文件夹挑文件了，下载和文件合成一页，网盘彻底收进设置。**

### 迅雷云盘：从「只能登录」到「能解析」

迅雷分享接口即使匿名也要 `x-captcha-token`：客户端用固定 `client_id`、设备号和 14 轮盐链 MD5 在本地算签名，再向 `xluser-ssl.xunlei.com/v1/shield/captcha/init` 换短时令牌。列目录走 `GET /drive/v1/share`（根）和 `/share/detail`（子目录），分页用 `next_page_token`（2.8 起同时兼容 `page_token_next`），提取码走 `pass_code`。

分享里的普通文件不给直链（`share/file_info` 的 `web_content_link` 常为空），所以取链分两步：`POST /share/restore` 转存到本人云盘根目录 → 轮询 `/tasks/{id}` 等 `RESTORE_COMPLETE` → `GET /files/{id}?usage=CONSUME` 读 `web_content_link`。转存必须带登录态：登录页注入了 fetch / XHR hook，把页面请求头里的 `Authorization` 抄一份存进凭据，Cookie 里的 `pan_auth` 作兜底。

协议参考 [gopeed-extension-xunlei](https://github.com/cybdarlnig-png/gopeed-extension-xunlei) 与 OpenList `drivers/thunder`。签名常量随网页版本可能变化，失效时会明确提示重新登录，不会静默失败。

### UC 网盘：修掉一个藏了很久的域名错误

`drive.uc.cn` 只是 SPA 前端，业务接口用同路径会返回 `index.html`，JSON 解析自然失败。2.7 把 token / detail / save / task / file download 全部改到 `pc-api.uc.cn`，Referer 仍用 `drive.uc.cn`。夸克的接口 host 也统一到 `drive-pc.quark.cn`。

### 其它平台自检

| 平台 | 结论 |
| --- | --- |
| 阿里云盘 | share_token → 列目录 → `get_share_link_download_url`，正常 |
| 百度网盘 | `shorturlinit` / `share/list` 正常；`dlink` 仍受会员策略限制，失败提示不变 |
| 夸克 | host 统一 `drive-pc.quark.cn`；匿名直链已关闭，走转存 |
| 123 云盘 | 签名与直链流程正常 |
| 天翼 | `getShareInfoByCodeV2` → `listShareDir` → `getFileDownloadUrl`，正常 |
| 移动 | AES-128-CBC + `mcloud-sign`，正常；直链受 App 授权限制 |
| 迅雷 | 2.7 新增，见上 |

### 传输页：下载 + 文件合成一页

底部从 5 个页签减到 3 个：**首页 / 传输 / 设置**。传输页顶部一个分段胶囊，「下载」是任务列表（速度、线程、进度），「文件」是已下载文件（预览、分享、删除）。两个子页常驻，切换不重建，下载完成的通知两边同时刷新。

### 网盘收进设置

「网盘」不再占底部页签。设置第二组「网盘与账号」显示 `n/16 已登录 · n 项收藏`，点进去 push 账号面板 + 收藏 / 订阅，返回按钮回设置。收藏 / 订阅的通知、目录直达逻辑不变。

## 十八、2.6 更新了什么

**2.5 建了板块，2.6 把平台铺开：网盘账号从 7 个到 16 个。**

2.5 在底部加了第 5 个页签「网盘」：账号网格、收藏、订阅都收进这一页，设置里只留一个入口（2.7 起这一页并入设置，底部只保留首页 / 传输 / 设置）。2.6 扩平台，分成两组：

| 分组 | 平台 | 能力 |
| --- | --- | --- |
| 可解析下载（7） | 阿里云盘、百度网盘、夸克网盘、UC 网盘、123 云盘、天翼云盘、移动云盘 | 列分享目录、进子文件夹、单文件直链 |
| 登录型（9） | 115 网盘、迅雷云盘、腾讯微云、华为云空间、小米云盘、PikPak、蓝奏云、新浪微盘、Google Drive | 官方网页登录；分享页在内置浏览器打开直下 / 嗅探 |

> 2.7 起迅雷云盘补上了解析器，移入「可解析」组，分组变成 8 + 8。

登录型平台不写解析器，不是偷懒：115 的分享直链从 2026-09 起改成 m115 加密载荷，迅雷要验证码 token，微云、华为、小米、PikPak 的直链接口各自要客户端签名或额外参数，而且还在变。这些用网页登录拿不到稳定直链，硬做只会变成一个点了没反应的按钮。所以这一组只做「登录态 + 浏览器」：账号存下来，分享页在 App 内打开，页面自己的下载按钮和嗅探都能用。

**账号区改成两段。**

| 区域 | 布局 | 说明 |
| --- | --- | --- |
| 可解析下载 | 两列大卡 72pt | 平台名、昵称、登录态绿点；点卡片登录 / 换号 / 退出 |
| 更多平台 | 三列小卡 64pt | 图标 + 名称 + 已登录 / 未登录；点一下进官方登录页 |
| 计数 | 标题右侧 | 「n / 16 已登录」，随登录态实时刷新 |

「更多平台」只保存登录态；收藏 / 订阅仍只对上方 7 个可解析平台生效。

**凭据字段按各平台网页的登录 Cookie / localStorage 配置**：115 认 `UID / CID / SEID / KID`，迅雷认 `pan_auth`，微云认 `p_skey / skey`，华为认 `sessionid / userid`，小米认 `serviceToken / cUserId`，PikPak 认 localStorage 里的 `access_token`，蓝奏认 `phpdisk_info`，微盘认微博的 `SUB / SUBP`，Google Drive 认 `SID / SSID / HSID / SAPISID`。登录页共享 `WKWebsiteDataStore`，页面加载 + 2 秒轮询，命中即保存并返回。

**顺带修的**：`vdisk.weibo.com` 以前会被当成微博短视频，现在先判微盘；新平台的分享域名都进了网盘识别表，粘链接会走「浏览器嗅探」而不是普通网页。

## 十九、2.4 的七个网盘

**网盘账号从 4 个扩到 7 个，登录页也换成了和 App 一致的样子。**

新增 **UC 网盘、天翼云盘、中国移动云盘**。加上原有的阿里、百度、夸克、123 共 7 个；当时设置页分成两组：常用四个 + 更多三个（2.5 起已收进底部「网盘」页）。

| 平台 | 列目录 | 单文件直链 | 登录 |
| --- | --- | --- | --- |
| 阿里云盘 | ✅ | ✅ | 可选（匿名分享可下） |
| 百度网盘 | ✅ | ⚠️ 受会员策略限制 | 建议登录 |
| 夸克网盘 | ✅ | ✅ 转存后取链 | 需要 |
| UC 网盘 | ✅ | ✅ 转存后取链 | 需要 |
| 123 云盘 | ✅ | ✅ | 可选 |
| 天翼云盘 | ✅ | ✅ | 可选（大文件更稳） |
| 移动云盘 | ✅ | ⚠️ 需官方 App 授权 | 可选 |

三个新平台的实现参考：

- **UC 网盘**：和夸克同一套云盘后端，`pr=UCBrowser`，分享 token / 目录 / 转存 / 取链的流程一致。网页前端在 `drive.uc.cn`，业务接口实际是 `pc-api.uc.cn`（2.7 修正了早期误用前端域名导致接口返回 HTML 的问题）。参考 [MarcoTV](https://github.com/Pilipala9919/MarcoMovie) 的 `NetdiskShareResolver.swift` 与 OpenList 的 `quark_uc` 驱动。
- **天翼云盘**：`getShareInfoByCodeV2` 换 shareId → `listShareDir` 列目录 → `getFileDownloadUrl` 取直链，分享可匿名浏览。参考 [OpenList](https://github.com/OpenListTeam/OpenList) `189`、[bookhunter](https://github.com/bookstairs/bookhunter) 的 `telecom/share.go` 与 MoonTVPlus 的 `tianyi.client.ts`。
- **移动云盘**：`getOutLinkInfoV6` 列目录、`dlFromOutLinkV3` 取直链；请求体是 AES-128-CBC（随机 IV 前置 + base64），响应可能是 gzip，按开源实现补齐了加密与签名。参考 OpenList `139` 与 [YunX](https://github.com/CYQawa/YunX) 的 `C139Api.kt`。直链接口只认 App 授权，失败时会明确提示改用内置浏览器。

**登录页 UI 统一。** 以前是系统导航栏 + 全宽 WebView，现在和首页 / 设置页同一套液态玻璃：

| 位置 | 现在的样子 |
| --- | --- |
| 顶部 | 浮动玻璃条：圆形关闭、平台品牌徽标、平台名 + 「官方登录页 · 凭据只存本机」、桌面版胶囊 |
| 网页 | 22pt 圆角卡片，1px 高光描边 + 投影；进度条改用平台品牌色 |
| 底部 | 玻璃状态条：锁图标 + 状态文案 + 状态点 + 「仅本机保存」，登录成功整条变绿 |
| 背景 | 主题底 + 右上角品牌色光晕，深浅色都适配 |

登录逻辑保持不变：`WKWebView` 共享 `defaultDataStore`，页面加载 + 2 秒轮询抓 Cookie 与 localStorage，命中关键字段自动保存并返回；重新登录仍会先清网页会话。

## 二十、2.3 的网页登录

**网盘账号不用再粘 Cookie 了。** 点一下平台名，App 内直接打开官方登录页：扫码、手机号验证码、账号密码，和你在浏览器里登录自己的网盘完全一样；登录完成自动收下凭据并回到设置页，昵称直接显示在那一行。

参考 [OpenList](https://github.com/OpenListTeam/OpenList) 各驱动对凭据字段的约定（夸克 `__pus` / `__puus`、百度 `BDUSS`、123 `authorToken`、阿里 `token`），以及 iOS 上 `WKHTTPCookieStore` 的标准做法：

| 环节 | 做法 |
| --- | --- |
| 登录页 | 内嵌 `WKWebView` 打开官方登录页，共享 `defaultDataStore`；登录一次，下次打开还是已登录 |
| 扫码 | 右上「桌面版」切桌面 UA，页面直接出二维码；再切回手机版走短信 / 密码 |
| 收凭据 | 页面加载 + 2 秒轮询，`getAllCookies` 按域名收 Cookie，同时读 `localStorage` 里的 token |
| 判定 | 命中关键字段才算成功（夸克 `__puus`、百度 `BDUSS`、123 `authorToken`、阿里 `token` / `cookie2`） |
| 昵称 | 从 `userInfo` / `user_info` 等 JSON 里递归找 `nickname`、`avatar`；拿不到就显示「已登录」 |
| 存储 | 优先 Keychain（`kSecClassGenericPassword`），伪签名环境写不进时回退 NSUserDefaults |
| 退出 | 清本机凭据 + 清 `WKWebsiteDataStore` 里该平台域名的 Cookie / localStorage |
| 换账号 | 「重新登录」先清网页会话再打开，避免旧账号自动登录 |

2.3 时设置页「网盘账号」是四个条目（2.4 已扩到七个）：

| 平台 | 登录后能做什么 | 不登录 |
| --- | --- | --- |
| 阿里云盘 | 私密分享、更高限额 | 匿名分享仍可浏览下载 |
| 123 云盘 | 提高取链限额 | 匿名可浏览、可取直链 |
| 夸克 / UC | 转存后取直链 | 只能读目录 |
| 百度网盘 | 列目录、尝试 dlink | 无法浏览 |

旧的手填入口没有删：已登录时点进去会看到「手动粘贴 Cookie（旧方式）」，作为登录页被网络或验证码卡住时的兜底。

另外，解析结果页和目录页遇到「需要登录」时会直接给一个「去登录」按钮，不用自己绕回设置。

## 二十一、2.2 的网盘目录

**网盘分享现在能当文件夹用了。** 粘贴一个网盘分享链接，解析出来的是目录：可以一层层点进子文件夹，看到每个文件的大小与时间，只挑想要的那个下载；也能多选几个一次入队，不必把整个分享打包搬下来。

参考 [OpenList](https://github.com/OpenListTeam/OpenList)（Alist 的社区续作）里各网盘的驱动实现，把「建会话 → 列目录 → 取单文件直链」这套流程移植到了 iOS：

| 平台 | 列目录 | 单文件直链 | 前置条件 |
| --- | --- | --- | --- |
| 阿里云盘 | ✅ | ✅ | 匿名即可；私密分享需提取码 |
| 123 云盘 | ✅ | ✅ | 匿名即可；带提取码的分享会自动带上 |
| 夸克 / UC | ✅ | ✅ | 取直链需登录（2.3 起改为网页登录），App 自动转存后取链 |
| 百度网盘 | ✅ | ⚠️ | 需登录（2.3 起改为网页登录）；dlink 受会员策略限制，失败会提示改用嗅探 |

交互细节：

- 目录层级用导航栈表达，返回即回上一层，标题就是当前文件夹名。
- 文件行右侧一个下载箭头，点了就取直链入队；文件夹行点进去。
- 右上「选择」进多选，底部浮条显示「已选 N 个 · 总大小」，一次串行取链入队（间隔 120 ms，避免被限流）。
- 按扩展名区分图标：视频、音频、压缩包、图片、PDF、安装包。
- 结果页会显示「浏览文件夹 · 逐层选文件」入口，以及根目录前 200 项预览。
- 单文件分享（阿里常见）直接出直链，不用进目录。
- 设置页新增「网盘账号」：2.2 时是手填 Cookie，2.3 已换成官方网页登录。

## 二十二、2.1 的提速

这一版对着 [misterdownloadmanager](https://github.com/anefzaoui/misterdownloadmanager)（Rust 写的干净重实现下载器，走 IDM 那套动态分段）和 aria2 的调度思路，把「解析 → 起跑 → 稳态 → 收尾」四段分别提速：

| 环节 | 做法 | 收益 |
| --- | --- | --- |
| 解析 | 同一链接 2 分钟内重复解析直接命中结果缓存 | 再点一次「解析」不再走网络 |
| 解析后 | **预探测缓存**：结果一出来就并行探尺寸 / 分段支持 / ETag，缓存 5 分钟 | 点「下载」跳过探测与握手，直接满线程起跑 |
| 起跑 | 探测若返回 206 就让它读完后自然结束，连接回到 keep-alive 池 | 首个分片复用已建立的 TCP/TLS，省一次握手 |
| 稳态 | **首字节抢占**：1.2–3 秒拿不到首字节，新连接接管该片 | 卡在服务端队列里的请求不再占着线程空转 |
| 稳态 | **慢连接剔除**：低于同批中位数 1/4 且剩余 >1MB，断开重连换 slot | 一条烂链路不再把整池速度拉下来 |
| 稳态 | **卡死检测**：8 秒零字节，踢掉重连（已收字节保留） | 半死连接不用等 25 秒超时 |
| 稳态 | 片大小自适应：128 KB–8 MB、最多 4096 片，按线程数分摊 | 小文件也能开满 32 连接，大文件不产生过多请求 |
| 收尾 | **256 KB 合批落盘**：每条连接攒满再 pwrite | 高速时写盘 syscall 降到 1/8 |
| 安全 | 续传发 `If-Range`；校验 206 的 `Content-Range` 起点 | 远端文件变了不会拼出坏文件 |
| 容错 | 首次重试立即、之后 0.5s 起指数退避；遵守 `Retry-After` | 偶发 RST 不再白等，429 不再硬撞 |

另外，2.0 的底子都还在：

**下载引擎重写**——从「静态等分分段」换成「分片队列调度」，这是速度提升的主要来源：

| 旧（1.0） | 新（2.x） |
| --- | --- |
| 固定 N 段等分，每段一条连接跑到死 | 整文件切成小片进队列，哪条连接先完成就立刻领下一片 |
| 慢连接拖住整段，尾部长时间单线程收尾 | 慢连接只影响它手上那一片，其余连接持续满负荷 |
| 线程数写死 | 8 / 16 / 24 / 32 可选，智能加速运行中自动加线程 |
| 每个连接各自 seek + write | 单写线程 `pwrite` 按偏移直写，无锁竞争、无 seek 串扰 |
| 失败整段重下 | 单片重试（带退避），断点续传精确到片 |

配套优化：

- **会话层**：`HTTPMaximumConnectionsPerHost = 64`、`Accept-Encoding: identity`（避免 gzip 让 Range 偏移错乱）、禁用 URLCache、请求 20s 超时。
- **探测回退**：先发 `Range: bytes=0-1` 探是否支持分段；被拒（405/400/无 `Content-Length`）改用普通 GET 探长度；若请求 Range 却返回 `200`，立刻切单流下载，不空转。
- **智能加速**：跑满目标线程后每 2 秒判定一次是否仍在涨速，是则 `+4` 线程，上限 32；遇到 429 / 503 突发自动降线程并冷却，避免被限流打死。
- **看门狗**：8 秒无任何活动且无待重试连接时，重新入队，避免卡死。
- **HLS**：master playlist 自动选最高码率，6–16 并发拉分片，AES-128 解密，按序合并为可播放 `.ts`。
- **落盘**：写线程串行 + 结束时 `dispatch_sync` 排空再 `fsync`/`close`，退出即文件完整。

**界面**：整体换成液态玻璃——`UIVisualEffectView` 材质卡面 + 渐变描边（`CAShapeLayer` 遮罩）+ 上缘高光 + 按钮斜向 gloss，背景加两团径向光晕；浅色 / 深色各一套语义色，切换即时生效。导航栏、Toast、任务卡、设置分组全部同材质。

**品牌**：更名「文件下载助手」，新图标为白底 + 蓝色渐变文件夹 + 折角纸页 + 前面板立体包边，已输出 1024 及全套尺寸（20/29/40/60/76 @2x@3x）与启动图。

## 二十三、能力清单

| 模块 | 已实现 |
| --- | --- |
| 链接识别 | 自动识别直链 / 网页 / 短视频 / 网盘 / GitHub / 磁力 / 种子，粘贴即识别类型 |
| 高速下载 | 分片队列调度 + 预探测预热，1–32 连接自适应，分片级断点续传，实时速度 / 剩余时间，暂停继续 |
| 兼容降级 | 服务器不支持 Range（返回 200）时自动退化为单流下载 |
| 媒体预览 | AVPlayer 直连播放 mp4 / m3u8，可携带 Referer 与 UA；本地文件用 QuickLook |
| HLS 录制 | 解析 master playlist 选最高码率、并发下载全部分片、AES-128 解密、合并为 `.ts` |
| 网页嗅探 | 内置 WKWebView，注入 hook 拦截 XHR / fetch / `<video>` / 资源时序，抓真实媒体地址 |
| GitHub | 仓库 / 用户 / 代码搜索（分页）、近 7 / 30 天热门 Star、文件树浏览与单文件下载、点仓库名复制地址、README 渲染、Star、建仓、Release 资产、blob 链接自动转 raw |
| README | Markdown 与内嵌 HTML 交给 WebKit，按 GitHub 网页排版：徽章横排、表格、提示块、折叠块、代码块、深浅色；相对图片自动补全；点链接在卡片内浏览，不跳走 |
| 设备互联 | 同一 Wi-Fi 起局域网 HTTP 服务，电脑浏览器扫码或输入地址，互传文字、链接和文件；手机分享文件 / 文件夹 / 已下载文件，网页上传文件；附近设备 / 我的分享 / 收件箱三分段 |
| 网盘目录 | 8 个平台原生解析（阿里 / 百度 / 夸克 / UC / 123 / 天翼 / 移动 / 迅雷），完整分页、可按名称 / 大小 / 时间 / 类型排序，另有 8 个登录型平台走内置浏览器；共 16 个平台 |
| 网盘账号 | 16 个平台内嵌官方登录页（扫码 / 短信 / 密码），登录页与 App 同一套液态玻璃；自动收凭据存 Keychain，可退出与换账号 |
| 磁力 | 解析 Infohash / dn，可推送 aria2 JSON-RPC，或交给 iTorrent / 迅雷 |
| 规则系统 | 内置 7 条平台规则，JSON 可热更新（订阅地址），失效可自行改 |
| 文件管理 | 下载目录对「文件」App 可见，支持分享、删除、播放 |
| 外观 | 深色 / 浅色 / 跟随系统三档；语义化动态色 + 液态玻璃，卡片、描边、文字、图标整体切换 |
| 布局 | 背景视图统一走 Auto Layout；内容列宽度有确定解，旋转 / 分屏 / 小屏不会塌成细条 |
| 屏幕适配 | iPhone 竖屏铺满、iPad 四方向；680pt 居中内容列，宽屏不拉伸、窄屏不挤压；底栏宽屏收成 520pt 胶囊 |
| 交互 | 自绘胶囊导航、按压缩放反馈、滑动操作、长按菜单、空状态、毛玻璃 Toast |

## 二十四、安装

### 方式 A：TrollStore（推荐，永久有效）

1. 把 `FileDownloadAssistant-2.9.1-ios16.ipa` 传到设备（AirDrop / 文件 App / 局域网 URL）。
2. 用 **TrollStore** 打开该 IPA → `Install`。
3. 桌面出现「文件下载助手」即可使用。

> 包内可执行文件是 `ldid -S` 伪签名（无 entitlements），TrollStore 安装时会按自己的规则重新签名。也支持 URL Scheme 安装：
> `trollstore://install?url=<IPA 直链>`

### 方式 B：证书签名

用 Sideloadly / Esign / AltStore / 爱思助手，导入自己的 `.p12` + `.mobileprovision`，选择本 IPA 签名安装。签名工具会替换包内签名，因此不受伪签名影响；有效期取决于证书（个人开发者 7 天，企业/付费证书按证书有效期）。

**如果安装后闪退**：99% 是证书 / entitlements 问题，换签名工具重签，或改用 TrollStore。

> 从 1.x 升级可直接覆盖安装：包名未变，下载记录与设置保留。

## 二十五、使用

1. 打开 App → 首页输入框粘贴链接（点「粘贴」从剪贴板取）。
2. 输入框下方实时显示「识别为 短视频 · 抖音」这样的类型提示。
3. 想下自己网盘里的东西，先去 **「设置 → 网盘与账号」** 点平台卡片登录一次（扫码或短信都行）；之后解析分享、取直链都会自动带上登录态。
4. 点「解析链接」，结果页：
   - **浏览文件夹**：网盘分享会给出目录入口，逐层进入后点某个文件即可单独下载，或右上「选择」批量勾选；目录顶部的排序栏可切换名称 / 大小 / 修改时间 / 类型与升降序。
   - **预览**：直接播（m3u8 / mp4）。
   - **下载**：加入队列，在「传输 → 下载」看线程数、速度、进度。
   - **浏览器嗅探**：规则失效或页面需登录时，打开原网页点一次播放即可抓到真实地址。
5. 「传输」页顶部切「下载 / 文件」：下载支持全部暂停 / 继续、滑动删除；文件支持 QuickLook 预览与分享。
6. 「设置 → 外观」切换 **跟随系统 / 浅色 / 深色**，即时生效并重建界面（图标位图也换色）。
7. 「设置 → 下载引擎」调 **并发线程**（8 省电 / 16 推荐 / 24 极速 / 32 极限）与 **智能加速**。默认 16 线程 + 智能加速。

速度上限取决于服务器与线路：单流被限速的服务器，分片并发通常能提升 2–8 倍；本身不限速的直链，多分片主要作用是消除尾部慢连接，让曲线更平。

## 二十六、支持范围与已知限制（重要）

| 类型 | 状态 | 说明 |
| --- | --- | --- |
| 抖音 / 快手 / 小红书 / 微博 / 西瓜 / 梨视频 | 规则解析 | 页面结构变动会导致规则失效，App 内可更新规则或改用嗅探 |
| B 站 | 部分 | 高清流需要登录 Cookie + Referer，建议用浏览器嗅探 |
| 阿里云盘 | 原生支持 | 匿名分享可直接列目录 / 取直链；私密分享需提取码 |
| 百度网盘 | 目录 + 直链（需登录） | 网页登录后可列目录；dlink 受会员策略限制，失败会提示改用嗅探 |
| 夸克网盘 | 目录匿名 + 直链（需登录） | 目录匿名可读；取直链在设置里网页登录一次，App 自动转存后取链 |
| UC 网盘 | 目录匿名 + 直链（需登录） | 与夸克同一套后端；2.7 起业务接口走 `pc-api.uc.cn`，登录后自动转存再取链 |
| 123 云盘 | 原生支持 | 匿名列目录、取直链，带提取码的分享自动带上 |
| 天翼云盘 | 原生支持 | 匿名列目录、取直链；登录后大文件更稳 |
| 移动云盘 | 目录 + 直链（受限） | 目录可匿名浏览；直链只认官方 App 授权，失败会引导用内置浏览器 |
| 迅雷云盘 | 目录 + 直链（需登录） | 目录可匿名浏览；普通文件先转存到本人云盘根目录再取链，转存需要登录 |
| 115 / 微云 / 华为 / 小米 / PikPak / 蓝奏 / 微盘 / Google Drive | 登录 + 浏览器 | 官方网页登录可保存；直链接口要客户端签名、验证码或加密载荷，不硬做解析。分享页在内置浏览器打开，用页面下载按钮或嗅探取文件 |
| 其他网盘 | 未接 | 域名不在识别表里，用「浏览器嗅探」或先转存再取直链 |
| GitHub | 原生支持 | 匿名 API 每小时 60 次，设置里填 Token 可到 5000 次 |
| 磁力 / BT | 不做种 | App 不是 BT 客户端：推送到 aria2（NAS/电脑/路由器），或交给 iTorrent |
| 网页视频 | 通用提取 + 嗅探 | og:video、video/source 标签、JSON 中的 m3u8/mp4、XHR 拦截 |

补充说明：

- **后台下载**：iOS 对第三方 App 后台执行限制严格，切到后台约 30 秒会被挂起（App 会先申请一段后台时间并自动暂停），回前台点继续即可断点续传，已下载分片不会丢。
- **DRM 内容**：不支持，也不做任何解密绕过。
- **迅雷转存命名**：转存完成后回个人网盘根目录，按「同名 + 同大小 + 最新修改」定位文件；如果你在转存后手动改名，或根目录有大量同名同大小文件，可能定位到旧的那一份。此时到迅雷云盘确认文件名后再下即可。
- **需要登录的内容**：本 App 没有账号体系，需登录态的站点请用内置浏览器自行登录后嗅探（Cookie 存在 WebKit 内）。
- **限流**：部分 CDN 对单 IP 并发连接敏感，若出现 429 / 503，把线程降到 8–16 或关掉智能加速。

## 二十七、解析规则（可自行维护）

规则文件：`Resources/rules.json`，首次启动复制到 `Documents/rules.json`，之后优先读用户目录；设置页可填「规则订阅地址」一键更新。

```json
{
  "rules": [
    {
      "id": "douyin",
      "name": "抖音",
      "kind": "shortvideo",
      "hosts": ["v.douyin.com", "www.iesdouyin.com"],
      "follow": true,
      "headers": { "User-Agent": "Mozilla/5.0 (iPhone; …) Safari/604.1" },
      "titlePatterns": ["\"desc\"\\s*:\\s*\"([^\"]{2,200})\""],
      "mediaPatterns": [
        { "pattern": "\"url_list\"\\s*:\\s*\\[\\s*\"([^\"]+)\"", "label": "无水印", "kind": "mp4" },
        { "pattern": "\"uri\"\\s*:\\s*\"(v0[0-9a-zA-Z]+)\"",
          "template": "https://aweme.snssdk.com/aweme/v1/play/?video_id=$1&ratio=1080p",
          "label": "备用线路" }
      ],
      "note": "失效时请用浏览器嗅探"
    }
  ]
}
```

- `hosts`：域名后缀匹配；以 `re:` 开头按正则匹配。
- `follow`：先跟随 302 跳转拿最终页面（短链必须开）。
- `pattern`：正则，捕获组 1 为候选地址或模板变量。
- `template`：用 `$1 $2 …` 引用捕获组拼 URL。
- `note`：显示在结果页的提示。

## 二十八、自己构建

### Linux 交叉编译（本包就是这么来的，无需 macOS）

```bash
# 1. 取 iOS 16.5 SDK（Theos 维护，约 233 MB）
git clone --depth=1 --filter=blob:none --sparse https://github.com/theos/sdks.git
cd sdks && git sparse-checkout set iPhoneOS16.5.sdk && cd ..

# 2. 依赖：clang(>=15) + lld + zip；签名用 ldid（可选）
#    ldid: git clone https://github.com/ProcursusTeam/ldid && make CXX=g++

# 3. 重新生成图标（可选，改配色就改这里）
python3 scripts/make_icon.py

# 4. 编译
SDK=$PWD/sdks/iPhoneOS16.5.sdk ./scripts/build_linux.sh
# 产物：FileDownloadAssistant-3.2.0-ios16.ipa
```

> **内置账号（可选）**：仓库里 `LHSecrets.h` 的默认 GitHub Token 是空字符串，
> 想让自己构建的包开箱就带账号，在同目录新建 `Sources/LHSecrets.local.h`，写一行
> `#define LH_GITHUB_TOKEN_DEFAULT @"ghp_xxx"` 即可。该文件已被 `.gitignore` 忽略，
> 不会被提交；不建也不影响，App 内「网盘与账号 → GitHub」手动填 Token 一样能用。

### macOS / Xcode

```bash
brew install xcodegen
xcodegen generate
open ShiLian.xcodeproj   # 选自己的 Team 直接 Run 真机
```

### GitHub Actions

推送到 `main` 或打 `v*` tag，`.github/workflows/build.yml` 会在 macOS runner 上构建未签名 IPA 并上传（tag 时自动挂到 Release）。

## 二十九、目录结构

```
ShiLian/
├── Sources/
│   ├── LHCore.h/.m            # 模型 / 工具 / 主题 / 液态玻璃组件 / 链接识别
│   ├── LHData.m               # 设置存储 / HTTP / 规则引擎
│   ├── LHDownload.h/.m        # 下载模型、会话、进度与速度上报
│   ├── LHDownloadInternal.h   # 内部类型：分片连接、任务作业、写盘器
│   ├── LHDownloadEngine.m     # 分片队列调度 / 自适应线程 / 探测回退 / 续传
│   ├── LHDownloadHLS.m        # HLS 解析、并发分片、AES-128 解密、合并
│   ├── LHFileWriter.m         # pwrite 偏移直写（串行队列 + fsync）
│   ├── LHPanKit.h/.m          # 网盘适配层：8 个可解析平台（列目录 + 单文件直链）
│   ├── LHPanBrowser.m         # 网盘目录浏览器（逐层进入 / 排序 / 多选下载）
│   ├── LHPanLogin.h/.m        # 网盘账号网页登录（16 平台 + GitHub Token + WKWebView + Keychain 凭据）
│   ├── LHPanCenter.h/.m       # 网盘板块：账号网格 + GitHub 账号 + 收藏 / 订阅
│   ├── LHSearchKit.h/.m       # 聚合搜索：yunso / quarkres 网盘索引 + GitHub REST API
│   ├── LHGithubPro.h/.m       # GitHub 增强接口：分页搜索 / 文件树 / 分支 / Star / 建仓 / 用户
│   ├── LHGithubUI.h/.m        # GitHub 社区界面：首页 / 文件浏览 / 用户页 / 新建仓库
│   ├── LHMarkdownHTML.h/.m    # Markdown + 内嵌 HTML → GitHub 风格网页（纯 Foundation）
│   ├── LHReadme.h/.m          # WKWebView 容器：高度回传、链接拦截、卡片内浏览
│   ├── LHLinkServer.h/.m      # 设备互联：局域网 HTTP 服务 / 收件箱 / 分享列表
│   ├── LHLinkUI.h/.m          # 设备互联页：开关 / 二维码 / 扫码 / 分享 / 收件箱
│   ├── LHTrending.h/.m        # 资源页热门：网盘推荐卡片墙 / GitHub 近 7・30 天热门
│   ├── LHUIDiscover.m         # 搜索页 + GitHub 项目详情（README 渲染 / 文件入口 / Star / Release）
│   ├── LHDownloadPath.h/.m    # 下载目录：系统文件夹书签 + 应用内子目录
│   ├── LHGlassTabBar.h/.m     # 悬浮胶囊页签（选中胶囊 / 详情页自动收起）
│   ├── LHServices.h/.m        # GitHub / 阿里云盘 / aria2 / 统一解析入口
│   ├── LHUI.h/.m              # 界面基座、玻璃卡面、主题组件
│   ├── LHUIHome.m             # 首页（品牌头 + 作者行）+ 解析结果页
│   ├── LHUIList.m             # 传输页（下载 + 文件分段）
│   ├── LHUISettings.m         # 设置页（品牌头 / 下载引擎 / 下载目录 / 网盘账号 / 关于）
│   ├── LHBrowser.m            # 嗅探浏览器 + 播放器
│   ├── LHSecrets.h            # 私有配置入口（Token 默认空，本机可覆盖）
│   ├── LHAppDelegate.m        # 入口 / 深链
│   └── main.m
├── Resources/
│   ├── Info.plist             # iOS 16+，深链 magnet:// / filedl://，文件类型 .torrent
│   ├── rules.json             # 内置解析规则
│   └── icons/                 # 新图标 1024 + 全套尺寸 + 启动图
├── scripts/build_linux.sh     # Linux 交叉编译 + ldid + 打包
├── scripts/make_icon.py       # 图标生成器（Pillow + numpy，3× 超采样）
├── project.yml                # XcodeGen 配置
└── .github/workflows/build.yml
```

## 三十、参考的开源项目

思路与实现参考了这些项目（未直接链接其二进制，App 内不含任何第三方代码）：

- [OpenList](https://github.com/OpenListTeam/OpenList) — 网盘层的参照：2.2 的「分享 token → 目录分页 → 单文件直链」流程与 123 请求签名照其 `123_share` 移植；2.3 的登录凭据字段（`__puus` / `BDUSS` / `authorToken` / `token`）依其各驱动整理；2.4 的 189 / 139 / quark_uc 协议对照 `189`、`139`、`quark_uc`
- [MarcoTV](https://github.com/Pilipala9919/MarcoMovie) — iOS 端网盘分享解析（`NetdiskShareResolver.swift`），UC 网盘的域名与 `pr=UCBrowser` 参数依此确认
- [bookhunter](https://github.com/bookstairs/bookhunter) — 天翼云盘分享的 `getShareInfoByCode` / `listShareDir` / `getFileDownloadUrl` 流程参考其 `telecom/share.go`
- [YunX](https://github.com/CYQawa/YunX) — 移动云盘 139 的 AES-CBC 加解密、`getOutLinkInfoV6` 与 `dlFromOutLinkV3` 字段参考其 `C139Api.kt`
- [MoonTVPlus](https://github.com/mtvpls/MoonTVPlus) — 天翼云盘分享页解析与候选参数重试策略参考其 `tianyi.client.ts`
- [gopeed-extension-xunlei](https://github.com/cybdarlnig-png/gopeed-extension-xunlei) — 迅雷云盘分享协议：captcha 盐链签名、`share` / `share/detail` 分页、`share/restore` 转存与 `files/{id}?usage=CONSUME` 直链，2.7 的 `LHPanXunlei` 依此整理
- [fn-seekbox](https://github.com/kidoneself/fn-seekbox) — `backend/pansou/cloud/xunlei.go`：`GET /tasks/{id}` 读 `phase`、`params.partial_failed`，以及 `share/restore` 的 `ancestor_ids` 语义；2.9.1 的完成判定与子目录转存对照此实现
- 迅雷网页 `utils-initial...js` — `checkRestoreStatus` 直接返回任务对象并按 `phase` 判完成，是 2.9.1 修正字段名的一手依据
- [115driver](https://github.com/SheltonZhu/115driver) — 115 的 `share/snap`、`share/download` 协议与 m115 加密改动，是 2.6 把它归到「登录 + 浏览器」而不是硬解析的依据
- [YunX](https://github.com/CYQawa/YunX) — 蓝奏云 `ajaxm.php` 的 `sign / websignkey` 参数链路与个人盘登录字段，对照后确认网页登录拿不到稳定直链
- [misterdownloadmanager](https://github.com/anefzaoui/misterdownloadmanager) — 2.1 的主要参照：动态分段、首字节抢占（preempt）、慢连接剔除（shed_slow）、256 KB 收包合批、`If-Range` 续传校验
- [aria2](https://github.com/aria2/aria2) — 分片队列 / Range 并发 / 断点续传策略的主要参照，也是磁力推送目标
- [Motrix](https://github.com/agalwood/Motrix) — 多连接调度与限速交互
- [yt-dlp](https://github.com/yt-dlp/yt-dlp) — extractor / 规则化解析的模型
- [cobalt](https://github.com/imputnet/cobalt) — 统一的媒体解析服务抽象
- [ZLGithubClient](https://github.com/ExistOrLive/GithubClient) — 3.3 的 GitHub 社区参照：仓库 / 用户 / 代码搜索、我的仓库与 Star 列表、star / unstar 的接口组合
- [SwiftyGitClient](https://github.com/buptwsg/SwiftyGitClient) — 分页只读响应头 `Link` 的 `rel="next"`，不自己拼 `page`；User-Agent 必填
- [SwiftHub](https://github.com/khoren93/SwiftHub) — 按语言筛选与文件查看器的取舍，README 富文本渲染的交互参照
- [z7786/wenxi](https://github.com/z7786/wenxi) — 文析助手（AsterLink）：3.1 的悬浮胶囊导航、解析首页卡片结构、传输筛选与「我的」分组参考其布局与交互，未复制代码
- [fish2018/pansou](https://github.com/fish2018/pansou) — 网盘搜索插件 `plugin/yunso`、`plugin/quarkres` 的请求参数与 HTML / JSON 解析规则，3.0 的聚合搜索依此整理
- [iTorrent](https://github.com/XITRIX/iTorrent) — iOS 端 BT 客户端，磁力交接目标
- [VLC for iOS](https://code.videolan.org/videolan/vlc-ios) / [KSPlayer](https://github.com/kingslay/KSPlayer) — 播放器交互参考
- [Alist](https://github.com/AlistGo/alist) — 多网盘目录抽象
- [TrollStore](https://github.com/opa334/TrollStore) — 安装与签名机制
- [theos/sdks](https://github.com/theos/sdks) — iPhoneOS 16.5 SDK
- [ldid](https://github.com/ProcursusTeam/ldid) — 伪签名
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) — 工程生成

## 三十一、免责声明

本 App 仅提供通用链接解析与下载能力，**不内置、不提供任何受版权保护的内容源**，不绕过付费墙或 DRM。

请仅下载你有权获取的内容，并遵守所在地区法律及各平台服务条款。因使用本工具产生的一切后果由使用者自行承担。

---

作者：**小帅** · 57844458@qq.com
