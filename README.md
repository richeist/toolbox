# LYTV iOS App

把自己的影视网站装进 iPhone 的套壳 App，SwiftUI + WKWebView。

## 功能
- 首次打开填网站地址，之后自动记住，登录状态持久保存
- 视频内嵌播放、全屏、横竖屏
- 下拉刷新、左右滑返回/前进、底部工具栏（后退/前进/主页/刷新/设置）
- Telegram 等外部链接自动跳到对应 App
- 设置里可换地址、清缓存

## 打包
推到 GitHub 后 Actions 自动打包未签名 IPA（MyApp-ipa），
下载解压后导入 LiveContainer（「不签名新 App」保持关闭）。
本地有 Xcode 也可以直接运行 build-ipa.sh。
