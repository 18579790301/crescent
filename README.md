# 弦月 Crescent · iOS 音乐播放器

一个只用 SwiftUI 写的 iPhone 音乐 App。做三件事：听普通音乐（在线音源）、听古典、把喜欢的歌收进自己的歌单。**没有下载功能**，所有声音都是在线流播 + 边听边缓存。

- 最低系统：iOS 16.0（iPhone 12 / iOS 16.4 直接可用）
- 包体：约 12–16 MB（不内置任何音频，只有一个图标和一份 48 首的古典曲目清单）
- 依赖：零第三方库

---

## 目录

```
Crescent/
├─ App/                          Xcode 工程（由 XcodeGen 从 project.yml 生成）
│  ├─ project.yml                工程定义
│  └─ Crescent/
│     ├─ CrescentApp.swift       入口
│     ├─ Theme.swift             配色、卡片、封面、通用组件
│     ├─ Models.swift            数据模型
│     ├─ Net/Net.swift           三家音源接口 + 换源解析
│     ├─ Player/AudioCache.swift 音频缓存与清理
│     ├─ Player/PlayerEngine.swift 播放器（队列 / 随机 / 循环 / 锁屏）
│     ├─ Store/Library.swift     歌单、收藏、最近在听（存 Documents）
│     ├─ Views/...               发现 / 搜索 / 古典 / 歌单 / 我的 / 播放页
│     ├─ Resources/classical.json 古典曲目清单
│     └─ Assets.xcassets         图标（已切齐 iOS 全套尺寸，无 alpha）
├─ .github/workflows/build.yml   云端编译，产出未签名 IPA
├─ _design/                      设计稿（HTML 源 + 出图）
└─ README.md
```

---

## 一、接口实测结论（2026-12-25 在你本机网络上跑过）

| 能力 | 结果 | 说明 |
|---|---|---|
| 酷我 搜索 | ✅ | `七里香` 返回 450 条 |
| 酷我 榜单 | ✅ | 热歌榜 `16` / 新歌榜 `17` / 飙升榜 `93`，**免登录** |
| 酷我 播放直链 | ✅ | `audio/mpeg`，实测 4.43 MB 可完整取流 |
| 网易云 搜索 | ✅ | 正常返回 |
| 网易云 播放 | ❌ | `outer/url` 现在返回的是网页，不是音频 |
| 酷狗 搜索 | ✅ | 主域名 SSL 不通，改用 `mobileservice.kugou.com` |
| 酷狗 播放 | ❌ | `play/getdata` 报 30020（需要授权） |
| archive.org / Musopen | ❌ | 你的网络到不了，已放弃这条古典源 |

**所以架构是这样定的**：全程用酷我出声。网易云和酷狗只负责把歌搜出来给你看，点播时如果它自己播不了，程序自动拿「歌名 + 歌手」回酷我找同一首来播 —— 这就是播放页那个「换源」按钮背后的逻辑，只是它大部分时候自动完成了。

古典那边同理：曲目清单存在本地（48 首，作曲家 + 曲名 + 检索提示），点播时用提示词去酷我精确检索。

---

## 二、出 IPA：把工程推到 GitHub，让云端 Mac 编译

你不需要 Mac。GitHub 的 `macos-14` 机器免费给我们用（公开仓库不扣额度）。

### 1. 建仓库
1. 打开 https://github.com/new
2. Repository name 填 `crescent`，选 **Public**，不要勾任何初始化文件
3. 点 Create repository

### 2. 把本地目录推上去

在 `C:\Users\Administrator\Desktop\Crescent` 这个目录里打开 PowerShell，逐行执行（把 `你的用户名` 换成 GitHub 用户名）：

```powershell
cd C:\Users\Administrator\Desktop\Crescent
git init
git add .
git commit -m "first build"
git branch -M main
git remote add origin https://github.com/你的用户名/crescent.git
git push -u origin main
```

