# 个人工具箱 App（IPA 工程）

SwiftUI 个人工具箱，打包成未签名 IPA 后导入 LiveContainer 使用，不占桌面名额。

包含工具（全部本地运行，不联网、不保存输入）：
- 2FA 验证码：粘贴 Base32 密钥或 otpauth:// 链接即出码，带倒计时和下一个码；密钥不保存，离开页面自动清除
- 密码生成：长度和字符类型可选
- 二维码生成：可保存到相册
- 时间戳转换：当前秒/毫秒、时间戳转日期
- JSON 格式化 / 压缩
- Base64 / URL 编解码
- 哈希计算：SHA-256 / SHA-1 / MD5
- UUID 生成
- 文字统计与大小写转换

## 方法一：Mac 本地打包（需要 Xcode）

解压后进入解压出的文件夹，在终端执行：

```
bash build-ipa.sh
```

完成后同目录生成 `MyApp.ipa`，传到 iPhone 导入 LiveContainer。
注意：LiveContainer 的「不签名新 App」保持关闭，导入时它会用你的证书签名。

也可以用 Xcode 打开 `MyApp.xcodeproj` 改代码，全部界面代码在 `MyApp/ContentView.swift`。

## 方法二：GitHub 云端打包（不用装 Xcode）

1. 在 GitHub 新建一个仓库，把本文件夹全部文件传上去（`.github` 文件夹也要传）。
2. 打开仓库的 Actions 页，选 `Build unsigned IPA`，点 Run workflow。
3. 跑完后在 Artifacts 里下载 `MyApp-ipa`，解压得到 `MyApp.ipa`。

## 说明

- App 显示名：个人工具箱；Bundle ID：com.ch.toolbox
- 图标还没放图片，装好是默认空白图标；把图标拖进 `MyApp/Assets.xcassets/AppIcon.appiconset/` 即可
- 容器限制：没有推送、VPN、iCloud、扩展权限；本 App 用不到这些，正常使用