第一次 push 会弹浏览器让你登录 GitHub，按提示授权即可。

### 3. 等云端编译
1. 打开仓库页面 → 顶部 **Actions** 标签
2. 会看到一条 `Build unsigned IPA` 正在跑（黄点 → 绿勾，大约 5–8 分钟）
3. 点进去，页面底部 **Artifacts** 里下载 `Crescent-unsigned-ipa.zip`
4. 解压得到 `Crescent-unsigned.ipa`

**这一步失败怎么办**：点开红色那一步，把报错文本发我，我改工程。

### 4. 以后重新出包
改完代码 push 一次就会自动重编，不用再点任何按钮。

---

## 三、装到 iPhone 12（用你自己的签名渠道）

拿到 `Crescent-unsigned.ipa` 之后：

- **Sideloadly**（Windows 可用）：打开 → 连上手机 → 把 ipa 拖进 `IPA` 框 → 填 Apple ID → Start。手机会要求「信任」，去 设置 → 通用 → VPN与设备管理 里点信任。
- 你如果用的是自己的证书/签名服务，直接把未签名 ipa 丢进去重签即可。

免费 Apple ID 签出来 **7 天到期**，到期重签一次就好，歌单数据不会丢（存在 App 沙盒 Documents 里，重签覆盖安装时保留；如果卸载了才会清）。

---

## 四、这个版本里已经做进去的东西

- **发现页**：今日推荐（每次启动重新洗牌，排除最近听过的 60 首）、排行榜四张卡（点一下就拿 100 首洗牌随机起播）、古典入口、最近在听
- **搜索**：三家并发搜，每行标来源，行内长按可收藏 / 加歌单 / 下一首播放
- **古典**：时期筛选、作曲家宫格、每晚曲单（用日期做种子，一天内稳定、隔天自动换）、按作曲家翻全部
- **播放页**：深色、大封面、可拖动进度、随机播放独立键（开启变金）、顺序 / 列表循环 / 单曲循环、加入歌单 / 换源 / 队列 / 歌词位
- **歌单**：新建、删除、从播放页加入、滑动菜单移除、「全部音乐」自动汇总
- **我的**：一键清缓存（只删 Caches 里的音频与图片，歌单和收藏在 Documents 不动）、每次打开换一批开关
- **锁屏**：控制中心的播放/暂停/上一首/下一首、进度拖动都可用

---

## 五、已知限制（不藏）

1. **歌词还没接**。点「歌词」会进到一个说明页。酷我的歌词接口需要额外签名参数，留到下个版本。
2. **VIP 歌曲可能只有试听片段**。接口给什么就播什么，遇到短的会自动跳到下一首。
3. **榜单和推荐列表用的是渐变占位封面**（按歌名生成配色，不丑）。真封面只在搜索结果里有 —— 因为酷我榜单接口不返回单曲封面地址。
4. **连续三首解析失败会停下来报错**，这是防止无网络时疯狂重试。
5. 未签名 IPA 只能靠你自己的证书装，装不上通常是证书或描述文件的问题，不是包的问题。

---

## 六、想改的时候动哪

| 想改什么 | 改哪里 |
|---|---|
| 配色、圆角、字号 | `Theme.swift` 里的 `T` |
| 首页推荐几张、榜单换成别的榜 | `DiscoverView.swift` 里的 `bangs` 数组（`id` 就是酷我的 bangId） |
| 古典曲目增删 | `Resources/classical.json` |
| 接口地址、换源策略 | `Net/Net.swift` |
| 缓存上限 500MB | `AudioCache.swift` 的 `limitBytes` |
| 播放器样式 | `Views/PlayerView.swift` |

改完 push，Actions 自动重编。

---

## 七、免责说明

在线音源来自各平台公开接口，仅用于个人试听与技术验证，不提供下载，不做二次分发。古典曲目检索自同一批接口，非官方发行版本。请勿用于商业用途。
